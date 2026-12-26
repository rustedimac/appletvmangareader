import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// A server that can hand out a PDF chapter's original file, for reading
/// its outline (`PDFOutlineEntry`). Komga and Stump serve PDF pages as
/// pictures, so the chapter list needs the file itself (John, 2026-12-03:
/// fetch it once in the background). Kavita PDFs are drawn on the device
/// from their own file (`LocalPDFRenderer`), so they don't need this.
public protocol PDFFileSource: MangaServer {
    func pdfFileRequest(for chapter: Chapter) async throws -> URLRequest
}

extension KomgaClient: PDFFileSource {
    public func pdfFileRequest(for chapter: Chapter) async throws -> URLRequest {
        try download(chapter).request
    }
}

extension StumpClient: PDFFileSource {
    public func pdfFileRequest(for chapter: Chapter) async throws -> URLRequest {
        try await download(chapter).request
    }
}

/// Finds a PDF chapter's outline, once, and remembers it.
///
/// - A PDF the app draws on the device (Kavita, OPDS, Calibre and folders:
///   their page URLs are `p0000.jpg` files beside `book.pdf`, or beside the
///   file still downloading) is read in place through
///   `LocalPDFRenderer.pdfDocument(forPageAt:)`. Only the outline's own
///   pieces are fetched when the file is still arriving.
/// - Otherwise a `PDFFileSource` server's file is downloaded to a temporary
///   file (streamed to disk, never held in memory), read, and deleted. Files
///   over `maxDownloadBytes` are skipped.
/// - The outline (or the fact that there is none) is kept in Caches by
///   server and chapter, so a book is only fetched the first time it's read.
public actor PDFOutlineLoader {
    public static let shared = PDFOutlineLoader()

    /// The largest PDF downloaded just for its outline.
    /// 750 MB: in a real 2,925-PDF library (2026-12-03) the largest was
    /// 674 MB, the median 43 MB. The file is deleted right after reading.
    public static let maxDownloadBytes: Int64 = 750 * 1024 * 1024

    let directory: URL
    /// Nil result: couldn't be fetched this time (offline, too big); not
    /// remembered, so it's tried again next time.
    private var inFlight: [String: Task<[PDFOutlineEntry]?, Never>] = [:]

    public init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PDFOutlines", isDirectory: true)
    }

    /// The outline of `chapter` (a PDF whose pages are `pages`). Empty when
    /// it has none or it couldn't be read.
    public func outline(for chapter: Chapter, pages: [PageDescriptor], server: MangaServer,
                        session: URLSession = .shared) async -> [PDFOutlineEntry] {
        let key = Self.key(server: server.config.id, chapter: chapter.id)
        if let saved = saved(key) { return saved }
        if let running = inFlight[key] { return await running.value ?? [] }
        let local = pages.first?.url
        let source = server.unfiltered as? PDFFileSource
        let task = Task<[PDFOutlineEntry]?, Never> {
            if let local, local.isFileURL, let outline = await Self.readOnDevice(pageAt: local) { return outline }
            guard let source, let request = try? await source.pdfFileRequest(for: chapter) else { return nil }
            // A file on the device (the demo reader): read in place.
            if let url = request.url, url.isFileURL { return Self.read(url) }
            guard let file = await Self.download(request, session: session) else { return nil }
            defer { try? FileManager.default.removeItem(at: file) }
            return Self.read(file)
        }
        inFlight[key] = task
        let outline = await task.value
        inFlight[key] = nil
        guard let outline else { return [] }
        save(outline, key: key)
        return outline
    }

    // MARK: Pieces

    static func key(server: UUID, chapter: String) -> String {
        let raw = "\(server.uuidString)|\(chapter)"
        #if canImport(CryptoKit)
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
        #else
        return raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? raw
        #endif
    }

    /// The outline of the PDF behind a page drawn on the device, finished
    /// or still downloading. Nil when the page isn't one of those. Reading
    /// a PDF that's still arriving waits on the network, so it runs on a
    /// dispatch queue, never on Swift concurrency's threads.
    static func readOnDevice(pageAt url: URL) async -> [PDFOutlineEntry]? {
        #if canImport(CoreGraphics) && canImport(ImageIO)
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                guard let doc = LocalPDFRenderer.pdfDocument(forPageAt: url) else { return done.resume(returning: nil) }
                let outline = PDFOutlineEntry.outline(of: doc)
                // "No outline" from a file still arriving may only mean a
                // piece didn't come: don't remember it, try again next time.
                let whole = url.deletingLastPathComponent().appendingPathComponent(LocalPDFRenderer.fileName)
                done.resume(returning: outline.isEmpty && !FileManager.default.fileExists(atPath: whole.path) ? nil : outline)
            }
        }
        #else
        return nil
        #endif
    }

    static func read(_ file: URL) -> [PDFOutlineEntry] {
        #if canImport(CoreGraphics)
        return PDFOutlineEntry.outline(ofPDFAt: file)
        #else
        return []
        #endif
    }

    /// Downloads to a temporary file. Asks for the size first and stops
    /// there when the server says it's over `maxDownloadBytes`.
    static func download(_ request: URLRequest, session: URLSession) async -> URL? {
        #if canImport(FoundationNetworking)
        return nil
        #else
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let length = response.expectedContentLength
            bytes.task.cancel()
            guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
                  length <= maxDownloadBytes else { return nil }
            let (file, fileResponse) = try await session.download(for: request)
            guard (fileResponse as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
                  let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64,
                  size <= maxDownloadBytes else {
                try? FileManager.default.removeItem(at: file)
                return nil
            }
            return file
        } catch {
            return nil
        }
        #endif
    }

    private func url(_ key: String) -> URL { directory.appendingPathComponent(key + ".json") }

    func saved(_ key: String) -> [PDFOutlineEntry]? {
        guard let data = try? Data(contentsOf: url(key)) else { return nil }
        return try? JSONDecoder().decode([PDFOutlineEntry].self, from: data)
    }

    /// Forgets every outline (a server was removed; the names are hashes).
    public func removeAll() { try? FileManager.default.removeItem(at: directory) }

    func save(_ outline: [PDFOutlineEntry], key: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(outline) { try? data.write(to: url(key), options: .atomic) }
    }
}
