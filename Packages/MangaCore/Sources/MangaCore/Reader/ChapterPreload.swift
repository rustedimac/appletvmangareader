import Foundation

// The rules behind chapter preloading (docs/PRELOADING.md). Kept free of
// CoreGraphics and ImageIO so they test on Linux too; the disk and memory
// side is `ChapterPageCache` (Images/).

/// One chapter on one server: the unit the chapter cache keeps and evicts.
public struct ChapterCacheKey: Hashable, Codable, Sendable, CustomStringConvertible {
    public var serverID: String
    public var chapterID: String

    public init(serverID: String, chapterID: String) {
        self.serverID = serverID
        self.chapterID = chapterID
    }

    public var description: String { "\(serverID)/\(chapterID)" }
}

/// Which chapters keep their preloaded pages and thumbnails.
///
/// A chapter stays until `othersBeforeEviction` (3) *different* chapters
/// have been opened after it: open A, then B and C, and A is still kept;
/// open D and A goes. Opening a kept chapter again makes it the newest.
/// That is a least-recently-opened list holding three chapters.
///
/// The next chapter, preloaded once the open one is mostly read, is held
/// apart as `upcoming`: it doesn't count as opened (so it never pushes a
/// chapter out) until the reader actually moves into it. Opening some
/// other chapter instead drops it.
public struct ChapterRetention: Equatable, Codable, Sendable {
    public static let defaultOthersBeforeEviction = 3

    /// Chapters kept, including the open one.
    public let capacity: Int
    /// Opened chapters, most recent first. The first is the open one.
    public private(set) var opened: [ChapterCacheKey] = []
    /// The next chapter, preloaded but not opened yet.
    public private(set) var upcoming: ChapterCacheKey?

    public init(othersBeforeEviction: Int = ChapterRetention.defaultOthersBeforeEviction) {
        capacity = max(1, othersBeforeEviction)
    }

    /// The chapter being read.
    public var current: ChapterCacheKey? { opened.first }

    /// Every chapter whose pages are kept.
    public var kept: [ChapterCacheKey] {
        guard let upcoming, !opened.contains(upcoming) else { return opened }
        return opened + [upcoming]
    }

    public func contains(_ key: ChapterCacheKey) -> Bool {
        opened.contains(key) || upcoming == key
    }

    /// The reader opened `key`. Returns the chapters to throw away.
    @discardableResult
    public mutating func open(_ key: ChapterCacheKey) -> [ChapterCacheKey] {
        var evicted: [ChapterCacheKey] = []
        if let upcoming {
            if upcoming == key {
                self.upcoming = nil
            } else if key != current {
                // Went somewhere else: the preloaded next chapter is unused.
                // Opening the open chapter again (Retry, reopening the
                // reader) keeps it.
                self.upcoming = nil
                if !opened.contains(upcoming) { evicted.append(upcoming) }
            }
        }
        opened.removeAll { $0 == key }
        opened.insert(key, at: 0)
        while opened.count > capacity {
            evicted.append(opened.removeLast())
        }
        return evicted
    }

    /// Starts keeping the next chapter's preload. Returns chapters to throw
    /// away: a different upcoming chapter set earlier.
    @discardableResult
    public mutating func setUpcoming(_ key: ChapterCacheKey) -> [ChapterCacheKey] {
        if opened.contains(key) || upcoming == key { return [] }
        let previous = upcoming
        upcoming = key
        if let previous, !opened.contains(previous) { return [previous] }
        return []
    }

    /// Forgets a chapter (its pages were removed to make room).
    public mutating func remove(_ key: ChapterCacheKey) {
        opened.removeAll { $0 == key }
        if upcoming == key { upcoming = nil }
    }

    /// Which chapter to drop when `key` needs room under the size limit.
    /// The open chapter may push out older chapters, oldest first, then
    /// the upcoming one. Anything else (the upcoming chapter, an older one)
    /// never pushes out a chapter: it just stops caching.
    public func evictionCandidate(toMakeRoomFor key: ChapterCacheKey) -> ChapterCacheKey? {
        guard key == current else { return nil }
        if let oldest = opened.dropFirst().last { return oldest }
        if let upcoming, upcoming != key { return upcoming }
        return nil
    }
}

/// The order a chapter's pages preload in: the page on screen first, then
/// outward in reading order, mostly ahead (where the reader is going) with
/// one page behind for every `aheadPerBehind` ahead.
public enum PreloadOrder {
    public static func pages(from current: Int, count: Int, aheadPerBehind: Int = 3) -> [Int] {
        guard count > 0 else { return [] }
        let start = min(max(0, current), count - 1)
        var result = [start]
        var ahead = start + 1, behind = start - 1
        var sinceBehind = 0
        let step = max(1, aheadPerBehind)
        while ahead < count || behind >= 0 {
            if ahead < count && (sinceBehind < step || behind < 0) {
                result.append(ahead)
                ahead += 1
                sinceBehind += 1
            } else if behind >= 0 {
                result.append(behind)
                behind -= 1
                sinceBehind = 0
            }
        }
        return result
    }
}

/// What the device and network allow right now (the app fills it in from
/// NWPathMonitor, ProcessInfo and memory warnings).
public struct PreloadConditions: Equatable, Sendable {
    /// Low Data Mode: preload nothing beyond the pages next to the one on screen.
    public var isConstrained = false
    /// Cellular or a personal hotspot.
    public var isExpensive = false
    public var isLowPowerMode = false
    /// Thermal state serious or critical.
    public var isHot = false
    /// A memory warning arrived in the last few minutes.
    public var hadRecentMemoryWarning = false

    public init(isConstrained: Bool = false, isExpensive: Bool = false, isLowPowerMode: Bool = false,
                isHot: Bool = false, hadRecentMemoryWarning: Bool = false) {
        self.isConstrained = isConstrained
        self.isExpensive = isExpensive
        self.isLowPowerMode = isLowPowerMode
        self.isHot = isHot
        self.hadRecentMemoryWarning = hadRecentMemoryWarning
    }

    /// Something says "go easy": load the next chapter's opening pages only.
    public var isLimited: Bool { isExpensive || isLowPowerMode || isHot || hadRecentMemoryWarning }
}

/// How much to preload.
public enum PreloadPlan {
    /// How far into the chapter the reader is before the next chapter
    /// starts preloading (John: "when the current chapter is 70% finished").
    public static let nextChapterThreshold = 0.7
    /// Pages of the next chapter loaded when resources are tight.
    public static let nextChapterMinimumPages = 4
    /// Downloads the preloader runs at once. Pages on screen go ahead of
    /// these in the shared download queue, so the server sees at most this
    /// many extra requests.
    public static let concurrentDownloads = 2

    /// Whether the whole open chapter preloads.
    public static func preloadsOpenChapter(_ conditions: PreloadConditions) -> Bool {
        !conditions.isConstrained
    }

    /// True once `page` (0-based) of `count` is far enough in.
    public static func shouldPreloadNext(page: Int, count: Int) -> Bool {
        guard count > 0 else { return false }
        return Double(min(page, count - 1) + 1) / Double(count) >= nextChapterThreshold
    }

    /// How many opening pages of the next chapter to load: all of them when
    /// nothing is limited and they fit in the cache, else as many as fit,
    /// down to `nextChapterMinimumPages` (fewer if the chapter is shorter).
    ///
    /// - Parameters:
    ///   - averagePageBytes: size of the open chapter's pages so far (nil
    ///     if none have loaded yet; then the whole chapter is assumed to fit).
    ///   - freeBytes: cache room not used by the chapters being kept.
    public static func nextChapterPages(count: Int, conditions: PreloadConditions,
                                        averagePageBytes: Int?, freeBytes: Int) -> Int {
        guard count > 0, !conditions.isConstrained else { return 0 }
        let minimum = min(count, nextChapterMinimumPages)
        if conditions.isLimited { return minimum }
        guard let average = averagePageBytes, average > 0 else { return count }
        let fitting = max(0, freeBytes) / average
        return min(count, max(minimum, fitting))
    }
}

/// The preload settings (Settings > Default Reader Settings > All Readers > Preloading).
/// They belong to this device, not a profile: the cache is the device's.
public struct ChapterPreloadSettings: Codable, Equatable, Sendable {
    /// Load every page and thumbnail of a chapter as it opens, and the next
    /// chapter near the end. On by default.
    public var enabled: Bool = true
    /// Megabytes the chapter cache may use on disk.
    public var cacheLimitMB: Int = 500

    public static let cacheLimits: [Int] = [250, 500, 1000, 2000]
    public static let storageKey = "chapterPreload"

    public init(enabled: Bool = true, cacheLimitMB: Int = 500) {
        self.enabled = enabled
        self.cacheLimitMB = cacheLimitMB
    }

    public var cacheLimitBytes: Int { cacheLimitMB * 1024 * 1024 }

    public static func label(forLimit mb: Int) -> String {
        mb >= 1000 ? "\(mb / 1000) GB" : "\(mb) MB"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        let limit = (try? c.decodeIfPresent(Int.self, forKey: .cacheLimitMB)) ?? 500
        cacheLimitMB = limit > 0 ? limit : 500
    }

    public static func load(from defaults: UserDefaults = .standard) -> ChapterPreloadSettings {
        guard let data = defaults.data(forKey: storageKey),
              let value = try? JSONDecoder().decode(ChapterPreloadSettings.self, from: data) else { return .init() }
        return value
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }
}
