import Foundation

/// Look-Ahead Cache (docs/DOWNLOADS.md §6f): for rides where the network comes
/// and goes (a subway with signal only at stations), the device keeps the
/// next few chapters of the series being read, any series, downloaded or
/// not. It isn't a download: it never shows on the Downloads screen,
/// Remove After Reading doesn't touch it, it doesn't count against the
/// storage limit, and it is emptied once the app has been away a while.
/// A device setting (`DownloadSettings.lookAheadCache`); each profile's
/// chapters are its own (`DownloadEntry.cachedFor`).
public enum LookAheadCache {
    public static let off = 0
    public static let choices = [0, 3, 5, 10]
    /// Series kept at once, newest first. Reading a fourth lets the
    /// oldest go, so the cache stays at most `maxSeries` windows.
    public static let maxSeries = 3
    /// The cache empties when the app comes back (or starts) after being
    /// out of the foreground this long. iOS doesn't tell an app it was
    /// quit, and ends apps in the background by itself, so "away for two
    /// hours" stands in for "the trip is over" without losing the cache to
    /// a relaunch mid-ride.
    public static let clearAfterAway: TimeInterval = 2 * 3600
    /// UserDefaults key: when the app last left the foreground.
    public static let awaySinceKey = "lookAheadCacheAwaySince"

    public static func title(_ count: Int) -> String { count <= 0 ? "Off" : "Next \(count)" }

    /// The offered count closest to `count`; ties go to the smaller.
    public static func nearest(_ count: Int) -> Int {
        choices.min { (abs($0 - count), $0) < (abs($1 - count), $1) } ?? off
    }

    /// The chapters to hold: from the continue point (the chapter Continue
    /// opens, so a half-read chapter counts), the next `count` in reading
    /// order, read or not (a reread still wants the next ones).
    public static func window(_ detail: SeriesDetail, count: Int) -> [Chapter] {
        guard count > 0 else { return [] }
        let chapters = detail.chapters
        let start = detail.continueChapter.flatMap { c in chapters.firstIndex { $0.id == c.id } } ?? 0
        guard start < chapters.count else { return [] }
        return Array(chapters[start...].prefix(count))
    }

    public struct Plan: Equatable, Sendable {
        /// Chapters to add to the cache (not held by this profile's cache yet).
        public var toCache: [Chapter]
        /// Cached chapters of this series outside the window (read past,
        /// or beyond a smaller count), and every chapter of series pushed
        /// out by `maxSeries`.
        public var toDrop: [DownloadKey]

        public init(toCache: [Chapter], toDrop: [DownloadKey]) {
            self.toCache = toCache
            self.toDrop = toDrop
        }
    }

    /// What `profile`'s cache should do for a series just loaded from its
    /// server: hold its window and nothing else of it, and keep at most
    /// `maxSeries` series, this one counted as the newest.
    public static func plan(_ detail: SeriesDetail, count: Int, index: DownloadIndex, profile: UUID) -> Plan {
        let ref = detail.summary.ref
        let window = window(detail, count: count)
        let inWindow = Set(window.map(DownloadKey.init))
        let held = index.lookAheadCache(for: profile)
        let heldKeys = Set(held.map(\.key))
        let toCache = window.filter { !heldKeys.contains(DownloadKey($0)) }
        var toDrop = held.filter { $0.key.seriesRef == ref && !inWindow.contains($0.key) }.map(\.key)
        if !window.isEmpty {
            // Other series, newest first; those past the limit go.
            let others = Dictionary(grouping: held.filter { $0.key.seriesRef != ref }, by: \.key.seriesRef)
                .map { (ref: $0.key, keys: $0.value.map(\.key), at: $0.value.compactMap(\.cachedAt).max() ?? .distantPast) }
                .sorted { ($0.at, $0.ref.storageKey) > ($1.at, $1.ref.storageKey) }
            toDrop += others.dropFirst(maxSeries - 1).flatMap { $0.keys }
        }
        return Plan(toCache: toCache, toDrop: toDrop.sorted())
    }

    /// The series a top-up looks at: the one in the reader first, then
    /// those with chapters in `profile`'s cache, newest first, at most
    /// `maxSeries`.
    public static func seriesToTopUp(reading: SeriesRef?, index: DownloadIndex, profile: UUID) -> [SeriesRef] {
        let held = Dictionary(grouping: index.lookAheadCache(for: profile), by: \.key.seriesRef)
            .map { (ref: $0.key, at: $0.value.compactMap(\.cachedAt).max() ?? .distantPast) }
            .sorted { ($0.at, $0.ref.storageKey) > ($1.at, $1.ref.storageKey) }
            .map { $0.ref }
        var refs: [SeriesRef] = reading.map { [$0] } ?? []
        for ref in held where !refs.contains(ref) { refs.append(ref) }
        return Array(refs.prefix(maxSeries))
    }

    /// Whether the cache should be emptied now: the app has been out of
    /// the foreground since `awaySince` for `clearAfterAway` or more. No
    /// record means the app was in the foreground when it last stopped
    /// (a crash mid-ride) or never left it: keep the cache.
    public static func shouldClear(awaySince: Date?, now: Date = Date()) -> Bool {
        guard let awaySince else { return false }
        return now.timeIntervalSince(awaySince) >= clearAfterAway
    }

    /// What happens to the cache when the app is back, or a reader closed.
    public enum AfterAway { case keep, clear, clearWhenTheReaderCloses }

    /// An open reader may be showing a cached chapter, so the cache waits
    /// for it. Only the time out of the foreground counts, not the reading.
    public static func afterAway(since: Date?, whileReading: Bool, now: Date = Date()) -> AfterAway {
        guard shouldClear(awaySince: since, now: now) else { return .keep }
        return whileReading ? .clearWhenTheReaderCloses : .clear
    }
}
