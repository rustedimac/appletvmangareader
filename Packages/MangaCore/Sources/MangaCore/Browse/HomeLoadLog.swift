import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One timed step of getting Home's rows: the launch connect, the
/// preparation before the feeds, one server's whole load, or one feed of
/// one server. Settings > Diagnostics > Home Loading lists them, so a slow
/// or half-empty Home after a launch shows which step took the time and
/// what each server answered (John 2026-12-09: Apple TV showed only
/// Continue Reading and Favorites after a relaunch, for minutes).
public struct HomeLoadEvent: Sendable, Identifiable, Equatable {
    public enum Step: Sendable, Hashable {
        /// Reaching a server during the launch splash, before "Who's reading?".
        case launchConnect
        /// Sending queued progress and fetching hidden series before the feeds.
        case preparation
        /// One server's whole Home load (all its feeds), or its timeout.
        case server
        /// One feed of one server.
        case feed(HomeFeed)
        /// A quiet recheck or Try Again of one server.
        case recheck

        public var title: String {
            switch self {
            case .launchConnect: return "Launch connect"
            case .preparation: return "Preparation"
            case .server: return "Server load"
            case .feed(let feed): return feed.title
            case .recheck: return "Recheck"
            }
        }
    }

    public let id: Int
    /// Seconds from the start of the log (the app's launch) to the end of the step.
    public let at: TimeInterval
    /// The server's name, nil for a step that covers every server.
    public let server: String?
    public let step: Step
    /// How long the step took.
    public let seconds: TimeInterval
    /// What came of it: the address used, how many series came back, or the error.
    public let outcome: String
    public let failed: Bool
}

/// The record behind Settings > Diagnostics > Home Loading. Kept in memory
/// only, for this run of the app; the oldest steps drop off past `capacity`.
public final class HomeLoadLog: @unchecked Sendable {
    public static let shared = HomeLoadLog()

    /// Steps kept, newest last.
    public let capacity: Int
    private let lock = NSLock()
    private let now: @Sendable () -> Date
    private var started: Date
    private var nextID = 0
    private var stored: [HomeLoadEvent] = []
    private var observer: (@Sendable (HomeLoadEvent) -> Void)?

    /// Called with each step as it's added (the app also writes it to the
    /// system log), outside the log's lock.
    public var onRecord: (@Sendable (HomeLoadEvent) -> Void)? {
        get { lock.withLock { observer } }
        set { lock.withLock { observer = newValue } }
    }

    public init(capacity: Int = 300, now: @escaping @Sendable () -> Date = { Date() }) {
        self.capacity = capacity
        self.now = now
        self.started = now()
    }

    /// The steps so far, oldest first.
    public var events: [HomeLoadEvent] {
        lock.withLock { stored }
    }

    /// The current time, for timing a step: pass it back as `since`.
    public func mark() -> Date { now() }

    /// Adds a step that began at `since` and ends now.
    public func record(_ step: HomeLoadEvent.Step, server: String? = nil, since: Date,
                       outcome: String, failed: Bool = false) {
        let end = now()
        let (event, observer) = lock.withLock { () -> (HomeLoadEvent, (@Sendable (HomeLoadEvent) -> Void)?) in
            let event = HomeLoadEvent(id: nextID, at: end.timeIntervalSince(started), server: server, step: step,
                                      seconds: max(0, end.timeIntervalSince(since)),
                                      outcome: outcome, failed: failed)
            stored.append(event)
            nextID += 1
            if stored.count > capacity { stored.removeFirst(stored.count - capacity) }
            return (event, self.observer)
        }
        observer?(event)
    }

    /// Empties the log and counts time from now.
    public func clear() {
        lock.withLock {
            stored = []
            started = now()
        }
    }

    /// An error as the log shows it: the error's own words, so a timeout,
    /// a refused connection and a parse failure read differently. At most
    /// 300 characters.
    public static func describe(_ error: Error) -> String {
        if error is CancellationError { return "Cancelled (the load stopped waiting)" }
        if let url = error as? URLError {
            return String("URLError \(url.code.rawValue): \(url.localizedDescription)".prefix(300))
        }
        // Described whole, a system error lists the address it asked for.
        if type(of: error) is NSError.Type {
            let system = error as NSError
            return String("\(system.domain) \(system.code): \(system.localizedDescription)".prefix(300))
        }
        return String(String(describing: error).prefix(300))
    }

    /// The server address a step used, as "host:port" (or "host").
    public static func address(_ url: URL) -> String {
        guard let host = url.host else { return url.absoluteString }
        return url.port.map { "\(host):\($0)" } ?? host
    }

    /// Seconds as the log shows them, "0.42 s".
    public static func format(_ seconds: TimeInterval) -> String {
        String(format: "%.2f s", seconds)
    }
}
