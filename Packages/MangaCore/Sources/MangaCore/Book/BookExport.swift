import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Share Book… (iPhone and iPad, docs/BOOKS-AND-PDF.md, "Share Book…"): a
/// book chapter's original EPUB or PDF, written as one file that the
/// system share sheet hands to another app (Books, Files, Mail). The file
/// is the server's own, byte for byte: not the pages the reader drew from
/// a PDF, and not an unpacked EPUB.
///
/// Servers that can hand a chapter's whole file over conform: OPDS
/// catalogs, Calibre, Komga, Folder sources and Kavita (EPUB and PDF), and
/// the demo server when it serves books (UI tests).
public protocol BookExporting: MangaServer {
    /// Whether `chapter` has an original file to share.
    func sharesBookFile(_ chapter: Chapter) -> Bool
    /// Where `chapter`'s original file comes from.
    func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile
}

extension BookExporting {
    /// EPUB and PDF chapters; picture chapters, comic archives and text
    /// books have nothing to share as a book.
    public func sharesBookFile(_ chapter: Chapter) -> Bool {
        chapter.format == .epub || chapter.format == .pdf
    }
}

/// A book chapter's original file: the request that fetches it (with the
/// server's sign-in) and what it is.
public struct OriginalBookFile: Sendable {
    public var request: URLRequest
    /// `.epub` or `.pdf`.
    public var format: ContentFormat
    var transport: HTTPTransport
    var archives: LocalArchiveCache
    /// Downloads the file into a folder itself, for a server whose answers
    /// need reading on their own (Kavita's refusal); nil downloads `request`.
    var fetch: (@Sendable (URL) async throws -> URL)?

    init(request: URLRequest, format: ContentFormat, transport: HTTPTransport, archives: LocalArchiveCache,
         fetch: (@Sendable (URL) async throws -> URL)? = nil) {
        self.request = request
        self.format = format
        self.transport = transport
        self.archives = archives
        self.fetch = fetch
    }

    init(_ book: DownloadedBook, format: ContentFormat) {
        self.init(request: book.request, format: format, transport: book.transport, archives: book.archives)
    }

}

public enum BookExport {
    /// Whether Share Book… is offered for `chapter` of a series on `server`.
    public static func offers(_ chapter: Chapter, on server: MangaServer) -> Bool {
        guard let source = server.unfiltered as? BookExporting else { return false }
        return source.sharesBookFile(chapter)
    }

    /// "<series> – <chapter>.epub", or just "<series>.pdf" when the
    /// chapter is called the same as its series (a one-book series).
    /// Characters a file name can't hold become spaces, and the name stays
    /// well under the 255-byte limit (200 bytes before the extension).
    public static func fileName(series: String, chapter: String, format: ContentFormat) -> String {
        let s = AnnotationExport.clean(series), c = AnnotationExport.clean(chapter)
        var parts = [s]
        if !c.isEmpty, c.caseInsensitiveCompare(s) != .orderedSame { parts.append(c) }
        var base = parts.filter { !$0.isEmpty }.joined(separator: " – ")
        // A leading dot would hide the file.
        while base.hasPrefix(".") { base.removeFirst() }
        while base.utf8.count > 200 { base.removeLast() }
        base = base.trimmingCharacters(in: .whitespaces)
        if base.isEmpty { base = "Book" }
        return base + "." + (format == .pdf ? "pdf" : "epub")
    }

    /// Writes `chapter`'s original file into `folder` as `fileName(...)` and
    /// returns it. The first that applies:
    ///
    /// 1. `downloaded`: the file a download already saved on the device
    ///    (a downloaded EPUB's `book.epub`), copied.
    /// 2. A PDF the reader already holds whole (`LocalArchiveCache`),
    ///    copied.
    /// 3. The whole file from the server, streamed to disk and reported to
    ///    `DownloadProgress.current` as it arrives.
    ///
    /// Throws when the server has no such file, or sends something that
    /// isn't an EPUB or PDF (a sign-in page, say).
    public static func write(_ chapter: Chapter, seriesTitle: String, from server: MangaServer,
                             downloaded: URL? = nil, into folder: URL) async throws -> URL {
        guard let source = server.unfiltered as? BookExporting, source.sharesBookFile(chapter) else {
            throw DownloadError.bookNotOffered
        }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let downloaded, fm.fileExists(atPath: downloaded.path) {
            let format: ContentFormat = downloaded.pathExtension.lowercased() == "pdf" ? .pdf : .epub
            let target = folder.appendingPathComponent(fileName(series: seriesTitle, chapter: chapter.title, format: format))
            try copy(downloaded, to: target)
            try check(target, format: format)
            return target
        }
        let original = try await source.originalBookFile(for: chapter)
        let target = folder.appendingPathComponent(fileName(series: seriesTitle, chapter: chapter.title, format: original.format))
        if original.format == .pdf, let kept = await original.archives.keptPDF(for: original.request) {
            try copy(kept, to: target)
        } else {
            let file: URL
            if let fetch = original.fetch {
                file = try await fetch(folder)
            } else {
                file = try await LocalArchiveCache.download(original.request, transport: original.transport, into: folder)
            }
            try? fm.removeItem(at: target)
            try fm.moveItem(at: file, to: target)
        }
        do {
            try check(target, format: original.format)
        } catch {
            try? fm.removeItem(at: target)
            throw error
        }
        return target
    }

    private static func copy(_ file: URL, to target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: file, to: target)
    }

    /// An EPUB is a ZIP ("PK") with `META-INF/container.xml` in it; a PDF
    /// starts with "%PDF" near the top. A ZIP holding EPUBs (Kavita's answer
    /// for a chapter of several files) is turned down with its own reason.
    static func check(_ file: URL, format: ContentFormat) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let head = try handle.read(upToCount: 1024) ?? Data()
        let ok = format == .pdf ? head.range(of: Data("%PDF".utf8)) != nil : head.starts(with: Data("PK".utf8))
        guard ok else { throw MangaError.decoding(format == .pdf ? "The server didn't send a PDF." : "The server didn't send an EPUB.") }
        guard format == .epub,
              // Mapped, not read: only the ZIP's directory is looked at. A
              // directory this reader can't follow (ZIP64) is let through.
              let zip = try? ZipArchive(data: Data(contentsOf: file, options: .alwaysMapped)) else { return }
        let paths = zip.entries.map(\.path)
        guard !paths.contains(where: { $0.caseInsensitiveCompare("META-INF/container.xml") == .orderedSame }) else { return }
        if paths.contains(where: { $0.lowercased().hasSuffix(".epub") }) {
            throw MangaError.decoding("The server sent this chapter as several files in one ZIP, not one EPUB.")
        }
        throw MangaError.decoding("The server didn't send an EPUB.")
    }
}

extension LocalArchiveCache {
    /// The whole PDF kept for `request` (read before in the reader, or
    /// finished downloading behind it), or nil while there's none.
    func keptPDF(for request: URLRequest) -> URL? {
        guard let url = request.url else { return nil }
        let folder = directory.appendingPathComponent(Self.key(for: url) + "-pdf", isDirectory: true)
        let fm = FileManager.default
        let file = folder.appendingPathComponent(LocalPDFRenderer.fileName)
        guard fm.fileExists(atPath: folder.appendingPathComponent(".complete").path),
              fm.fileExists(atPath: file.path) else { return nil }
        return file
    }
}

// MARK: Servers

extension OPDSClient: BookExporting {
    public func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile {
        guard let book = OPDSBook(chapterID: chapter.id), let download = download(book),
              let format = download.kind.contentFormat, format == .epub || format == .pdf else {
            throw DownloadError.bookNotOffered
        }
        return OriginalBookFile(download, format: format)
    }
}

extension CalibreClient: BookExporting {
    public func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile {
        let download = try await download(chapter)
        guard let format = download.kind.contentFormat, format == .epub || format == .pdf else {
            throw DownloadError.bookNotOffered
        }
        return OriginalBookFile(download, format: format)
    }
}

/// Komga's `api/v1/books/{id}/file` is the original file, whatever its
/// format (Komga draws a PDF's pages itself for reading).
extension KomgaClient: BookExporting {
    public func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile {
        guard let format = chapter.format, format == .epub || format == .pdf else { throw DownloadError.bookNotOffered }
        return OriginalBookFile(try download(chapter), format: format)
    }
}

extension StumpClient: BookExporting {
    public func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile {
        guard let format = chapter.format else { throw DownloadError.bookNotOffered }
        return OriginalBookFile(try await download(chapter), format: format)
    }
}

extension FolderLibraryClient: BookExporting {
    public func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile {
        guard let id = FolderItemID(chapter.id), id.isFile else { throw DownloadError.bookNotOffered }
        let book = try await downloadedBook(id)
        guard let format = book.kind.contentFormat, format == .epub || format == .pdf else {
            throw DownloadError.bookNotOffered
        }
        return OriginalBookFile(book, format: format)
    }
}

/// Kavita: a PDF through `api/Reader/pdf` (the file the reader downloads),
/// an EPUB through `api/Download/chapter`, the chapter's own file. Kavita
/// lets only users with its Download role use the second and answers 400
/// ("You do not have permission") or 403 to the rest, so those two mean
/// `DownloadError.kavitaDownloadNotAllowed`, not a failed sign-in. A
/// chapter of several files comes as one ZIP, which `BookExport.check`
/// turns down.
extension KavitaClient: BookExporting {
    public func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile {
        switch chapter.format {
        case .pdf:
            let request = try await withAuth { client in try pdfDownloadRequest(chapter, client: client) }
            return OriginalBookFile(request: request, format: .pdf, transport: transport, archives: archives)
        case .epub:
            let request = try await withAuth { client in try chapterFileRequest(chapter, client: client) }
            return OriginalBookFile(request: request, format: .epub, transport: transport, archives: archives) { folder in
                try await self.downloadChapterFile(chapter, into: folder)
            }
        default:
            throw DownloadError.bookNotOffered
        }
    }

    /// `api/Download/chapter` for `chapter`: its file as Kavita keeps it.
    func chapterFileRequest(_ chapter: Chapter, client: HTTPClient) throws -> URLRequest {
        var request = try client.request("GET", "api/Download/chapter", query: ["chapterId": chapter.id])
        // Kavita reads the whole file before it answers.
        request.timeoutInterval = 120
        return request
    }

    /// Inside `withAuth`, so a 401 signs in again as every other call does;
    /// a refusal (400 or 403) doesn't.
    func downloadChapterFile(_ chapter: Chapter, into folder: URL) async throws -> URL {
        try await withAuth { client in
            try await LocalArchiveCache.download(try chapterFileRequest(chapter, client: client), transport: transport,
                                                 into: folder, refusal: DownloadError.kavitaDownloadNotAllowed)
        }
    }
}

/// `-downloadsDemoBooks`: every chapter is the demo EPUB (`SampleBookFile`).
extension SampleLibraryServer: BookExporting {
    public func sharesBookFile(_ chapter: Chapter) -> Bool { servesBooks && chapter.format == .epub }

    public func originalBookFile(for chapter: Chapter) async throws -> OriginalBookFile {
        try await wait()
        guard servesBooks else { throw DownloadError.bookNotOffered }
        let url = config.baseURL.appendingPathComponent("book/\(chapter.id).epub")
        return OriginalBookFile(request: URLRequest(url: url), format: .epub, transport: SampleBookTransport(),
                                archives: .shared)
    }
}

/// Answers every request with the demo EPUB.
struct SampleBookTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw MangaError.notFound }
        return (SampleBookFile.epub(title: "Alice's Adventures in Wonderland"),
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
