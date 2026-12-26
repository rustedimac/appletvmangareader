import Foundation

public enum DownloadError: Error, LocalizedError, Equatable, Sendable {
    /// The server listed no pages for the chapter.
    case noPages
    /// A saved page didn't decode as an image, so the chapter isn't
    /// complete. It is fetched again next time.
    case pageDidNotDecode(Int)
    /// The download was deleted while it ran.
    case removed
    /// A book file that doesn't open as a book (a login page, a damaged
    /// EPUB): the chapter isn't complete.
    case bookDidNotParse
    /// The server can't hand out this book as a file.
    case bookNotOffered
    /// Kavita turned the file down: the account lacks its Download role.
    case kavitaDownloadNotAllowed

    public var errorDescription: String? {
        switch self {
        case .noPages: return "The server listed no pages for this chapter."
        case .pageDidNotDecode(let i): return "Page \(i + 1) didn't download properly."
        case .removed: return "The download was deleted."
        case .bookDidNotParse: return "The book didn't download properly."
        case .bookNotOffered: return "This server doesn't offer this book as a file to download."
        case .kavitaDownloadNotAllowed:
            return "Your Kavita account isn't allowed to download files. A Kavita admin can turn on the Download role for your user."
        }
    }
}

/// Downloads one chapter into a `DownloadStore` (docs/DOWNLOADS.md §3-4):
/// the page list, then each page not on disk yet, in order. Every page is
/// written (`writePage`) and the manifest saved (`saveManifest`) before the
/// next one starts, so an interrupted download resumes where it stopped.
/// The entry becomes `.complete` only once every page on disk decodes.
///
/// The app's `DownloadManager` runs it with the shared pipeline's
/// low-priority download (`ImagePipeline.downloadPage`) and the filtered
/// server client; tests pass stubs.
public struct ChapterDownloader: Sendable {
    public let store: DownloadStore
    public let pageList: @Sendable (Chapter) async throws -> [PageDescriptor]
    public let fetchPage: @Sendable (URL) async throws -> Data
    /// Told the next pages to fetch, up to `batchSize` ahead, before each
    /// page is awaited: a background session starts them as one batch, so
    /// they keep coming while the app is suspended (iOS treats tasks made
    /// in the background as discretionary and may hold them, so the batch
    /// is the rest of the chapter, made while the app is in front). Nil
    /// fetches one at a time.
    public let prefetch: (@Sendable ([URL]) -> Void)?
    public static let batchSize = 100

    public init(store: DownloadStore,
                pageList: @escaping @Sendable (Chapter) async throws -> [PageDescriptor],
                fetchPage: @escaping @Sendable (URL) async throws -> Data,
                prefetch: (@Sendable ([URL]) -> Void)? = nil) {
        self.store = store
        self.pageList = pageList
        self.fetchPage = fetchPage
        self.prefetch = prefetch
    }

    /// Downloads `chapter` and marks it complete. Throws, leaving the entry
    /// in its current state for the caller to set, when the page list or a
    /// page fails, when a page doesn't decode, when the task is cancelled
    /// or when the download is deleted meanwhile (`DownloadError.removed`).
    /// `onProgress` runs after each saved page.
    @discardableResult
    public func run(_ chapter: Chapter, now: @Sendable () -> Date = { Date() },
                    onProgress: @Sendable () -> Void = {}) async throws -> DownloadedChapter {
        let key = DownloadKey(chapter)
        let pages = try await pageList(chapter).sorted { $0.index < $1.index }
        guard !pages.isEmpty else { throw DownloadError.noPages }
        try checkStillWanted(key)
        let wanted = Set(pages.map(\.index))
        var saved = store.pagesOnDisk(key).filter { wanted.contains($0.key) }
        record(key, saved: saved, pageCount: pages.count)
        onProgress()

        let missing = pages.filter { saved[$0.index] == nil }
        for (position, page) in missing.enumerated() {
            // First: a page saved just as the download was deleted made its folder again.
            try checkStillWanted(key)
            try Task.checkCancellation()
            prefetch?(missing[position..<min(missing.count, position + Self.batchSize)].map(\.url))
            let data = try await fetchPage(page.url)
            try Task.checkCancellation()
            guard let size = ImageDecoder.pixelSize(of: data) else { throw DownloadError.pageDidNotDecode(page.index) }
            try checkStillWanted(key)
            saved[page.index] = try store.writePage(data, index: page.index, size: page.size ?? size, for: key)
            try store.saveManifest(manifest(chapter, saved), for: key)
            record(key, saved: saved, pageCount: pages.count)
            onProgress()
        }

        // Complete only when every page on disk reads as an image.
        let folder = store.chapterDirectory(key)
        for (index, page) in saved.sorted(by: { $0.key < $1.key }) {
            let data = try? Data(contentsOf: folder.appendingPathComponent(page.file))
            if data.flatMap(ImageDecoder.pixelSize(of:)) == nil {
                saved[index] = nil
                try checkStillWanted(key)
                try? store.saveManifest(manifest(chapter, saved), for: key)
                record(key, saved: saved, pageCount: pages.count)
                throw DownloadError.pageDidNotDecode(index)
            }
        }
        let final = manifest(chapter, saved)
        try store.saveManifest(final, for: key)
        let bytes = store.bytesOnDisk(key)
        let finishedAt = now()
        let stillWanted = store.mutate { index -> Bool in
            guard index[key] != nil else { return false }
            index.update(key) {
                $0.pagesDone = pages.count
                $0.pageCount = pages.count
                $0.bytes = bytes
            }
            index.setState(.complete, for: key, now: finishedAt)
            return true
        }
        guard stillWanted else {
            store.deleteFiles([key])
            throw DownloadError.removed
        }
        return final
    }

    /// Downloads a book chapter (EPUB or text) as one file, saves it in the
    /// chapter folder with its manifest, and marks it complete once it
    /// opens as a book (`DownloadStore.writeBook`).
    @discardableResult
    public func runBook(_ chapter: Chapter, fetch: @Sendable () async throws -> (Data, ContentKind),
                        now: @Sendable () -> Date = { Date() }) async throws -> DownloadedChapter {
        let key = DownloadKey(chapter)
        try checkStillWanted(key)
        store.mutate { index in index.update(key) { $0.pageCount = 1; $0.pagesDone = 0 } }
        let (data, kind) = try await fetch()
        try Task.checkCancellation()
        try checkStillWanted(key)
        let book = try store.writeBook(data, kind: kind, for: key)
        let manifest = DownloadedChapter(chapter: chapter, pages: [], book: book)
        try checkStillWanted(key)
        try store.saveManifest(manifest, for: key)
        guard store.localBook(book, key: key) != nil else { throw DownloadError.bookDidNotParse }
        let bytes = store.bytesOnDisk(key)
        let finishedAt = now()
        let stillWanted = store.mutate { index -> Bool in
            guard index[key] != nil else { return false }
            index.update(key) {
                $0.pagesDone = 1
                $0.pageCount = 1
                $0.bytes = bytes
            }
            index.setState(.complete, for: key, now: finishedAt)
            return true
        }
        guard stillWanted else {
            store.deleteFiles([key])
            throw DownloadError.removed
        }
        return manifest
    }

    private func manifest(_ chapter: Chapter, _ saved: [Int: DownloadedPage]) -> DownloadedChapter {
        DownloadedChapter(chapter: chapter, pages: saved.values.sorted { $0.index < $1.index })
    }

    private func record(_ key: DownloadKey, saved: [Int: DownloadedPage], pageCount: Int) {
        let bytes = store.bytesOnDisk(key)
        store.mutate { index in
            index.update(key) {
                $0.pagesDone = saved.count
                $0.pageCount = pageCount
                $0.bytes = bytes
            }
        }
    }

    private func checkStillWanted(_ key: DownloadKey) throws {
        guard store.index[key] != nil else {
            store.deleteFiles([key])
            throw DownloadError.removed
        }
    }
}
