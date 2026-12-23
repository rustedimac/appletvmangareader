import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where a book chapter's whole file comes from (docs/DOWNLOADS.md §7):
/// the request (with the server's auth) and what kind of file it is.
public struct BookFileRequest: Sendable {
    public var request: URLRequest
    public var kind: ContentKind

    public init(request: URLRequest, kind: ContentKind) {
        self.request = request
        self.kind = kind
    }

    /// The file name a downloaded book is saved as.
    public var fileName: String { kind == .text ? "book.txt" : "book.epub" }
}

/// A server that hands out a book chapter (EPUB or text) as one file, so it
/// can be downloaded for offline reading: OPDS catalogs, Calibre, Komga,
/// Stump.
/// Kavita serves EPUBs section by section, so its books don't download yet.
public protocol BookFileSource: MangaServer {
    func bookFile(for chapter: Chapter) async throws -> BookFileRequest
}

extension BookFileSource {
    /// At the address in use: a background download doesn't go through the
    /// client's own requests, which find it by themselves.
    func atAddressInUse(_ download: DownloadedBook) -> BookFileRequest {
        var request = download.request
        request.url = request.url.map { ServerAddressRouter.shared.rewrite($0, for: config) }
        return BookFileRequest(request: authorize(request), kind: download.kind)
    }
}

extension OPDSClient: BookFileSource {
    public func bookFile(for chapter: Chapter) async throws -> BookFileRequest {
        guard let book = await book(chapter), let download = download(book) else { throw MangaError.notFound }
        return atAddressInUse(download)
    }
}

extension CalibreClient: BookFileSource {
    public func bookFile(for chapter: Chapter) async throws -> BookFileRequest {
        atAddressInUse(try await download(chapter))
    }
}

extension StumpClient: BookFileSource {
    public func bookFile(for chapter: Chapter) async throws -> BookFileRequest {
        // A password login may have run out while other books downloaded.
        try await checkLogin()
        let download = try await download(chapter)
        return BookFileRequest(request: download.request, kind: download.kind)
    }
}

extension KomgaClient: BookFileSource {
    public func bookFile(for chapter: Chapter) async throws -> BookFileRequest {
        atAddressInUse(try download(chapter))
    }
}

/// A downloaded book chapter's file, in the chapter folder (`chapter.json`).
public struct DownloadedBookFile: Codable, Hashable, Sendable {
    /// "book.epub" or "book.txt".
    public var file: String
    /// "epub" or "text".
    public var kind: String
    /// An EPUB is also unpacked here, for reading.
    public var folder: String?

    public init(file: String, kind: String, folder: String? = nil) {
        self.file = file
        self.kind = kind
        self.folder = folder
    }

    public var isEPUB: Bool { kind == "epub" }
}

/// A downloaded book, read from the device by the book reader.
public enum LocalBook: Sendable {
    case epub(EPUBPackage)
    case text(String)

    public func manifest(title: String) -> BookManifest {
        switch self {
        case .epub(let package):
            var manifest = package.manifest
            if manifest.title.isEmpty { manifest.title = title }
            return manifest
        case .text(let text):
            return BookManifest(title: title, sectionCount: DownloadedBook.textSections(text).count)
        }
    }

    public func section(_ index: Int) throws -> BookSection {
        switch self {
        case .epub(let package):
            return try package.section(index)
        case .text(let text):
            let parts = DownloadedBook.textSections(text)
            guard parts.indices.contains(index) else { throw MangaError.notFound }
            return PlainTextBookParser.parse(parts[index], section: index)
        }
    }

    /// Text decoding the way the online book reader does it.
    static func decode(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }
}

/// The book reader's server for downloaded books: manifest and sections
/// from the device, everything else (progress) from the wrapped client.
public final class OfflineBookServer: OfflineServer, BookProviding, @unchecked Sendable {
    private let book: @Sendable (Chapter) -> LocalBook?
    private let online: BookProviding?

    /// `book` returns the local book for a complete download; other
    /// chapters go to `online` when the server reads books itself.
    public init(base: MangaServer, book: @escaping @Sendable (Chapter) -> LocalBook?) {
        self.book = book
        self.online = base.unfiltered as? BookProviding
        super.init(base: base, offlinePages: { _ in nil })
    }

    public func bookManifest(for chapter: Chapter) async throws -> BookManifest {
        if let local = book(chapter) { return local.manifest(title: chapter.title) }
        guard let online else { throw MangaError.notFound }
        return try await online.bookManifest(for: chapter)
    }

    public func bookSection(_ index: Int, of chapter: Chapter) async throws -> BookSection {
        if let local = book(chapter) { return try local.section(index) }
        guard let online else { throw MangaError.notFound }
        return try await online.bookSection(index, of: chapter)
    }

    public func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument? {
        if let local = book(chapter) { return try local.document(index) }
        return try await online?.bookDocument(index, of: chapter)
    }

    /// Downloaded books aren't Kavita's pages, so its path may not fit them.
    public func bookScrollMark(for chapter: Chapter) async -> BookScrollMark? {
        book(chapter) == nil ? await online?.bookScrollMark(for: chapter) : nil
    }
}

/// Highlights go to the server behind the download. A downloaded book's
/// pages aren't the server's, so its list (and new highlights, which need
/// the server's page paths) waits until the book is read online.
extension OfflineBookServer: BookHighlightSyncing {
    private func sync(_ chapter: Chapter?) throws -> BookHighlightSyncing {
        guard let online = online as? BookHighlightSyncing, chapter.map({ book($0) == nil }) ?? true else {
            throw MangaError.notFound
        }
        return online
    }

    public func bookHighlights(for chapter: Chapter) async throws -> [ServerBookHighlight] {
        try await sync(chapter).bookHighlights(for: chapter)
    }

    public func addBookHighlight(_ highlight: BookHighlight, chapter: Chapter) async throws -> Int {
        try await sync(chapter).addBookHighlight(highlight, chapter: chapter)
    }

    public func updateBookHighlight(_ highlight: BookHighlight) async throws {
        try await sync(nil).updateBookHighlight(highlight)
    }

    public func removeBookHighlight(serverID: Int) async throws {
        try await sync(nil).removeBookHighlight(serverID: serverID)
    }
}
