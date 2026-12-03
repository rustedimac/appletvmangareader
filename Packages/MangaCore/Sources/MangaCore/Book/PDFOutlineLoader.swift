import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// A server that can hand out a PDF chapter's original file, for reading
/// its outline (`PDFOutlineEntry`). Kavita and Komga only serve PDF pages
/// as pictures, so the chapter list needs the file itself (John,
/// 2026-12-03: fetch it once in the background).
public protocol PDFFileSource: MangaServer {
    func pdfFileRequest(for chapter: Chapter) async throws -> URLRequest
}

extension KavitaClient: PDFFileSource {
    public func pdfFileRequest(for chapter: Chapter) async throws -> URLRequest {
        try await withAuth { client in
            var r = try client.request("GET", "api/Reader/pdf", query: ["chapterId": chapter.id, "apiKey": apiKey])
            r.setValue("application/pdf", forHTTPHeaderField: "Accept")
            r.timeoutInterval = 300
            return r
        }
    }
}

extension KomgaClient: PDFFileSource {
    public func pdfFileRequest(for chapter: Chapter) async throws -> URLRequest {
        try download(chapter).request
    }
}

/// Finds a PDF chapter's outline, once, and remembers it.
///
/// - A PDF the app already holds whole (OPDS, Calibre and folders: their
///   page URLs are `p0000.jpg` files beside `book.pdf`) is read in place.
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
        let local = Self.localPDF(pages: pages)
        let source = server.unfiltered as? PDFFileSource
        guard local != nil || source != nil else { return [] }
        let task = Task<[PDFOutlineEntry]?, Never> {
            if let local { return Self.read(local) }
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

    /// `book.pdf` beside the first page, when the pages were drawn from a
    /// whole PDF the app holds (`LocalPDFRenderer`).
    static func localPDF(pages: [PageDescriptor]) -> URL? {
        guard let first = pages.first?.url, first.isFileURL else { return nil }
        let pdf = first.deletingLastPathComponent().appendingPathComponent(LocalPDFRenderer.fileName)
        return FileManager.default.fileExists(atPath: pdf.path) ? pdf : nil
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

    func save(_ outline: [PDFOutlineEntry], key: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(outline) { try? data.write(to: url(key), options: .atomic) }
    }
}
