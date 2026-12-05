import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Bytes received so far while a whole book file downloads (a Kavita PDF,
/// an OPDS archive or EPUB), so the reader can show a progress bar instead
/// of a spinner that looks stuck.
///
/// The reader sets one as a task local around `pages(for:)`
/// (`DownloadProgress.$current.withValue`); `URLSessionTransport` reports
/// to it for every request it sends in that task. `LocalArchiveCache`
/// passes it on to its download task, and a second reader of the same
/// file (the preloader, say) joins the same download and its progress.
public final class DownloadProgress: @unchecked Sendable {
    public typealias Handler = @Sendable (_ received: Int64, _ expected: Int64?) -> Void

    @TaskLocal public static var current: DownloadProgress?

    private let lock = NSLock()
    private var handlers: [Handler]
    private var last: (Int64, Int64?)?

    public init(_ handler: @escaping Handler) {
        handlers = [handler]
    }

    /// A fan-out with no handlers yet (`add(_:)`).
    init() {
        handlers = []
    }

    /// Also reports to `other` from now on, starting with the latest value.
    func add(_ other: DownloadProgress) {
        guard other !== self else { return }
        lock.lock()
        handlers.append { other.report(received: $0, expected: $1) }
        let last = self.last
        lock.unlock()
        if let last { other.report(received: last.0, expected: last.1) }
    }

    /// `expected` is nil while the size isn't known (no Content-Length).
    public func report(received: Int64, expected: Int64?) {
        lock.lock()
        last = (received, expected)
        let handlers = self.handlers
        lock.unlock()
        for handler in handlers { handler(received, expected) }
    }
}

#if !canImport(FoundationNetworking)
/// Reads a request's byte counts from its `URLSessionTask` a few times a
/// second while `URLSession.data(for:delegate:)` runs.
final class TaskProgressWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let progress: DownloadProgress
    private let lock = NSLock()
    private var poller: Task<Void, Never>?
    private var stopped = false

    init(_ progress: DownloadProgress) {
        self.progress = progress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let progress = self.progress
        let poller = Task.detached(priority: .utility) {
            while !Task.isCancelled {
                Self.report(task, to: progress)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        lock.lock()
        if stopped { poller.cancel() } else { self.poller = poller }
        lock.unlock()
    }

    /// Ends the polling; the caller reports the final count itself.
    func stop() {
        lock.lock()
        stopped = true
        poller?.cancel()
        poller = nil
        lock.unlock()
    }

    static func report(_ task: URLSessionTask, to progress: DownloadProgress) {
        let expected = task.countOfBytesExpectedToReceive
        progress.report(received: task.countOfBytesReceived, expected: expected > 0 ? expected : nil)
    }
}
#endif

/// What the reader shows while a book file downloads: a bar and
/// "34 of 120 MB".
public struct DownloadStatus: Equatable, Sendable {
    public var received: Int64
    public var expected: Int64?

    public init(received: Int64, expected: Int64?) {
        self.received = received
        self.expected = expected
    }

    /// Big enough to be worth a bar (a book file, not a page list).
    public var isWorthShowing: Bool { max(received, expected ?? 0) >= 1_000_000 }

    /// 0...1, or nil while the size isn't known.
    public var fraction: Double? {
        guard let expected, expected > 0 else { return nil }
        return min(1, max(0, Double(received) / Double(expected)))
    }

    /// "34 of 120 MB", or "34 MB" while the size isn't known.
    public var label: String {
        guard let expected, expected > 0 else { return "\(Self.megabytes(received)) MB" }
        return "\(Self.megabytes(min(received, expected))) of \(Self.megabytes(expected)) MB"
    }

    /// Whole megabytes from 10 MB, one decimal below that.
    static func megabytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_000_000
        if mb >= 10 { return String(Int(mb.rounded(.down))) }
        return String(format: "%.1f", (mb * 10).rounded(.down) / 10)
    }
}
