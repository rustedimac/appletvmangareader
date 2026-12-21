import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The built-in Books library: EPUBs, PDFs and comic archives that other
/// apps hand to the app (Open in, the share sheet), copied into a folder
/// only the app manages and read by the Folder reader
/// (`FolderLibraryClient`).
///
/// - The folder is in Application Support, not Documents, so it doesn't
///   show in the Files app; the app adds and deletes its books
///   (`BooksStore`).
/// - It's a Folder server with a fixed id, like the Free Library's, so
///   favorites and progress survive it being removed and added back. The
///   first book opened adds it; removing it deletes its books.
/// - Only iPhone and iPad have it: Apple TV can't receive a file, and a
///   Books server that reaches Apple TV (a backup) shows why it's empty.
public enum BooksLibrary {
    public static let serverID = UUID(uuidString: "B00C5000-0000-4000-8000-0000000000B1")!

    public static let name = "Books"

    /// The saved address. It stands for `folder`, whose real path changes
    /// when the app is updated, the way `LocalFolderAccess.onThisDeviceURL`
    /// stands for Documents.
    public static let baseURL = URL(string: "file:///ato-books/")!

    public static var config: ServerConfig {
        ServerConfig(id: serverID, kind: .folder, name: name, baseURL: baseURL)
    }

    /// Application Support/Books. Not created here.
    public static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Books", isDirectory: true)
    }

    public static func isBooks(_ config: ServerConfig) -> Bool { config.id == serverID }
    public static func isBooks(_ serverID: UUID) -> Bool { serverID == self.serverID }

    /// Why the books can't be read on this device.
    public static let elsewhereReason = "Books are kept on the iPhone or iPad they were opened on."

    /// Shown on the Books screen in Settings.
    public static let about = """
        Books you open in \(AppName.written) from another app are copied here: EPUB, PDF and comic \
        archives (CBZ, CBR, CB7). The originals stay where they were. Books stay on this device and \
        don't show in the Files app.
        """
}

public extension AppState {
    var hasBooksLibrary: Bool { server(BooksLibrary.serverID) != nil }

    /// Adds Books when it isn't there. Returns true when it was added.
    @discardableResult
    mutating func installBooksLibraryIfNeeded() -> Bool {
        guard !hasBooksLibrary else { return false }
        addServer(BooksLibrary.config)
        return true
    }
}

// MARK: - The books

/// A book copied into Books, as the store's list (`.books.json`) keeps it.
public struct BooksEntry: Codable, Hashable, Sendable {
    public var id: UUID
    /// SHA-256 of the file, so the same book isn't copied twice.
    public var fingerprint: String
    /// Path in the Books folder: "<series>/<file>", or "<file>" for a book
    /// that is a series of its own.
    public var path: String
    public var title: String
    public var series: String?
    public var size: Int
    public var added: Date

    public init(id: UUID = UUID(), fingerprint: String, path: String, title: String, series: String?, size: Int,
                added: Date) {
        self.id = id
        self.fingerprint = fingerprint
        self.path = path
        self.title = title
        self.series = series
        self.size = size
        self.added = added
    }

    /// The series to open, in the Folder reader's ids: its folder, or the
    /// file itself for a series of one.
    public var seriesID: String {
        let parent = FolderPath.parent(path)
        return parent.isEmpty ? FolderItemID(path: path, isFile: true).rawValue : FolderItemID(path: parent, isFile: false).rawValue
    }

    /// The book's chapter id in the Folder reader.
    public var chapterID: String { FolderItemID(path: path, isFile: true).rawValue }
}

/// What `BooksStore.importBook` did.
public struct BooksImport: Equatable, Sendable {
    public var book: BooksEntry
    /// False when the same file was already in Books; nothing was copied.
    public var isNew: Bool
}

/// Why a file can't go into Books, worded for the person.
public enum BookImportError: Error, LocalizedError, Equatable, Sendable {
    case copyProtected
    case passwordLocked
    case notABook
    /// A RAR or 7z whose pages can't be read: locked with a password, or a
    /// 7z packed with BZip2.
    case unreadableArchive
    case damaged
    case unreadable
    case couldNotCopy(String)

    public var errorDescription: String? {
        switch self {
        case .copyProtected: return "This book is copy-protected, so \(AppName.written) can't open it."
        case .passwordLocked: return "This PDF is locked with a password, so \(AppName.written) can't open it."
        case .notABook: return "This file isn't an EPUB, PDF or comic archive, so \(AppName.written) can't open it."
        case .unreadableArchive: return "\(AppName.written) can't read the pages in this comic archive."
        case .damaged: return "This book is damaged, so \(AppName.written) can't open it."
        case .unreadable: return "\(AppName.written) couldn't read this file."
        case .couldNotCopy(let reason): return "The book couldn't be added to Books: \(reason)"
        }
    }
}

/// The Books folder: adds books, deletes them, and keeps `.books.json`
/// (hidden, so the Folder reader skips it) with each book's fingerprint.
/// The app's own copy lives in `BooksLibrary.folder`; tests pass a
/// temporary folder.
public struct BooksStore: Sendable {
    public let root: URL

    public init(root: URL = BooksLibrary.folder) {
        self.root = root.standardizedFileURL
    }

    static let manifestName = ".books.json"
    /// One change to the folder at a time, across every store.
    private static let lock = NSLock()

    // MARK: Reading

    /// The books, oldest first, leaving out any whose file is gone.
    public func books() -> [BooksEntry] {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return loadManifest().filter { fileExists($0.path) }
    }

    // MARK: Adding

    /// Copies a book into Books and returns its entry. The original stays
    /// where it is. A file already in Books (same fingerprint) isn't
    /// copied again: its entry comes back with `isNew` false.
    ///
    /// - EPUBs go in a folder named after the series in their own details
    ///   (calibre's `calibre:series`, or EPUB 3's `belongs-to-collection`),
    ///   named by their title, with "Vol. N - " in front when the series
    ///   number isn't in the title already.
    /// - Comic archives go in a folder named after their ComicInfo.xml
    ///   series, under their own file name.
    /// - Anything else, and PDFs, lie loose: a series of one.
    ///
    /// Throws `BookImportError` for copy-protected EPUBs, password-locked
    /// PDFs, and files that aren't real EPUBs, PDFs or comic archives.
    public func importBook(at file: URL, now: Date = Date()) throws -> BooksImport {
        let data: Data
        do {
            data = try Data(contentsOf: file, options: .alwaysMapped)
        } catch {
            throw BookImportError.unreadable
        }
        let info = try BookInspection(data: data, fileURL: file)
        let fingerprint = Self.fingerprint(data)

        Self.lock.lock()
        defer { Self.lock.unlock() }
        var manifest = loadManifest().filter { fileExists($0.path) }
        if let existing = manifest.first(where: { $0.fingerprint == fingerprint }) {
            return BooksImport(book: existing, isNew: false)
        }
        let fm = FileManager.default
        let folderName = info.series.map { Self.safeName($0, fallback: "Series") }
        let folder = folderName.map { root.appendingPathComponent($0, isDirectory: true) } ?? root
        let base = Self.safeName(info.fileBaseName, fallback: "Book")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = Self.unusedName(base: base, ext: info.fileExtension, in: folder)
            let copy = folder.appendingPathComponent(name)
            try fm.copyItem(at: file, to: copy)
            let path = folderName.map { $0 + "/" + name } ?? name
            // Whole seconds, as `.books.json` keeps them.
            let added = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
            let entry = BooksEntry(fingerprint: fingerprint, path: path, title: info.title, series: info.series,
                                   size: data.count, added: added)
            manifest.append(entry)
            do {
                try saveManifest(manifest)
            } catch {
                // Unlisted, it would be copied again as "Name (2)".
                try? fm.removeItem(at: copy)
                throw error
            }
            return BooksImport(book: entry, isNew: true)
        } catch {
            throw BookImportError.couldNotCopy(error.localizedDescription)
        }
    }

    // MARK: Deleting

    /// Deletes the book with this Folder chapter id ("f:<path>") and its
    /// series folder once that's empty. Returns true when its series is
    /// gone with it.
    @discardableResult
    public func deleteBook(chapterID: String) throws -> Bool {
        guard let id = FolderItemID(chapterID), id.isFile else { throw MangaError.notFound }
        Self.lock.lock()
        defer { Self.lock.unlock() }
        let fm = FileManager.default
        let file = url(for: id.path)
        if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
        var manifest = loadManifest()
        manifest.removeAll { $0.path == id.path || !fileExists($0.path) }
        try saveManifest(manifest)
        let parent = FolderPath.parent(id.path)
        guard !parent.isEmpty else { return true }
        let folder = url(for: parent)
        let left = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }
        guard left.isEmpty else { return false }
        try? fm.removeItem(at: folder)
        return true
    }

    /// Deletes every book, and the folder.
    public func removeAll() throws {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        try FileManager.default.removeItem(at: root)
    }

    // MARK: Helpers

    private func url(for path: String) -> URL {
        path.split(separator: "/").reduce(root) { $0.appendingPathComponent(String($1)) }
    }

    private func fileExists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: url(for: path).path)
    }

    private func loadManifest() -> [BooksEntry] {
        guard let data = FileManager.default.contents(atPath: root.appendingPathComponent(Self.manifestName).path) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([BooksEntry].self, from: data)) ?? []
    }

    private func saveManifest(_ manifest: [BooksEntry]) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: root.appendingPathComponent(Self.manifestName), options: .atomic)
    }

    /// "Name.epub", else "Name (2).epub", "Name (3).epub"…
    static func unusedName(base: String, ext: String, in folder: URL) -> String {
        var n = 1
        while true {
            let name = (n == 1 ? base : "\(base) (\(n))") + "." + ext
            if !FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) { return name }
            n += 1
        }
    }

    /// A file or folder name the Folder reader shows and doesn't skip: no
    /// "/" ":" "\" or control characters, no leading "." or "~$", at most
    /// 120 characters.
    static func safeName(_ text: String, fallback: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) {
                scalars.append(" ")
            } else if scalar == "/" || scalar == ":" || scalar == "\\" {
                scalars.append("-")
            } else {
                scalars.append(scalar)
            }
        }
        var name = String(scalars).components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
        while name.hasPrefix(".") || name.hasPrefix("~$") { name.removeFirst() }
        name = String(name.prefix(120)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard !name.isEmpty, !FolderLayout.ignoredNames.contains(name.lowercased()) else { return fallback }
        return name
    }

    /// SHA-256 of the file, as hex.
    static func fingerprint(_ data: Data) -> String {
        #if canImport(CryptoKit)
        var hasher = SHA256()
        let chunk = 4 << 20
        var start = data.startIndex
        while start < data.endIndex {
            let end = min(start + chunk, data.endIndex)
            hasher.update(data: data[start..<end])
            start = end
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        #else
        // FNV-1a and the size, where CryptoKit isn't available.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(format: "%016llx-%d", hash, data.count)
        #endif
    }
}

// MARK: - What a file is

/// What a file handed to the app is, from its bytes (not its name): an
/// EPUB, a PDF or a comic archive, with the title and series it says, the
/// name it's saved under, and the checks that refuse it.
struct BookInspection: Equatable {
    enum Kind: Equatable { case epub, pdf, zipComic, rarOr7zComic }

    var kind: Kind
    var title: String
    var series: String?
    /// The saved file's name without its extension.
    var fileBaseName: String
    var fileExtension: String

    init(data: Data, fileURL: URL) throws {
        let originalBase = fileURL.deletingPathExtension().lastPathComponent
        let originalExt = fileURL.pathExtension.lowercased()
        if Self.isPDF(data) {
            try Self.checkPDF(fileURL)
            kind = .pdf
            title = originalBase
            fileBaseName = originalBase
            fileExtension = "pdf"
            return
        }
        if LibArchive.looksLikeRARor7z(data) {
            let found = LibArchive.coverAndComicInfo(data, isWhole: true)
            guard found.cover != nil else { throw BookImportError.unreadableArchive }
            kind = .rarOr7zComic
            series = found.comicInfo.flatMap(ComicInfo.parse)?.series.flatMap(Self.clean)
            title = originalBase
            fileBaseName = originalBase
            let isRAR = data.starts(with: [0x52, 0x61, 0x72, 0x21])
            let fitting = isRAR ? ["cbr", "rar"] : ["cb7", "7z"]
            fileExtension = fitting.contains(originalExt) ? originalExt : fitting[0]
            return
        }
        guard data.starts(with: [0x50, 0x4B]) else { throw BookImportError.notABook }
        let zip: ZipArchive
        do {
            zip = try ZipArchive(data: data)
        } catch ZipArchive.ZipError.notAZip {
            throw BookImportError.notABook
        } catch {
            throw BookImportError.damaged
        }
        let files = zip.entries.filter { !$0.isDirectory }
        func entry(_ path: String) -> ZipArchive.Entry? {
            files.first { $0.path == path } ?? files.first { $0.path.caseInsensitiveCompare(path) == .orderedSame }
        }
        if let container = entry("META-INF/container.xml") {
            // An EPUB. Copy protection first: its package may be encrypted.
            if entry("META-INF/rights.xml") != nil || entry("META-INF/sinf.xml") != nil {
                throw BookImportError.copyProtected
            }
            if let encryption = entry("META-INF/encryption.xml") {
                let xml = (try? zip.extract(encryption)) ?? Data()
                if EncryptionDocument(xml).resources.contains(where: { !Self.fontObfuscations.contains($0.algorithm) }) {
                    throw BookImportError.copyProtected
                }
            }
            guard let containerXML = try? zip.extract(container),
                  let opfPath = XMLScan.firstAttribute("full-path", ofElement: "rootfile", in: containerXML),
                  let opfEntry = entry(opfPath.removingPercentEncoding ?? opfPath),
                  let opf = try? zip.extract(opfEntry) else {
                throw BookImportError.damaged
            }
            let details = EPUBSeriesInfo(opf: opf)
            let bookTitle = details.title.flatMap(Self.clean) ?? originalBase
            let bookSeries = details.series.flatMap(Self.clean)
            var base = bookTitle
            if let bookSeries, let index = details.index {
                let parsed = FolderChapterName(bookTitle, seriesTitle: bookSeries)
                if parsed.volume != index, !(parsed.volume == nil && parsed.chapter == index) {
                    base = "Vol. \(Self.number(index)) - " + bookTitle
                }
            }
            kind = .epub
            title = bookTitle
            series = bookSeries
            fileBaseName = base
            fileExtension = "epub"
            return
        }
        guard !zip.imageEntries.isEmpty else { throw BookImportError.notABook }
        kind = .zipComic
        if let info = files.first(where: { FolderPath.name($0.path).caseInsensitiveCompare("ComicInfo.xml") == .orderedSame }),
           let xml = try? zip.extract(info) {
            series = ComicInfo.parse(xml)?.series.flatMap(Self.clean)
        }
        title = originalBase
        fileBaseName = originalBase
        fileExtension = ["cbz", "zip"].contains(originalExt) ? originalExt : "cbz"
    }

    /// Font obfuscation (IDPF's, and Adobe's older one) only hides fonts;
    /// the book itself is readable. Anything else is copy protection.
    static let fontObfuscations: Set<String> = [EPUBDetails.fontObfuscation, "http://ns.adobe.com/pdf/enc#RC"]

    /// "%PDF" near the start (readers allow a little junk before it).
    static func isPDF(_ data: Data) -> Bool {
        data.prefix(1024).range(of: Data("%PDF".utf8)) != nil
    }

    /// Read from the file, so a big PDF isn't copied into memory.
    static func checkPDF(_ file: URL) throws {
        #if canImport(CoreGraphics)
        guard let document = CGPDFDocument(file as CFURL) else { throw BookImportError.damaged }
        if document.isEncrypted, !document.unlockWithPassword("") { throw BookImportError.passwordLocked }
        #endif
    }

    static func clean(_ text: String) -> String? {
        let trimmed = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 3 → "3", 3.5 → "3.5".
    static func number(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e9 ? String(Int(value)) : String(value)
    }
}

/// The title and series in an EPUB's package document: the first
/// `dc:title`; EPUB 3's `belongs-to-collection` (a "series" collection, or
/// one with no type) with its `group-position`; else calibre's
/// `calibre:series` and `calibre:series_index`.
struct EPUBSeriesInfo: Equatable {
    var title: String?
    var series: String?
    var index: Double?

    init(opf data: Data) {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        title = delegate.title
        let collections = delegate.collections.filter { collection in
            let type = delegate.refinements[collection.id]?["collection-type"]?.lowercased()
            return type == nil || type == "series"
        }
        if let collection = collections.first(where: { !$0.name.isEmpty }) {
            series = collection.name
            index = delegate.refinements[collection.id]?["group-position"].flatMap(Self.number)
        } else if let name = delegate.calibreSeries, !name.isEmpty {
            series = name
            index = delegate.calibreIndex.flatMap(Self.number)
        }
    }

    static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var title: String?
        var calibreSeries: String?
        var calibreIndex: String?
        var collections: [(id: String, name: String)] = []
        /// Refinements by the refined id: property → value.
        var refinements: [String: [String: String]] = [:]
        private var text = ""
        private var capture: Capture?

        enum Capture {
            case title
            case collection(id: String)
            case refinement(id: String, property: String)
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            switch XMLScan.local(elementName) {
            case "title" where title == nil:
                capture = .title
                text = ""
            case "meta":
                if let name = attributes["name"] {
                    switch name.lowercased() {
                    case "calibre:series": calibreSeries = attributes["content"]?.trimmingCharacters(in: .whitespacesAndNewlines)
                    case "calibre:series_index": calibreIndex = attributes["content"]
                    default: break
                    }
                }
                guard let property = attributes["property"] else { return }
                if property == "belongs-to-collection" {
                    capture = .collection(id: attributes["id"] ?? "")
                    text = ""
                } else if let refines = attributes["refines"], refines.hasPrefix("#") {
                    capture = .refinement(id: String(refines.dropFirst()), property: property)
                    text = ""
                }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if capture != nil { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            guard let current = capture else { return }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch (current, XMLScan.local(elementName)) {
            case (.title, "title"):
                title = value.isEmpty ? nil : value
            case (.collection(let id), "meta"):
                collections.append((id, value))
            case (.refinement(let id, let property), "meta"):
                refinements[id, default: [:]][property] = value
            default:
                return
            }
            capture = nil
        }
    }
}
