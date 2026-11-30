import Foundation

public enum DownloadError: Error, LocalizedError, Equatable, Sendable {
    /// The server listed no pages for the chapter.
    case noPages
    /// A saved page didn't decode as an image, so the chapter isn't
    /// complete. It is fetched again next time.
    case pageDidNotDecode(Int)
    /// The download was deleted while it ran.
    case removed

    public var errorDescription: String? {
        switch self {
        case .noPages: return "The server listed no pages for this chapter."
        case .pageDidNotDecode(let i): return "Page \(i + 1) didn't download properly."
        case .removed: return "The download was deleted."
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

    public init(store: DownloadStore,
                pageList: @escaping @Sendable (Chapter) async throws -> [PageDescriptor],
                fetchPage: @escaping @Sendable (URL) async throws -> Data) {
        self.store = store
        self.pageList = pageList
        self.fetchPage = fetchPage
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

        for page in pages where saved[page.index] == nil {
            try Task.checkCancellation()
            try checkStillWanted(key)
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
