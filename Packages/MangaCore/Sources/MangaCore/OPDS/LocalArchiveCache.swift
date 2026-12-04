import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Downloads a comic archive (CBZ/ZIP, CBR/RAR, CB7/7z) that a server only offers as a whole
/// file, unpacks its pages into Caches, and hands back `file://` page URLs
/// the image pipeline can read (`URLSessionTransport` serves file URLs).
/// EPUBs and PDFs are kept the same way (`LocalBookFiles.swift`).
///
/// tvOS may purge Caches at any time; a missing book is simply downloaded
/// again. The oldest books are removed once the folder passes `byteLimit`.
public actor LocalArchiveCache {
    public static let shared = LocalArchiveCache()

    let directory: URL
    let byteLimit: Int
    /// Archives bigger than this aren't opened. They're saved to disk and
    /// read memory-mapped (`downloadFile`), so the limit is about Caches
    /// space (the book plus its unpacked pages), not memory.
    public static let maxArchiveBytes = 600 * 1024 * 1024

    private var inFlight: [String: Task<[URL], Error>] = [:]
    /// Downloads being unpacked into a folder (EPUB, PDF), by key.
    var inFlightFolders: [String: Task<URL, Error>] = [:]
    /// Parsed EPUBs by folder path, so turning sections doesn't re-read
    /// the package each time.
    var packages: [String: EPUBPackage] = [:]

    public init(directory: URL? = nil, byteLimit: Int = 1_500 * 1024 * 1024) {
        let base = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocalArchives", isDirectory: true)
        self.directory = base
        self.byteLimit = byteLimit
    }

    /// Page files for the archive at `url`, downloading it if needed.
    public func pages(for request: URLRequest, transport: HTTPTransport) async throws -> [URL] {
        guard let url = request.url else { throw MangaError.invalidURL("") }
        let key = Self.key(for: url)
        let folder = directory.appendingPathComponent(key, isDirectory: true)
        if let cached = Self.cachedPages(in: folder) {
            touch(folder)
            return cached
        }
        if let running = inFlight[key] { return try await running.value }
        let task = Task { () throws -> [URL] in
            let file = try await Self.downloadFile(request, transport: transport)
            defer { try? FileManager.default.removeItem(at: file) }
            return try Signposts.interval("Archive unpack") {
                try Self.unpack(Self.mapped(file), into: folder)
            }
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let pages = try await task.value
        trim(keeping: folder)
        return pages
    }

    /// Downloads `request` to a temporary file and checks the answer. The
    /// caller removes the file. The body never sits in memory: a 600 MB
    /// archive used to, and was unpacked from there too.
    static func downloadFile(_ request: URLRequest, transport: HTTPTransport) async throws -> URL {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("book-\(UUID().uuidString).download")
        do {
            let response = try await Signposts.asyncInterval("Book download") {
                try await transport.download(request, to: file)
            }
            switch response.statusCode {
            case 200..<300: break
            case 401, 403: throw MangaError.unauthorized
            case 404: throw MangaError.notFound
            default: throw MangaError.http(status: response.statusCode, body: "")
            }
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= maxArchiveBytes else {
                throw MangaError.decoding("This book is too big to open here.")
            }
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// The file's bytes, mapped rather than read: the system pages them in
    /// as the unpacking walks through and can drop them again at will.
    static func mapped(_ file: URL) throws -> Data {
        try Data(contentsOf: file, options: .alwaysMapped)
    }

    /// Writes every image in the archive to `folder` as 0000.ext, 0001.ext…
    /// CBZ/ZIP through `ZipArchive`; CBR/RAR and CB7/7z (or a ZIP it can't
    /// read) through libarchive (`LibArchive`).
    static func unpack(_ data: Data, into folder: URL) throws -> [URL] {
        var zip: ZipArchive?
        if !LibArchive.looksLikeRARor7z(data) {
            do {
                zip = try ZipArchive(data: data)
            } catch ZipArchive.ZipError.notAZip {
                zip = nil
            } catch ZipArchive.ZipError.unsupported {
                zip = nil // ZIP64 or another method: libarchive reads those.
            }
        }
        let images = zip?.imageEntries ?? []
        if zip != nil, images.isEmpty { throw MangaError.decoding("The archive has no pages.") }
        let fm = FileManager.default
        let staging = folder.deletingLastPathComponent()
            .appendingPathComponent(folder.lastPathComponent + ".partial-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            if let zip {
                for (index, entry) in images.enumerated() {
                    let ext = (entry.path as NSString).pathExtension.lowercased()
                    let file = staging.appendingPathComponent(String(format: "%04d.%@", index, ext))
                    try zip.extract(entry).write(to: file)
                }
            } else {
                _ = try LibArchive.unpackImages(data, into: staging)
            }
            try? fm.removeItem(at: folder)
            try fm.moveItem(at: staging, to: folder)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        return cachedPages(in: folder) ?? []
    }

    static func cachedPages(in folder: URL) -> [URL]? {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil),
              !files.isEmpty else { return nil }
        return files.filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func touch(_ folder: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
    }

    /// Removes the least recently opened books until under the limit.
    func trim(keeping current: URL) {
        let fm = FileManager.default
        guard let books = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        func size(_ folder: URL) -> Int {
            // Unpacked EPUBs have subfolders.
            guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
            var total = 0
            for case let file as URL in walker {
                total += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            }
            return total
        }
        var entries = books.map { book -> (URL, Date, Int) in
            let date = (try? book.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return (book, date, size(book))
        }.sorted { $0.1 < $1.1 }
        var total = entries.reduce(0) { $0 + $1.2 }
        while total > byteLimit, let oldest = entries.first {
            entries.removeFirst()
            guard oldest.0.standardizedFileURL != current.standardizedFileURL else { continue }
            try? fm.removeItem(at: oldest.0)
            total -= oldest.2
        }
    }

    /// A file-system-safe key for a URL (credentials are never in it).
    static func key(for url: URL) -> String {
        let text = url.absoluteString
        #if canImport(CryptoKit)
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        #else
        // FNV-1a, for Linux test runs.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
        #endif
    }
}
