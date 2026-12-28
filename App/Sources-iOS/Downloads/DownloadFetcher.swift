import Foundation
import MangaCore

/// How `DownloadManager` gets page and book bytes (docs/DOWNLOADS.md §4),
/// for a chapter, on cellular only when it's allowed.
protocol DownloadFetching: Sendable {
    /// The next pages a chapter will ask for, in order (a batch).
    func prefetch(_ urls: [URL], server: MangaServer, for chapter: DownloadKey, allowsCellular: Bool)
    /// One page's bytes (`ChapterDownloader` checks they decode).
    func page(_ url: URL, server: MangaServer, for chapter: DownloadKey, allowsCellular: Bool) async throws -> Data
    /// A whole book file.
    func file(_ request: URLRequest, for chapter: DownloadKey, allowsCellular: Bool) async throws -> Data
    /// Stops what is still being fetched for a chapter. Its run ends first.
    func cancel(_ chapter: DownloadKey)
}

/// In the app process: the shared pipeline's low-priority slots for pages
/// (a page a reader already cached isn't fetched again) and a plain
/// transport for book files. Used by UI tests (`-uiTesting`), whose demo
/// servers live in the app process, and by `BackgroundFetcher` for pages
/// that aren't on the web. All of it stops with the chapter's run.
struct ForegroundFetcher: DownloadFetching {
    let pipeline: ImagePipeline
    var transport: HTTPTransport = URLSessionTransport()

    func prefetch(_ urls: [URL], server: MangaServer, for chapter: DownloadKey, allowsCellular: Bool) {}
    func cancel(_ chapter: DownloadKey) {}

    func page(_ url: URL, server: MangaServer, for chapter: DownloadKey, allowsCellular: Bool) async throws -> Data {
        try await pipeline.downloadPage(url, server: server)
    }

    func file(_ request: URLRequest, for chapter: DownloadKey, allowsCellular: Bool) async throws -> Data {
        try await RetryPolicy.images.run { _ in
            let (data, response) = try await transport.send(request)
            try BackgroundFetcher.check(response.statusCode)
            return data
        }
    }
}

/// Page and book downloads in a background `URLSession` (docs/DOWNLOADS.md
/// §4), so a long queue keeps going while the app is suspended: iOS runs
/// the transfers and wakes the app (`handleEventsForBackgroundURLSession`)
/// when they're done. No entitlement needed (free Personal Team).
///
/// Server load: `DownloadManager` runs two chapters at a time and each
/// asks for at most `ChapterDownloader.batchSize` (100) pages ahead, at most two
/// connections per host. Requests carry the server's login
/// (`imageRequest` → `authorize`) and the chapter's cellular rule
/// (`forDownload`), so iOS keeps to it while the app is suspended.
///
/// A background session takes only http(s), so pages the app reads itself
/// (a CBZ or PDF from a Folder, OPDS or Calibre server, already on the
/// device, or a picture on a share) go through `local` instead.
///
/// Each finished file is moved out of the system's temporary folder at
/// once (it's deleted when the delegate call returns), read, and checked
/// with ImageIO before the page counts (`ChapterDownloader`). Results are
/// kept by URL, so files that finish while the app wasn't running are
/// picked up when the queue resumes.
final class BackgroundFetcher: NSObject, DownloadFetching, URLSessionDownloadDelegate, @unchecked Sendable {
    static let identifier = "com.rustedimac.MangaReader.downloads"
    static let shared = BackgroundFetcher()

    /// Set by the app delegate while iOS waits for this session's events.
    var systemCompletion: (() -> Void)? {
        get { lock.withLock { _systemCompletion } }
        set { lock.withLock { _systemCompletion = newValue } }
    }

    private enum Slot {
        case running(URLSessionTask, of: DownloadKey, [CheckedContinuation<URL, Error>])
        case done(URL)
        case failed(Error)
    }

    private let lock = NSLock()
    private var slots: [String: Slot] = [:]
    private var _systemCompletion: (() -> Void)?
    private let incoming: URL
    private let local = ForegroundFetcher(pipeline: .shared)
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.httpMaximumConnectionsPerHost = 2
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 60
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    override init() {
        incoming = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadsIncoming", isDirectory: true)
        // What a past launch fetched ahead and nobody took (a cancelled or
        // paused download) is never claimed: the slots naming it are gone.
        try? FileManager.default.removeItem(at: incoming)
        try? FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        super.init()
    }

    /// Reconnects to transfers from before a relaunch.
    /// shortcut: `cancel` can't stop those, and they keep the cellular rule
    /// they were asked under (at most two chapters); take them into `slots`
    /// from `getAllTasks` if that isn't enough.
    func activate() { _ = session }

    // MARK: DownloadFetching

    func prefetch(_ urls: [URL], server: MangaServer, for chapter: DownloadKey, allowsCellular: Bool) {
        for url in urls where Self.isWeb(url) {
            start(server.imageRequest(url).forDownload(allowsCellular: allowsCellular), key: url.absoluteString, for: chapter)
        }
    }

    func page(_ url: URL, server: MangaServer, for chapter: DownloadKey, allowsCellular: Bool) async throws -> Data {
        guard Self.isWeb(url) else {
            return try await local.page(url, server: server, for: chapter, allowsCellular: allowsCellular)
        }
        // `ChapterDownloader` checks the bytes with ImageIO before the page counts.
        // A login that ran out is renewed, and the next `prefetch` asks for the other refused pages with it.
        return try await server.withImageRequest(url) { request in
            try await result(request.forDownload(allowsCellular: allowsCellular), key: url.absoluteString, for: chapter)
        }
    }

    func file(_ request: URLRequest, for chapter: DownloadKey, allowsCellular: Bool) async throws -> Data {
        try await result(request.forDownload(allowsCellular: allowsCellular),
                         key: request.url?.absoluteString ?? UUID().uuidString, for: chapter)
    }

    /// Pages that are in stay for the chapter's next run.
    func cancel(_ chapter: DownloadKey) {
        var stopped: [(URLSessionTask, [CheckedContinuation<URL, Error>])] = []
        lock.withLock {
            for (key, slot) in slots {
                guard case .running(let task, chapter, let waiting) = slot else { continue }
                slots[key] = nil
                stopped.append((task, waiting))
            }
        }
        for (task, waiting) in stopped {
            task.cancel()
            for w in waiting { w.resume(throwing: CancellationError()) }
        }
    }

    private static func isWeb(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased()) }

    // MARK: Tasks

    private func start(_ request: URLRequest, key: String, for chapter: DownloadKey) {
        lock.withLock {
            // A stopped run asks for nothing more, or `cancel` would miss it.
            guard !Task.isCancelled else { return }
            switch slots[key] {
            case .running?, .done?: return
            case .failed?, nil: break
            }
            let task = session.downloadTask(with: request)
            task.taskDescription = key
            slots[key] = .running(task, of: chapter, [])
            task.resume()
        }
    }

    private func result(_ request: URLRequest, key: String, for chapter: DownloadKey) async throws -> Data {
        start(request, key: key, for: chapter)
        let file: URL = try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                switch slots[key] {
                case .done(let url)?:
                    slots[key] = nil
                    continuation.resume(returning: url)
                case .failed(let error)?:
                    slots[key] = nil
                    continuation.resume(throwing: error)
                case .running(let task, let owner, let waiting)?:
                    slots[key] = .running(task, of: owner, waiting + [continuation])
                case nil:
                    // Stopped meanwhile.
                    continuation.resume(throwing: CancellationError())
                }
            }
        }
        if Task.isCancelled {
            // The run was stopped but not the transfer (no network, or the
            // app left the screen): the next run takes the file.
            finish(key, .success(file))
            throw CancellationError()
        }
        defer { try? FileManager.default.removeItem(at: file) }
        return try Data(contentsOf: file)
    }

    private func finish(_ key: String, _ outcome: Result<URL, Error>, of task: URLSessionTask? = nil) {
        let waiting: [CheckedContinuation<URL, Error>] = lock.withLock {
            var current: URLSessionTask?, waiting: [CheckedContinuation<URL, Error>] = []
            if case .running(let running, _, let waiters)? = slots[key] { (current, waiting) = (running, waiters) }
            // An older task for the page (stopped, or from before a relaunch)
            // failed: that says nothing about the one running now. A page it
            // did fetch is as good as any.
            if case .failure = outcome, current?.taskIdentifier != task?.taskIdentifier { return [] }
            guard !waiting.isEmpty else {
                // Nobody waits yet (a batch page, or a relaunch): keep it.
                switch outcome {
                case .success(let url): slots[key] = .done(url)
                case .failure(let error): slots[key] = .failed(error)
                }
                return []
            }
            slots[key] = nil
            return waiting
        }
        guard !waiting.isEmpty else { return }
        switch outcome {
        case .success(let url):
            // The last to ask reads the file; those before it were stopped.
            for earlier in waiting.dropLast() { earlier.resume(throwing: CancellationError()) }
            waiting.last?.resume(returning: url)
        case .failure(let error):
            for w in waiting { w.resume(throwing: error) }
        }
    }

    static func check(_ status: Int) throws {
        switch status {
        case 200..<300: return
        case 401, 403: throw MangaError.unauthorized
        case 404: throw MangaError.notFound
        default: throw MangaError.http(status: status, body: "")
        }
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        do {
            try Self.check(status)
            // The system deletes `location` when this returns: move it now.
            let kept = incoming.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: location, to: kept)
            finish(key, .success(kept), of: downloadTask)
        } catch {
            finish(key, .failure(error), of: downloadTask)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let key = task.taskDescription else { return }
        finish(key, .failure(error), of: task)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let completion = lock.withLock { () -> (() -> Void)? in
            defer { _systemCompletion = nil }
            return _systemCompletion
        }
        DispatchQueue.main.async { completion?() }
    }
}
