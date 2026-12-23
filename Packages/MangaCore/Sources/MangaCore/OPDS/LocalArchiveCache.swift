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
    /// Books that have to be read into memory (files on a Folder source,
    /// a page inside an archive) stop at this size. Downloads from a web
    /// server go to disk (`download(_:transport:)`) and have no cap.
    public static let maxArchiveBytes = 600 * 1024 * 1024

    private var inFlight: [String: Task<[URL], Error>] = [:]
    /// Downloads being unpacked into a folder (EPUB, PDF), by key.
    var inFlightFolders: [String: Task<URL, Error>] = [:]
    /// Parsed EPUBs by folder path, so turning sections doesn't re-read
    /// the package each time.
    var packages: [String: EPUBPackage] = [:]
    /// Page lists of PDFs being read while they download (`RangedPDF`).
    var streamingPages: [String: [PageDescriptor]] = [:]
    var openingStreams: [String: Task<[PageDescriptor], Error>] = [:]
    /// Progress of each running download, shared by everyone waiting for it.
    var progressFanOuts: [String: DownloadProgress] = [:]
    /// How many tasks wait for each running download (`wait(for:key:)`).
    var waiters: [String: Int] = [:]
    /// Stops each running download.
    var cancellers: [String: @Sendable () -> Void] = [:]
    /// How long a download nobody waits for any more keeps going, so a
    /// retry (after a timeout) picks it up where it was.
    let abandonGrace: Duration

    public init(directory: URL? = nil, byteLimit: Int = 1_500 * 1024 * 1024, abandonGrace: Duration = .seconds(8)) {
        let base = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocalArchives", isDirectory: true)
        self.directory = base
        self.byteLimit = byteLimit
        self.abandonGrace = abandonGrace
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
        if let running = inFlight[key] { return try await wait(for: running, key: key) }
        let progress = startProgress(key)
        let directory = directory
        let task = Task { () throws -> [URL] in
            let file = try await DownloadProgress.$current.withValue(progress) {
                try await Self.download(request, transport: transport, into: directory)
            }
            defer { try? FileManager.default.removeItem(at: file) }
            // Mapped, not read: the archive stays on disk while it's unpacked.
            return try Self.unpack(Data(contentsOf: file, options: .alwaysMapped), into: folder)
        }
        inFlight[key] = task
        track(task, key: key)
        let pages = try await wait(for: task, key: key)
        trim(keeping: folder)
        return pages
    }

    /// Downloads `request` to a new file in `directory` (streamed to disk,
    /// so a book of any size fits) and returns it, or throws for a status
    /// that isn't success. The caller moves or deletes the file. `refusal`,
    /// when given, is thrown for 400 and 403: a server saying this account
    /// may not download, rather than that the sign-in failed.
    static func download(_ request: URLRequest, transport: HTTPTransport, into directory: URL,
                         refusal: (any Error)? = nil) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(".download-\(UUID().uuidString)")
        let response: HTTPURLResponse
        do {
            response = try await transport.download(request, to: file)
        } catch {
            try? fm.removeItem(at: file)
            throw error
        }
        if let refusal, response.statusCode == 400 || response.statusCode == 403 {
            try? fm.removeItem(at: file)
            throw refusal
        }
        switch response.statusCode {
        case 200..<300: return file
        case 401, 403: try? fm.removeItem(at: file); throw MangaError.unauthorized
        case 404: try? fm.removeItem(at: file); throw MangaError.notFound
        default: try? fm.removeItem(at: file); throw MangaError.http(status: response.statusCode, body: "")
        }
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

    // MARK: Shared downloads

    /// The progress of a new download of `key`, which every task waiting
    /// for it hears about (its own `DownloadProgress.current`).
    func startProgress(_ key: String) -> DownloadProgress {
        let fan = DownloadProgress()
        progressFanOuts[key] = fan
        return fan
    }

    /// Keeps `task` as the running download of `key` until it ends.
    func track<T: Sendable>(_ task: Task<T, Error>, key: String) {
        cancellers[key] = { task.cancel() }
        Task {
            _ = try? await task.value
            await self.finish(key)
        }
    }

    private func finish(_ key: String) {
        inFlight[key] = nil
        inFlightFolders[key] = nil
        cancellers[key] = nil
        progressFanOuts[key] = nil
    }

    /// Waits for the running download of `key`, returning at once if this
    /// task is cancelled (the reader closed, or a retry's time ran out).
    /// When nobody has waited for the download for `abandonGrace`, it
    /// stops instead of going on unseen.
    func wait<T: Sendable>(for task: Task<T, Error>, key: String) async throws -> T {
        if let mine = DownloadProgress.current { progressFanOuts[key]?.add(mine) }
        waiters[key, default: 0] += 1
        defer { leave(key) }
        let result = ResumeOnce<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                result.set(continuation)
                Task {
                    do { result.resume(.success(try await task.value)) } catch { result.resume(.failure(error)) }
                }
            }
        } onCancel: {
            result.resume(.failure(CancellationError()))
        }
    }

    private func leave(_ key: String) {
        let left = waiters[key, default: 1] - 1
        waiters[key] = left > 0 ? left : nil
        guard left <= 0, cancellers[key] != nil else { return }
        let grace = abandonGrace
        Task {
            try? await Task.sleep(for: grace)
            await self.cancelIfAbandoned(key)
        }
    }

    private func cancelIfAbandoned(_ key: String) {
        guard waiters[key] == nil else { return }
        cancellers[key]?()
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
        // Downloads still running (".download-…") aren't books yet.
        var entries = books.filter { !$0.lastPathComponent.hasPrefix(".download-") }.map { book -> (URL, Date, Int) in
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

    /// Removes every book (a server was removed: the names here are hashes,
    /// so one server's can't be told from another's). A book still being
    /// fetched stays.
    public func removeAll() {
        let busy = Set(inFlight.keys).union(inFlightFolders.keys).union(openingStreams.keys).union(streamingPages.keys)
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        where !name.hasPrefix(".download-") && !busy.contains(where: { name.hasPrefix($0) }) {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
        packages = [:]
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

/// Resumes a continuation once, with whichever result comes first (the
/// download's, or cancellation), even if that comes before the
/// continuation is set.
private final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var pending: Result<T, Error>?
    private var done = false

    func set(_ continuation: CheckedContinuation<T, Error>) {
        lock.lock()
        if let pending, !done {
            done = true
            lock.unlock()
            continuation.resume(with: pending)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ result: Result<T, Error>) {
        lock.lock()
        guard !done else { lock.unlock(); return }
        guard let continuation else {
            pending = result
            lock.unlock()
            return
        }
        done = true
        self.continuation = nil
        lock.unlock()
        continuation.resume(with: result)
    }
}
