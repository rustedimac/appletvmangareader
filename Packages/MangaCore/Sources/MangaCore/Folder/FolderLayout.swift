import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// How the Folder type reads a tree of files as libraries, series and
/// chapters (docs/FOLDERS.md):
///
/// - Each top-level folder that holds only folders is a library. When the
///   root itself holds series (or loose books), those form one more
///   library, named after the server (or "Other" next to real libraries).
///   A top-level folder is a series rather than a library when pictures
///   lie in it, or when most of its subfolders are named like volumes or
///   chapters ("Vol 1", "Chapter 3", "01화").
/// - A folder inside a library is a series. Its archives (CBZ, ZIP, CBR,
///   RAR, CB7, 7Z), PDFs, EPUBs and text files are its chapters, and so is
///   each subfolder of images. Books and picture folders one subfolder
///   down count too ("Vol 1/Chapter 1.cbz", "Vol 1/Chapter 1/001.jpg"),
///   and come before loose chapters, with specials and extras last.
///   Pictures directly in the series folder are one chapter. Text files
///   are chapters only where there's nothing else to read.
/// - A book file directly in a library is a series of one.
/// - Hidden files and NAS system folders (@eaDir, #recycle…) are skipped.
public enum FolderLayout {
    public enum ItemKind: Equatable, Sendable {
        case archive
        case pdf
        case epub
        case text
        case image
        case other

        var contentKind: ContentKind {
            switch self {
            case .archive: return .comicArchive
            case .pdf: return .pdf
            case .epub: return .epub
            case .text: return .text
            case .image, .other: return .other
            }
        }

        var contentFormat: ContentFormat? {
            switch self {
            case .archive, .image: return .images
            case .pdf: return .pdf
            case .epub: return .epub
            case .text: return .text
            case .other: return nil
            }
        }

        /// A file that opens as a chapter on its own.
        var isBook: Bool { self == .archive || self == .pdf || self == .epub || self == .text }
    }

    /// More top-level folders than this and they're all taken as series
    /// without looking inside (see `FolderLibraryClient.rootLayout`).
    static let probeLimit = 20

    static let archiveExtensions: Set<String> = ["cbz", "zip", "cbr", "rar", "cb7", "7z"]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "avif", "bmp", "jxl"]
    /// Names (without extension) of a series folder's cover picture.
    static let coverNames: Set<String> = ["cover", "folder", "poster", "series"]
    /// Folders NAS systems and other computers leave behind.
    static let ignoredNames: Set<String> = [
        "@eadir", "#recycle", "#snapshot", "$recycle.bin", "system volume information", "__macosx",
        "lost+found", ".trash", ".trashes", ".spotlight-v100", ".fseventsd", "thumbs.db", "desktop.ini",
    ]

    public static func kind(of entry: FolderEntry) -> ItemKind {
        guard !entry.isDirectory else { return .other }
        let ext = entry.fileExtension
        if archiveExtensions.contains(ext) { return .archive }
        if imageExtensions.contains(ext) { return .image }
        switch ext {
        case "pdf": return .pdf
        case "epub", "kepub": return .epub
        case "txt": return .text
        default: return .other
        }
    }

    public static func isIgnored(_ entry: FolderEntry) -> Bool {
        entry.name.hasPrefix(".") || entry.name.hasPrefix("~$") || ignoredNames.contains(entry.name.lowercased())
    }

    static func visible(_ entries: [FolderEntry]) -> [FolderEntry] {
        entries.filter { !isIgnored($0) }
    }

    /// A folder whose own files make it a series (books or pictures).
    static func holdsReadables(_ children: [FolderEntry]) -> Bool {
        !books(in: children).isEmpty || !pictures(in: children).isEmpty
    }

    /// The pictures lying in a folder, a series' cover picture excluded.
    static func pictures(in children: [FolderEntry]) -> [FolderEntry] {
        visible(children).filter { !$0.isDirectory && kind(of: $0) == .image && !isCover($0) }
    }

    /// The book files lying in a folder. A text file only counts when the
    /// folder holds nothing else to read: next to archives or pictures it's
    /// a note that came with them (`source.txt`, `credits.txt`, a
    /// downloader's `external_links.txt`), not a chapter.
    static func books(in children: [FolderEntry]) -> [FolderEntry] {
        let files = visible(children).filter { !$0.isDirectory && kind(of: $0).isBook }
        let comics = files.filter { kind(of: $0) != .text }
        let hasPictures = visible(children).contains { !$0.isDirectory && kind(of: $0) == .image }
        return comics.isEmpty && !hasPictures ? files : comics
    }

    /// Folder names that read as a volume or chapter of one series rather
    /// than a series of its own: "Vol 1", "v01", "Chapter 3", "Ch.12",
    /// "c001", "Season 2", "#5", "第3話", "01화", "6권 04화", "제5화", or
    /// just a number ("12", "08-09", "1,2"). The same markers Kavita and the
    /// mdownloader naming rules read.
    static func looksLikeChapterOrVolume(_ name: String) -> Bool {
        let text = NaturalSort.droppingTags(name)
        let patterns = [
            #"(?i)(^|[\s_\-.])(vol(ume)?|v|ch(ap(ter)?)?|c|ep(isode)?|part|season|s|tome|t|book|#)\.?\s*\d"#,
            #"第\s*[0-9０-９〇一二三四五六七八九十百千]+\s*[話话章巻卷回集部]"#,
            #"[0-9０-９]+\s*(화|話|话|권|巻|卷|편|회|章|集)"#,
            #"제\s*[0-9]+"#,
            #"^[\s\d.,~\-]+$"#,
            // mdownloader's label for a one-shot's only chapter.
            #"(?i)^\s*(general|단편|one-?shot)\s*$"#,
        ]
        return patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    /// Extras that sit beside a series' chapters, or beside a chapter's
    /// pages (mdownloader's `Extra/`): specials, omake, bonus pages.
    static func isExtras(_ name: String) -> Bool {
        name.trimmingCharacters(in: .whitespaces)
            .range(of: #"(?i)^(specials?|extras?|omake|bonus|sp|番外編?|おまけ|번외편?|외전|특별편?)$"#,
                   options: .regularExpression) != nil
    }

    /// Natural order by name ("Vol 2" before "Vol 10"), extensions ignored.
    static func sorted(_ entries: [FolderEntry]) -> [FolderEntry] {
        entries.sorted { NaturalSort.areInIncreasingOrder($0.name, $1.name, options: .ignoringExtension) }
    }

    static func isCover(_ entry: FolderEntry) -> Bool {
        kind(of: entry) == .image && coverNames.contains(entry.baseName.lowercased())
    }
}

// MARK: - Ids

/// Series and chapter ids: "d:<folder path>" for a folder, "f:<file path>"
/// for a file. Paths are from the share's root, so they stay the same as
/// long as nothing is renamed or moved.
struct FolderItemID: Hashable, Sendable {
    var path: String
    var isFile: Bool

    init(path: String, isFile: Bool) {
        self.path = path
        self.isFile = isFile
    }

    init?(_ raw: String) {
        guard raw.count >= 2 else { return nil }
        let prefix = raw.prefix(2)
        guard prefix == "d:" || prefix == "f:" else { return nil }
        let path = String(raw.dropFirst(2))
        guard FolderPath.components(path) != nil else { return nil }
        self.path = path
        isFile = prefix == "f:"
    }

    var rawValue: String { (isFile ? "f:" : "d:") + path }

    /// The top-level folder it's in; nil at the top level.
    var topFolder: FolderItemID? {
        path.contains("/") ? FolderItemID(path: String(path.prefix { $0 != "/" }), isFile: false) : nil
    }
}

/// The library id of the share's root (its loose series and books).
let folderRootCategoryID = "/"

// MARK: - Page and cover URLs

/// URLs of files inside a Folder server, for the image pipeline and the
/// archive cache:
/// `mangafolder://<server id>/file?p=<path>&v=<version>` for a file, and
/// `mangafolder://<server id>/cover?s=<series id>&v=<version>` for a
/// series' cover (a cover picture, or the first page of its first
/// chapter). `URLSessionTransport` hands them to `FolderRoutes`; the
/// version changes when the file does, so caches don't serve old copies.
public enum FolderURL {
    public static let scheme = "mangafolder"

    enum Target: Equatable {
        case file(String)
        case cover(String)
        /// A chapter's first page (`chapterCover`), with the file's version.
        case chapterCover(String, version: String?)
    }

    static func file(server: UUID, path: String, version: String?) -> URL {
        make(server: server, kind: "file", key: "p", value: path, version: version)
    }

    static func cover(server: UUID, seriesID: String, version: String?) -> URL {
        make(server: server, kind: "cover", key: "s", value: seriesID, version: version)
    }

    /// The first page of a chapter (a picture folder or a book file), for
    /// its tile in a series page's chapter grid.
    static func chapterCover(server: UUID, chapterID: String, version: String?) -> URL {
        make(server: server, kind: "chapter", key: "c", value: chapterID, version: version)
    }

    static func make(server: UUID, kind: String, key: String, value: String, version: String?) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = server.uuidString.lowercased()
        c.path = "/" + kind
        c.queryItems = [URLQueryItem(name: key, value: value)] + (version.map { [URLQueryItem(name: "v", value: $0)] } ?? [])
        return c.url!
    }

    static func parse(_ url: URL) -> (server: UUID, target: Target)? {
        guard url.scheme == scheme, let host = url.host, let server = UUID(uuidString: host),
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = c.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        switch c.path {
        case "/file": return value("p").map { (server, .file($0)) }
        case "/cover": return value("s").map { (server, .cover($0)) }
        case "/chapter": return value("c").map { (server, .chapterCover($0, version: value("v"))) }
        default: return nil
        }
    }

    /// A version string for a file or folder: its size and modified time.
    static func version(size: Int?, modified: Date?) -> String? {
        guard size != nil || modified != nil else { return nil }
        let time = modified.map { String(Int($0.timeIntervalSince1970)) } ?? "-"
        return "\(size.map(String.init) ?? "-")-\(time)"
    }
}

/// Answers `mangafolder://` requests from the image pipeline, which uses
/// its own transport. Each Folder client registers itself when it's made;
/// the newest client for a server wins.
public final class FolderRoutes: @unchecked Sendable {
    public static let shared = FolderRoutes()

    public typealias Handler = @Sendable (URL) async throws -> Data

    private let lock = NSLock()
    private var handlers: [UUID: Handler] = [:]

    public init() {}

    public func register(_ server: UUID, handler: @escaping Handler) {
        lock.lock()
        handlers[server] = handler
        lock.unlock()
    }

    public func remove(_ server: UUID) {
        lock.lock()
        handlers[server] = nil
        lock.unlock()
    }

    func handler(for server: UUID) -> Handler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[server]
    }

    /// The answer to a `mangafolder://` request, as an HTTP response: 200
    /// with the bytes, 401 for a rejected login, 404 for a missing file. Any
    /// other failure is thrown, so a lost connection is tried again.
    public func respond(to request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(string: "\(FolderURL.scheme)://invalid")!
        func reply(_ status: Int, _ data: Data = Data()) -> (Data, HTTPURLResponse) {
            (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        guard let (server, _) = FolderURL.parse(url), let handler = handler(for: server) else { return reply(404) }
        do {
            return reply(200, try await handler(url))
        } catch MangaError.unauthorized {
            return reply(401)
        } catch MangaError.notFound {
            return reply(404)
        }
    }
}

/// The transport a Folder client hands the archive cache: answers its own
/// `mangafolder://` URLs straight from the source (errors kept, so a
/// rejected login reaches the reader), anything else through `inner`.
/// Downloads go to disk through `downloader`, a piece at a time.
struct FolderTransport: HTTPTransport {
    typealias Downloader = @Sendable (URL, URL) async throws -> Void

    let handler: FolderRoutes.Handler
    let downloader: Downloader
    let inner: HTTPTransport

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, url.scheme == FolderURL.scheme else { return try await inner.send(request) }
        let data = try await handler(url)
        return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        guard let url = request.url, url.scheme == FolderURL.scheme else { return try await inner.download(request, to: file) }
        try await downloader(url, file)
        return HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
    }
}
