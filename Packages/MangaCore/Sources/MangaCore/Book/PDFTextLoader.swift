import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CoreGraphics)
import CoreGraphics

/// Reads the words of a PDF chapter's pages (`PDFText`), for search in the
/// image readers, and remembers them.
///
/// The PDF comes from the same places as its outline (`PDFOutlineLoader`):
/// - A PDF the app draws on the device (Kavita, OPDS, Calibre and folders)
///   is read in place, finished or still downloading.
/// - A `PDFFileSource` server's file (Komga) is downloaded to a temporary
///   file the first time someone searches it, read, and deleted. Files over
///   `PDFOutlineLoader.maxDownloadBytes` are skipped.
///
/// Pages are read one at a time on a dispatch queue (a PDF still arriving
/// waits on the network), each handed to `onPage` as it's done, so a search
/// can show what it has found while the rest is read. The text is kept in
/// Caches by server and chapter once the whole file has been read, so a
/// second search of the same book is instant.
public actor PDFTextLoader {
    public static let shared = PDFTextLoader()

    /// Bump when `PDFText` reads pages differently, so older saved text
    /// isn't used.
    static let version = 1

    let directory: URL

    public init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PDFText", isDirectory: true)
    }

    /// The text of each page of `chapter` (a PDF whose pages are `pages`),
    /// in page order. `onPage(index, count, text)` is called for each page
    /// as it's read; not called when the text was saved before. Nil when
    /// the file couldn't be opened, or the task was cancelled.
    public func pageTexts(for chapter: Chapter, pages: [PageDescriptor], server: MangaServer,
                          session: URLSession = .shared,
                          onPage: @escaping @Sendable (Int, Int, String) async -> Void) async -> [String]? {
        let key = Self.key(server: server.config.id, chapter: chapter.id)
        if let saved = saved(key) { return saved }
        guard let opened = await open(chapter: chapter, pages: pages, server: server, session: session) else { return nil }
        defer { if let temporary = opened.temporary { try? FileManager.default.removeItem(at: temporary) } }
        let job = opened.job
        let count = job.pageCount
        var texts: [String] = []
        texts.reserveCapacity(count)
        for index in 0..<count {
            if Task.isCancelled { return nil }
            let text = await Self.onQueue { job.text(ofPage: index) }
            texts.append(text)
            await onPage(index, count, text)
        }
        if opened.whole { save(texts, key: key) }
        return texts
    }

    // MARK: Pieces

    /// A document being read, and its reader (which keeps fonts between
    /// pages). Only ever used from `queue`, one page at a time.
    final class Job: @unchecked Sendable {
        let reader: PDFTextReader
        init(_ document: CGPDFDocument) { reader = PDFTextReader(document) }
        var pageCount: Int { reader.pageCount }
        func text(ofPage index: Int) -> String { reader.text(ofPage: index) }
    }

    struct Opened: Sendable {
        var job: Job
        /// The whole file was there to read (not one still arriving).
        var whole: Bool
        /// A downloaded file to delete when done.
        var temporary: URL?
    }

    private static let queue = DispatchQueue(label: "MangaCore.PDFTextLoader", qos: .userInitiated)

    static func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: work()) }
        }
    }

    private func open(chapter: Chapter, pages: [PageDescriptor], server: MangaServer,
                      session: URLSession) async -> Opened? {
        if let local = pages.first?.url, local.isFileURL, let opened = await Self.openOnDevice(pageAt: local) {
            return opened
        }
        guard let source = server.unfiltered as? PDFFileSource,
              let request = try? await source.pdfFileRequest(for: chapter) else { return nil }
        // A file on the device (the demo reader): read in place.
        if let url = request.url, url.isFileURL {
            return await Self.onQueue { Self.job(url).map { Opened(job: $0, whole: true) } }
        }
        guard let file = await PDFOutlineLoader.download(request, session: session) else { return nil }
        guard let job = await Self.onQueue({ Self.job(file) }) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return Opened(job: job, whole: true, temporary: file)
    }

    static func job(_ file: URL) -> Job? {
        guard let doc = CGPDFDocument(file as CFURL), !doc.isEncrypted || doc.unlockWithPassword("") else { return nil }
        return Job(doc)
    }

    /// The PDF behind a page drawn on the device. Nil when the page isn't
    /// one of those.
    static func openOnDevice(pageAt url: URL) async -> Opened? {
        #if canImport(ImageIO)
        return await onQueue {
            guard let doc = LocalPDFRenderer.pdfDocument(forPageAt: url),
                  !doc.isEncrypted || doc.unlockWithPassword("") else { return nil }
            let whole = url.deletingLastPathComponent().appendingPathComponent(LocalPDFRenderer.fileName)
            return Opened(job: Job(doc), whole: FileManager.default.fileExists(atPath: whole.path))
        }
        #else
        return nil
        #endif
    }

    static func key(server: UUID, chapter: String) -> String {
        PDFOutlineLoader.key(server: server, chapter: chapter) + "-v\(version)"
    }

    private func url(_ key: String) -> URL { directory.appendingPathComponent(key + ".json") }

    func saved(_ key: String) -> [String]? {
        guard let data = try? Data(contentsOf: url(key)) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    /// Forgets every book's text (a server was removed; the names are hashes).
    public func removeAll() { try? FileManager.default.removeItem(at: directory) }

    func save(_ texts: [String], key: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(texts) { try? data.write(to: url(key), options: .atomic) }
    }
}
#endif
