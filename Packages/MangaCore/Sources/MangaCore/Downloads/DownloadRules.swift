import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the series page's Download menu means (docs/DOWNLOADS.md §1).
public enum DownloadChoice: Hashable, Sendable {
    /// Every chapter.
    case all
    /// Every chapter not read yet.
    case unread
    /// The next `n` unread chapters from where the person is reading.
    case nextUnread(Int)

    public static let menu: [DownloadChoice] = [.nextUnread(5), .nextUnread(10), .unread, .all]

    public var title: String {
        switch self {
        case .all: return "All Chapters"
        case .unread: return "Unread Chapters"
        case .nextUnread(let n): return "Next \(n) Unread"
        }
    }

    /// The chapters this choice picks, in reading order, books included.
    public func chapters(in detail: SeriesDetail) -> [Chapter] {
        let images = detail.chapters
        switch self {
        case .all:
            return images
        case .unread:
            return images.filter { !$0.isRead }
        case .nextUnread(let n):
            guard n > 0 else { return [] }
            // From the continue point (the chapter "Continue" opens), so a
            // half-read chapter comes first; then the unread ones after it.
            let start = detail.continueChapter.flatMap { c in images.firstIndex { $0.id == c.id } } ?? 0
            return Array(images[start...].filter { !$0.isRead }.prefix(n))
        }
    }
}

/// When a finished chapter's download is deleted by itself. A profile
/// setting with a per-series override (docs/DOWNLOADS.md §2).
public enum RemoveAfterReading: String, Codable, CaseIterable, Sendable, Identifiable {
    case off
    case afterFinishing
    case oneDay
    case oneWeek

    public static let `default`: RemoveAfterReading = .off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .afterFinishing: return "After Finishing"
        case .oneDay: return "1 Day After"
        case .oneWeek: return "1 Week After"
        }
    }

    /// How long after finishing the chapter is kept; nil when it never is
    /// removed by itself.
    public var delay: TimeInterval? {
        switch self {
        case .off: return nil
        case .afterFinishing: return 0
        case .oneDay: return 24 * 3600
        case .oneWeek: return 7 * 24 * 3600
        }
    }

    /// Whether a chapter finished at `finishedAt` should go now. Only
    /// complete downloads are removed; one still downloading is left to
    /// finish (the person may be rereading).
    public func shouldRemove(_ entry: DownloadEntry, finishedAt: Date?, now: Date = Date()) -> Bool {
        guard let delay, let finishedAt, entry.state == .complete else { return false }
        return now.timeIntervalSince(finishedAt) >= delay
    }
}

/// This device's download settings (Settings > Downloads). Not a
/// profile's and not synced: the storage is the device's.
public struct DownloadSettings: Codable, Equatable, Sendable {
    /// Download while on cellular. Off by default.
    public var allowsCellular: Bool = false
    /// Megabytes downloads may use; 0 means no limit.
    public var limitMB: Int = 2000
    /// Look-Ahead Cache: how many chapters ahead of the one being read to keep
    /// on the device (`LookAheadCache.choices`); 0 is Off.
    public var lookAheadCache: Int = LookAheadCache.off

    public static let limits: [Int] = [1000, 2000, 5000, 10000, 20000, 0]
    public static let storageKey = "downloadSettings"

    public init(allowsCellular: Bool = false, limitMB: Int = 2000, lookAheadCache: Int = LookAheadCache.off) {
        self.allowsCellular = allowsCellular
        self.limitMB = limitMB
        self.lookAheadCache = LookAheadCache.nearest(lookAheadCache)
    }

    /// Whether this entry's pages may use cellular: a chapter some
    /// Look-Ahead Cache holds may, whatever the setting says.
    public func allowsCellular(for entry: DownloadEntry) -> Bool { allowsCellular || !entry.cachedFor.isEmpty }

    /// Nil for No Limit.
    public var limitBytes: Int? { limitMB > 0 ? limitMB * 1_000_000 : nil }

    public static func label(forLimit mb: Int) -> String {
        guard mb > 0 else { return "No Limit" }
        return mb >= 1000 ? "\(mb / 1000) GB" : "\(mb) MB"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowsCellular = c.tolerant(.allowsCellular, default: false)
        let limit = c.tolerant(.limitMB, default: 2000)
        limitMB = limit >= 0 ? limit : 2000
        lookAheadCache = LookAheadCache.nearest(c.tolerant(.lookAheadCache, default: LookAheadCache.off))
    }

    public static func load(from defaults: UserDefaults = .standard) -> DownloadSettings {
        guard let data = defaults.data(forKey: storageKey),
              let value = try? JSONDecoder().decode(DownloadSettings.self, from: data) else { return .init() }
        return value
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }
}

/// Whether a download may start (docs/DOWNLOADS.md §2): it must fit under
/// the limit and leave `reserveBytes` free on the device. Downloads never
/// delete other downloads to make room.
public enum DownloadSpace {
    /// Room iOS needs to stay healthy; downloads stop short of it.
    public static let reserveBytes = 500_000_000
    /// Guess for a chapter whose size isn't known yet (no page of it on
    /// disk, no other chapter of the series to go by).
    public static let defaultPageBytes = 400_000

    /// The estimated size of a chapter of `pageCount` pages, from the
    /// average page of what is already downloaded.
    public static func estimate(pageCount: Int, averagePageBytes: Int?) -> Int {
        max(1, pageCount) * (averagePageBytes ?? defaultPageBytes)
    }

    public static func canStart(estimatedBytes: Int, usedBytes: Int, limitBytes: Int?, freeBytes: Int?) -> Bool {
        if let limitBytes, usedBytes + estimatedBytes > limitBytes { return false }
        if let freeBytes, freeBytes - estimatedBytes < reserveBytes { return false }
        return true
    }
}

/// What the network allows right now. Mirrors the reader's preload
/// conditions (`PreloadConditionsMonitor`).
public struct DownloadNetwork: Equatable, Sendable {
    public var isOnline: Bool
    public var isCellular: Bool
    /// Low Data Mode (`isConstrained`).
    public var isConstrained: Bool

    public init(isOnline: Bool, isCellular: Bool = false, isConstrained: Bool = false) {
        self.isOnline = isOnline
        self.isCellular = isCellular
        self.isConstrained = isConstrained
    }

    /// Downloads run only online, never in Low Data Mode, and on cellular
    /// only when the person allowed it.
    public func allowsDownloads(_ settings: DownloadSettings) -> Bool {
        isOnline && !isConstrained && (!isCellular || settings.allowsCellular)
    }

    /// What a waiting download waits for: "Waiting for Wi-Fi".
    public var awaited: String { !isOnline ? "network" : isConstrained ? "Low Data Mode to end" : "Wi-Fi" }

    /// The Look-Ahead Cache downloads on cellular too, whatever Download over
    /// Cellular says (the stops on a ride are often cellular only), but
    /// never in Low Data Mode.
    public var allowsLookAheadCache: Bool { isOnline && !isConstrained }

    /// Whether this entry may download now: a chapter some Look-Ahead Cache
    /// holds follows the cache's rule, a plain download the download rule.
    public func allows(_ entry: DownloadEntry, settings: DownloadSettings) -> Bool {
        entry.cachedFor.isEmpty ? allowsDownloads(settings) : allowsLookAheadCache
    }
}

public extension URLRequest {
    /// A page or book request that keeps the queue's network rule by
    /// itself, since iOS runs it while the app is suspended.
    func forDownload(allowsCellular: Bool) -> URLRequest {
        var request = self
        request.allowsCellularAccess = allowsCellular
        #if canImport(Darwin)
        request.allowsExpensiveNetworkAccess = allowsCellular // Personal Hotspot
        request.allowsConstrainedNetworkAccess = false // Low Data Mode
        #endif
        return request
    }
}
