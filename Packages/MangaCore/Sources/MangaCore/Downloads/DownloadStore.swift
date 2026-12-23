import Foundation

/// One saved page of a downloaded chapter (`chapter.json`). Pages are
/// stored by index, not by URL: a server's address can change, so no server
/// URL is ever written to disk.
public struct DownloadedPage: Codable, Hashable, Sendable {
    public var index: Int
    /// File name inside the chapter folder ("0001.jpg").
    public var file: String
    public var size: PageSize?

    public init(index: Int, file: String, size: PageSize? = nil) {
        self.index = index
        self.file = file
        self.size = size
    }
}

/// A downloaded chapter's manifest: the chapter as the server described it
/// and its pages.
public struct DownloadedChapter: Codable, Hashable, Sendable {
    public var chapter: Chapter
    public var pages: [DownloadedPage]
    /// An EPUB or text chapter's file instead of pages.
    public var book: DownloadedBookFile?

    public init(chapter: Chapter, pages: [DownloadedPage], book: DownloadedBookFile? = nil) {
        self.chapter = chapter
        self.pages = pages
        self.book = book
    }

    enum CodingKeys: String, CodingKey { case chapter, pages, book }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chapter = try c.decode(Chapter.self, forKey: .chapter)
        pages = c.tolerantArray(.pages)
        book = c.tolerant(.book)
    }
}

/// The disk side of downloads (docs/DOWNLOADS.md §3):
///
/// ```
/// Downloads/index.json
/// Downloads/<serverID>/<hash seriesID>/series.json
/// Downloads/<serverID>/<hash seriesID>/<hash chapterID>/chapter.json
/// Downloads/<serverID>/<hash seriesID>/<hash chapterID>/0001.jpg …
/// ```
///
/// In Application Support (iOS never purges it, unlike Caches) and
/// excluded from device backups. Thread safe; every write is atomic, so a
/// crash leaves either the old file or the new one.
public final class DownloadStore: @unchecked Sendable {
    /// `Library/Application Support/Downloads`.
    public static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Downloads", isDirectory: true)
    }

    public let directory: URL
    private let lock = NSLock()
    private let fm = FileManager.default
    private var _index: DownloadIndex

    /// `recoveringFor`: who gets the chapters found on disk when the index
    /// can't be read whole. Who asked for them was only in the index.
    public init(directory: URL = DownloadStore.defaultDirectory, recoveringFor owner: UUID? = nil) {
        self.directory = directory
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        Self.excludeFromBackup(directory)
        let url = directory.appendingPathComponent("index.json")
        let raw = try? Data(contentsOf: url)
        let saved = raw.flatMap { try? JSONDecoder.downloads.decode(DownloadIndex.self, from: $0) }
        var index = saved ?? DownloadIndex()
        index.resetInterrupted()
        _index = index
        // Only against an index read whole: one that failed, came back
        // empty, or dropped entries it couldn't read (damage, a newer
        // build's format) would make good downloads look like leftovers.
        let object = raw.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let isWhole = saved != nil && (object?["entries"] as? [Any])?.count == saved?.entries.count
        if isWhole, !index.entries.isEmpty {
            sweepOrphans()
        } else if let owner {
            // Kept before anything is saved over it, like the Word List.
            let keep = url.appendingPathExtension("unreadable")
            if !isWhole, let raw, !fm.fileExists(atPath: keep.path) { try? raw.write(to: keep, options: .atomic) }
            recover(for: owner)
        }
    }

    /// Chapters on disk the index doesn't name go back in it. One with all
    /// its pages opens at once; any other is queued, and only what's
    /// missing is fetched.
    private func recover(for owner: UUID) {
        guard let files = fm.enumerator(at: directory, includingPropertiesForKeys: nil) else { return }
        let known = _index
        // <server>/<series>/<chapter>/chapter.json; a book's own files are deeper.
        for case let file as URL in files where files.level == 4 && file.lastPathComponent == "chapter.json" {
            guard let manifest = (try? Data(contentsOf: file))
                .flatMap({ try? JSONDecoder.downloads.decode(DownloadedChapter.self, from: $0) }) else { continue }
            let key = DownloadKey(manifest.chapter)
            guard _index[key] == nil else { continue }
            _index.enqueue([manifest.chapter], seriesTitle: series(key.seriesRef)?.summary.title ?? "", owner: owner)
            let isBook = manifest.book != nil
            let pages = isBook ? 1 : pagesOnDisk(key).count, bytes = bytesOnDisk(key)
            _index.update(key) {
                $0.pagesDone = pages
                if isBook { $0.pageCount = 1 }
                $0.bytes = bytes
            }
            let isComplete = manifest.book.map { localBook($0, key: key) != nil }
                ?? (pages > 0 && pages == manifest.chapter.pageCount)
            if isComplete { _index.setState(.complete, for: key) }
        }
        if _index != known { saveIndexLocked() }
    }

    /// Removes server, series and chapter folders the index doesn't name:
    /// left by a crash between dropping an entry and deleting its files.
    func sweepOrphans() {
        let keys = Array(_index.entries.keys)
        func paths(_ urls: [URL]) -> Set<String> { Set(urls.map(\.standardizedFileURL.path)) }
        let servers = paths(keys.map { directory.appendingPathComponent($0.serverID.uuidString, isDirectory: true) })
        let series = paths(keys.map { seriesDirectory($0.seriesRef) })
        let chapters = paths(keys.map(chapterDirectory))
        func folders(in url: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        }
        for server in folders(in: directory) {
            guard servers.contains(server.standardizedFileURL.path) else { try? fm.removeItem(at: server); continue }
            for s in folders(in: server) {
                guard series.contains(s.standardizedFileURL.path) else { try? fm.removeItem(at: s); continue }
                for c in folders(in: s) where !chapters.contains(c.standardizedFileURL.path) { try? fm.removeItem(at: c) }
            }
        }
    }

    // MARK: Index

    public var index: DownloadIndex { lock.withLock { _index } }

    /// Changes the index and saves it if it changed. Returns what `change` returned.
    @discardableResult
    public func mutate<T>(_ change: (inout DownloadIndex) -> T) -> T {
        lock.withLock {
            let before = _index
            let result = change(&_index)
            if _index != before { saveIndexLocked() }
            return result
        }
    }

    private func saveIndexLocked() {
        guard let data = try? JSONEncoder.downloads.encode(_index) else { return }
        try? data.write(to: directory.appendingPathComponent("index.json"), options: .atomic)
    }

    // MARK: Folders

    func seriesDirectory(_ ref: SeriesRef) -> URL {
        directory.appendingPathComponent(ref.serverID.uuidString, isDirectory: true)
            .appendingPathComponent(MD5.hex(ref.seriesID), isDirectory: true)
    }

    func chapterDirectory(_ key: DownloadKey) -> URL {
        seriesDirectory(key.seriesRef).appendingPathComponent(MD5.hex(key.chapterID), isDirectory: true)
    }

    // MARK: Series

    /// Saves the series page as it was when a chapter of it was queued, so
    /// it opens offline. Saved again on every later download.
    public func saveSeries(_ detail: SeriesDetail) {
        let folder = seriesDirectory(detail.summary.ref)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.downloads.encode(detail) {
            try? data.write(to: folder.appendingPathComponent("series.json"), options: .atomic)
        }
    }

    public func series(_ ref: SeriesRef) -> SeriesDetail? {
        let url = seriesDirectory(ref).appendingPathComponent("series.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder.downloads.decode(SeriesDetail.self, from: $0) }
    }

    // MARK: Favorites and lists

    /// Series pages kept for Favorites and lists, so they open offline with
    /// no chapter downloaded (John 2026-12-21):
    /// `SeriesPages/<serverID>/<hash seriesID>.json`, beside `Downloads`
    /// (whose orphan sweep would remove them).
    func pageFile(_ ref: SeriesRef) -> URL {
        directory.deletingLastPathComponent().appendingPathComponent("SeriesPages", isDirectory: true)
            .appendingPathComponent(ref.serverID.uuidString, isDirectory: true)
            .appendingPathComponent(MD5.hex(ref.seriesID) + ".json")
    }

    public func savePage(_ detail: SeriesDetail) {
        let url = pageFile(detail.summary.ref)
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        Self.excludeFromBackup(url.deletingLastPathComponent().deletingLastPathComponent())
        if let data = try? JSONEncoder.downloads.encode(detail) { try? data.write(to: url, options: .atomic) }
    }

    /// A server was removed: its saved pages go too.
    public func removePages(server: UUID) {
        try? fm.removeItem(at: pageFile(SeriesRef(serverID: server, seriesID: "")).deletingLastPathComponent())
    }

    public func page(_ ref: SeriesRef) -> SeriesDetail? {
        (try? Data(contentsOf: pageFile(ref))).flatMap { try? JSONDecoder.downloads.decode(SeriesDetail.self, from: $0) }
    }

    // MARK: Pages

    /// File name for a page: its 1-based number and the image type the
    /// bytes start with.
    static func fileName(index: Int, data: Data) -> String {
        String(format: "%04d.", index + 1) + imageExtension(data)
    }

    static func imageExtension(_ data: Data) -> String {
        let b = [UInt8](data.prefix(12))
        if b.starts(with: [0xFF, 0xD8]) { return "jpg" }
        if b.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if b.starts(with: [0x47, 0x49, 0x46]) { return "gif" }
        if b.count >= 12, b[0...3] == [0x52, 0x49, 0x46, 0x46], b[8...11] == [0x57, 0x45, 0x42, 0x50] { return "webp" }
        if b.count >= 12, b[4...7] == [0x66, 0x74, 0x79, 0x70] { return "avif" }
        return "img"
    }

    /// Writes one page's encoded bytes. Returns the saved page and the
    /// bytes written.
    public func writePage(_ data: Data, index: Int, size: PageSize?, for key: DownloadKey) throws -> DownloadedPage {
        let folder = chapterDirectory(key)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = Self.fileName(index: index, data: data)
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return DownloadedPage(index: index, file: name, size: size)
    }

    /// Pages of a chapter already on disk (a resumed download skips them).
    public func pagesOnDisk(_ key: DownloadKey) -> [Int: DownloadedPage] {
        guard let manifest = manifest(key) else { return [:] }
        let folder = chapterDirectory(key)
        var result: [Int: DownloadedPage] = [:]
        for page in manifest.pages where fm.fileExists(atPath: folder.appendingPathComponent(page.file).path) {
            result[page.index] = page
        }
        return result
    }

    public func saveManifest(_ manifest: DownloadedChapter, for key: DownloadKey) throws {
        let folder = chapterDirectory(key)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder.downloads.encode(manifest).write(to: folder.appendingPathComponent("chapter.json"), options: .atomic)
    }

    public func manifest(_ key: DownloadKey) -> DownloadedChapter? {
        let url = chapterDirectory(key).appendingPathComponent("chapter.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder.downloads.decode(DownloadedChapter.self, from: $0) }
    }

    /// A complete chapter's pages as local file URLs, in order, for the
    /// readers. Nil unless the download is complete and every file is
    /// there (a purged or half-deleted folder never opens as offline).
    public func offlinePages(_ key: DownloadKey) -> [PageDescriptor]? {
        guard index[key]?.state == .complete, let manifest = manifest(key) else { return nil }
        // A picture-book EPUB reads as pages from its unpacked folder.
        if manifest.book != nil {
            guard case .epub(let package)? = offlineBook(key), let images = package.imagePages else { return nil }
            return images.enumerated().map { PageDescriptor(index: $0, url: $1) }
        }
        guard !manifest.pages.isEmpty else { return nil }
        let folder = chapterDirectory(key)
        var pages: [PageDescriptor] = []
        for page in manifest.pages.sorted(by: { $0.index < $1.index }) {
            let url = folder.appendingPathComponent(page.file)
            guard fm.fileExists(atPath: url.path) else { return nil }
            pages.append(PageDescriptor(index: page.index, url: url, size: page.size))
        }
        return pages
    }

    // MARK: Books

    /// Saves a book chapter's whole file (`book.epub` / `book.txt`) and, for
    /// an EPUB, unpacks it beside it. Throws unless it reads as a book: an
    /// EPUB must parse (`EPUBPackage`), a text file must hold text.
    public func writeBook(_ data: Data, kind: ContentKind, for key: DownloadKey) throws -> DownloadedBookFile {
        let folder = chapterDirectory(key)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        switch kind {
        case .epub:
            let unpacked = folder.appendingPathComponent("book", isDirectory: true)
            try? fm.removeItem(at: unpacked)
            try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
            do {
                try LocalArchiveCache.unzipAll(data, into: unpacked)
                _ = try EPUBPackage(folder: unpacked)
            } catch {
                try? fm.removeItem(at: unpacked)
                // It says why itself (a copy-protected book).
                if error is BookImportError { throw error }
                throw DownloadError.bookDidNotParse
            }
            try data.write(to: folder.appendingPathComponent("book.epub"), options: .atomic)
            return DownloadedBookFile(file: "book.epub", kind: "epub", folder: "book")
        case .text:
            guard !LocalBook.decode(data).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw DownloadError.bookDidNotParse
            }
            try data.write(to: folder.appendingPathComponent("book.txt"), options: .atomic)
            return DownloadedBookFile(file: "book.txt", kind: "text")
        case .comicArchive, .pdf, .other:
            throw DownloadError.bookDidNotParse
        }
    }

    /// A complete book download, read from the device. Nil unless it's
    /// complete and its files are all there.
    public func offlineBook(_ key: DownloadKey) -> LocalBook? {
        guard index[key]?.state == .complete, let book = manifest(key)?.book else { return nil }
        return localBook(book, key: key)
    }

    /// A complete EPUB download's original file (`book.epub`), for Share
    /// Book…. Nil for text books, picture chapters and anything incomplete.
    public func offlineBookFile(_ key: DownloadKey) -> URL? {
        guard index[key]?.state == .complete, let book = manifest(key)?.book, book.isEPUB else { return nil }
        let file = chapterDirectory(key).appendingPathComponent(book.file)
        return fm.fileExists(atPath: file.path) ? file : nil
    }

    func localBook(_ book: DownloadedBookFile, key: DownloadKey) -> LocalBook? {
        let folder = chapterDirectory(key)
        if book.isEPUB {
            guard let sub = book.folder else { return nil }
            return (try? EPUBPackage(folder: folder.appendingPathComponent(sub, isDirectory: true))).map(LocalBook.epub)
        }
        guard let data = fm.contents(atPath: folder.appendingPathComponent(book.file).path) else { return nil }
        return .text(LocalBook.decode(data))
    }

    /// Bytes of a chapter's files on disk.
    public func bytesOnDisk(_ key: DownloadKey) -> Int {
        let folder = chapterDirectory(key)
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return 0 }
        return names.reduce(0) { sum, name in
            let size = (try? fm.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? NSNumber)?.intValue
            return sum + (size ?? 0)
        }
    }

    // MARK: Deleting

    /// Deletes the files of chapters the index no longer holds, and a
    /// series folder once no chapter of it is left.
    public func deleteFiles(_ keys: [DownloadKey]) {
        // Under the lock and against the index as it is now: a chapter or
        // series downloaded again meanwhile keeps its files.
        lock.lock(); defer { lock.unlock() }
        let remaining = _index
        for key in keys where remaining.entries[key] == nil { try? fm.removeItem(at: chapterDirectory(key)) }
        for ref in Set(keys.map(\.seriesRef)) {
            let stillHas = remaining.entries.keys.contains { $0.seriesRef == ref }
            if !stillHas { try? fm.removeItem(at: seriesDirectory(ref)) }
        }
        for server in Set(keys.map(\.serverID)) {
            let folder = directory.appendingPathComponent(server.uuidString, isDirectory: true)
            if (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? fm.removeItem(at: folder) }
        }
    }

    static func excludeFromBackup(_ url: URL) {
        #if canImport(Darwin)
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
        #endif
    }
}

extension JSONEncoder {
    static var downloads: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }
}

extension JSONDecoder {
    static var downloads: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
