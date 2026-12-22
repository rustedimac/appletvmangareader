import Foundation

/// Home's rows as last loaded, and the `contentKey` they belong to.
///
/// It lives in the app model, not in the Home view: a Home that kept its
/// rows in view state came back empty whenever SwiftUI rebuilt it (first
/// seen when the since-removed themes rebuilt every screen), showing only
/// the fastest source (the built-in Free Library) until the servers
/// answered again. Kept here, a rebuilt Home shows its rows at once and
/// refreshes them in place.
///
/// Rows only show for the key they were loaded for, so Home never mixes in
/// a removed server, an unticked library or another profile's rows.
public struct HomeSnapshot: Sendable {
    public private(set) var sections: [HomeServerSection] = []
    /// The `contentKey` that `sections` belong to.
    public private(set) var key: String?
    /// The key of the last reload that finished.
    public private(set) var loadedKey: String?
    /// Only the newest reload may change the rows.
    public private(set) var generation = 0

    public init() {}

    /// The rows for `key`, or none when they were loaded for another one.
    public func sections(for key: String) -> [HomeServerSection] {
        self.key == key ? sections : []
    }

    public func isLoaded(_ key: String) -> Bool { loadedKey == key }

    /// Whether Home looks the same with either: everything but `generation`,
    /// which only counts reloads.
    public func looksSame(as other: HomeSnapshot) -> Bool {
        key == other.key && loadedKey == other.loadedKey && sections == other.sections
    }

    /// Shows rows saved at an earlier launch (`HomeRowsCache`) for `key`,
    /// as if loaded: no spinner, and the next reload replaces them in place
    /// server by server like any other rows for the key. Only when nothing
    /// is shown for `key` yet, so it never covers fresher rows. Returns
    /// whether they went in.
    @discardableResult
    public mutating func restore(_ sections: [HomeServerSection], key: String) -> Bool {
        guard !sections.isEmpty, self.key != key || self.sections.isEmpty else { return false }
        self.sections = sections
        self.key = key
        loadedKey = key
        return true
    }

    /// Starts a reload for `key` and the servers in `order`. Rows already
    /// loaded for the same key stay until their server answers again;
    /// rows for another key are dropped right away.
    public mutating func beginReload(key: String, order: [UUID]) -> HomeReload {
        generation += 1
        let previous = self.key == key
            ? Dictionary(sections.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            : [:]
        if previous.isEmpty {
            sections = []
            self.key = key
        }
        return HomeReload(generation: generation, key: key, order: order, previous: previous)
    }

    /// Whether `reload` is still the newest one.
    public func isCurrent(_ reload: HomeReload) -> Bool { reload.generation == generation }

    /// Puts one server's fresh section in, keeping server order. Ignored
    /// when a newer reload has started.
    public mutating func receive(_ section: HomeServerSection, in reload: inout HomeReload) {
        guard isCurrent(reload) else { return }
        reload.fresh[section.id] = section
        sections = reload.order.compactMap { reload.fresh[$0] ?? reload.previous[$0] }
        key = reload.key
    }

    /// Puts every server's fresh section in at once, in server order, and
    /// marks `reload` done: Home reveals a reload whole instead of server
    /// by server (John 2026-12-01). A server missing from `sections` keeps
    /// its rows from before (same key only). Ignored when a newer reload
    /// has started.
    public mutating func apply(_ sections: [HomeServerSection], for reload: HomeReload) {
        guard isCurrent(reload) else { return }
        let fresh = Dictionary(sections.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        self.sections = reload.order.compactMap { fresh[$0] ?? reload.previous[$0] }
        key = reload.key
        loadedKey = reload.key
    }

    /// Puts one server's section in outside a reload (a quiet recheck or
    /// Try Again), in place of the one there. Ignored unless the rows
    /// belong to `key` and the server is on Home. Returns whether it went in.
    @discardableResult
    public mutating func replace(_ section: HomeServerSection, key: String) -> Bool {
        guard self.key == key, let index = sections.firstIndex(where: { $0.id == section.id }) else { return false }
        sections[index] = section
        return true
    }

    /// Marks `reload` done. Ignored when a newer reload has started.
    public mutating func finish(_ reload: HomeReload) {
        guard isCurrent(reload) else { return }
        loadedKey = reload.key
    }

    /// Puts the series being read at the front of its server's Continue
    /// Reading row, dated `date`, without asking the server: Home is then
    /// already current when the reader closes. The next reload replaces it
    /// with what the server says. Nothing happens when that server has no
    /// rows on Home yet. Returns whether the rows changed.
    @discardableResult
    public mutating func noteReading(_ series: SeriesSummary, at date: Date, limit: Int = 20) -> Bool {
        guard let s = sections.firstIndex(where: { $0.id == series.ref.serverID }) else { return false }
        var entry = series
        entry.feedDate = date
        guard let r = sections[s].rows.firstIndex(where: { $0.feed == .continueReading }) else {
            sections[s].rows.insert(HomeRow(feed: .continueReading, series: [entry]), at: 0)
            return true
        }
        var list = sections[s].rows[r].series
        if let first = list.first, first.ref == series.ref {
            // Already in front: only the date may need to move, so rows
            // merged across servers put it first too. Page turns within a
            // minute change nothing.
            if let old = first.feedDate, date.timeIntervalSince(old) < 60 { return false }
            list[0].feedDate = date
        } else {
            list.removeAll { $0.ref == series.ref }
            list.insert(entry, at: 0)
            if list.count > limit {
                list.removeLast(list.count - limit)
                // The series pushed off the end is still on the server.
                sections[s].rows[r].hasMore = true
            }
        }
        sections[s].rows[r].series = list
        return true
    }
}

/// When Home reloads on its own, besides when it appears or a setting
/// changes: after reading, when the app comes back to the foreground, and
/// every so often while Home is on screen (reading on another device, or
/// on the server itself, shows up without leaving Home).
public enum HomeRefreshPolicy {
    /// Seconds between reloads while Home is on screen.
    public static let pollInterval: TimeInterval = 90
    /// The slowest it polls while a server keeps failing.
    public static let maxPollInterval: TimeInterval = 600
    /// Back in the foreground, rows younger than this aren't reloaded.
    public static let foregroundMinimumAge: TimeInterval = 30

    /// The wait before the next poll: twice as long after a reload in
    /// which a server couldn't be reached (up to `maxPollInterval`), back
    /// to `base` once every server answers.
    public static func nextPollInterval(after current: TimeInterval, failed: Bool,
                                        base: TimeInterval = pollInterval) -> TimeInterval {
        failed ? min(max(current, base) * 2, max(maxPollInterval, base)) : base
    }

    /// Whether rows whose last reload started at `lastStarted` are due for
    /// another one. Never before Home has loaded once.
    public static func isDue(lastStarted: Date?, now: Date, minimumAge: TimeInterval) -> Bool {
        guard let lastStarted else { return false }
        return now.timeIntervalSince(lastStarted) >= minimumAge
    }
}

/// One Home reload in progress (see `HomeSnapshot.beginReload`).
public struct HomeReload: Sendable {
    public let generation: Int
    public let key: String
    let order: [UUID]
    let previous: [UUID: HomeServerSection]
    var fresh: [UUID: HomeServerSection] = [:]
}
