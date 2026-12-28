import Foundation

/// A profile's download settings (docs/DOWNLOADS.md §2): Remove After
/// Reading, Keep Next Chapters Downloaded and Auto-Download New Chapters, each a
/// default with per-series overrides, like reader settings'
/// `defaultReaderSettings` / `readerOverrides`. Saved in `ProfileData`.
public struct DownloadPreferences: Codable, Hashable, Sendable {
    /// Nil: `RemoveAfterReading.default` (Off).
    public var removeAfterReading: RemoveAfterReading?
    /// Per-series choices, keyed by `SeriesRef.storageKey`.
    public var removeAfterReadingOverrides: [String: RemoveAfterReading]
    /// Keep Next Chapters Downloaded: how many unread chapters to keep on
    /// the device. Nil: Off (`KeepNextUnread.off`).
    public var keepNextUnread: Int?
    /// Per-series counts, keyed by `SeriesRef.storageKey`; 0 is the
    /// series' own Off.
    public var keepNextUnreadOverrides: [String: Int]
    /// Auto-Download New Chapters for favorites (`AutoDownloadNew`). Nil:
    /// Off.
    public var autoDownloadNew: Bool?
    /// Per-series On/Off, keyed by `SeriesRef.storageKey`.
    public var autoDownloadNewOverrides: [String: Bool]
    /// The "Download new chapters of your favorites automatically?" sheet
    /// was shown (first favorite while Auto-Download was off). Nil: not yet.
    public var autoDownloadOffered: Bool?

    public init(removeAfterReading: RemoveAfterReading? = nil,
                removeAfterReadingOverrides: [String: RemoveAfterReading] = [:],
                keepNextUnread: Int? = nil, keepNextUnreadOverrides: [String: Int] = [:],
                autoDownloadNew: Bool? = nil, autoDownloadNewOverrides: [String: Bool] = [:],
                autoDownloadOffered: Bool? = nil) {
        self.removeAfterReading = removeAfterReading
        self.removeAfterReadingOverrides = removeAfterReadingOverrides
        self.keepNextUnread = keepNextUnread
        self.keepNextUnreadOverrides = keepNextUnreadOverrides
        self.autoDownloadNew = autoDownloadNew
        self.autoDownloadNewOverrides = autoDownloadNewOverrides
        self.autoDownloadOffered = autoDownloadOffered
    }

    enum CodingKeys: String, CodingKey {
        case removeAfterReading, removeAfterReadingOverrides, keepNextUnread, keepNextUnreadOverrides
        case autoDownloadNew, autoDownloadNewOverrides, autoDownloadOffered
    }

    /// Tolerant (docs/UPGRADE_SAFETY.md): a value from a newer build reads
    /// as the default; an override this build doesn't know is dropped, so
    /// that series follows the profile default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        removeAfterReading = c.tolerant(.removeAfterReading)
        removeAfterReadingOverrides = c.tolerantDictionary(.removeAfterReadingOverrides)
        // A count this build doesn't offer snaps to the nearest it does.
        keepNextUnread = (c.tolerant(.keepNextUnread) as Int?).map(KeepNextUnread.nearest)
        keepNextUnreadOverrides = (c.tolerantDictionary(.keepNextUnreadOverrides) as [String: Int])
            .mapValues(KeepNextUnread.nearest)
        autoDownloadNew = c.tolerant(.autoDownloadNew)
        autoDownloadNewOverrides = c.tolerantDictionary(.autoDownloadNewOverrides)
        autoDownloadOffered = c.tolerant(.autoDownloadOffered)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(removeAfterReading, forKey: .removeAfterReading)
        if !removeAfterReadingOverrides.isEmpty {
            try c.encode(removeAfterReadingOverrides, forKey: .removeAfterReadingOverrides)
        }
        try c.encodeIfPresent(keepNextUnread, forKey: .keepNextUnread)
        if !keepNextUnreadOverrides.isEmpty { try c.encode(keepNextUnreadOverrides, forKey: .keepNextUnreadOverrides) }
        try c.encodeIfPresent(autoDownloadNew, forKey: .autoDownloadNew)
        if !autoDownloadNewOverrides.isEmpty {
            try c.encode(autoDownloadNewOverrides, forKey: .autoDownloadNewOverrides)
        }
        try c.encodeIfPresent(autoDownloadOffered, forKey: .autoDownloadOffered)
    }

    public var isEmpty: Bool {
        removeAfterReading == nil && removeAfterReadingOverrides.isEmpty && keepNextUnread == nil
            && keepNextUnreadOverrides.isEmpty && autoDownloadNew == nil && autoDownloadNewOverrides.isEmpty
            && autoDownloadOffered == nil
    }
}

/// Remove After Reading for one series: its own choice or the profile's
/// default, and which it is (for "Default (Off)" on the series page).
public struct RemoveAfterReadingChoice: Equatable, Sendable {
    public var value: RemoveAfterReading
    public var isOverride: Bool
    public var profileDefault: RemoveAfterReading

    /// "Remove After Reading: Default (Off)" or "…: 1 Day After".
    public var menuTitle: String {
        "Remove After Reading: " + (isOverride ? value.title : "Default (\(profileDefault.title))")
    }
}

public extension AppState {
    func removeAfterReadingDefault(profile: UUID) -> RemoveAfterReading {
        profileData[profile.uuidString]?.downloads?.removeAfterReading ?? .default
    }

    func removeAfterReading(for ref: SeriesRef, profile: UUID) -> RemoveAfterReadingChoice {
        let prefs = profileData[profile.uuidString]?.downloads
        let fallback = prefs?.removeAfterReading ?? .default
        if let own = prefs?.removeAfterReadingOverrides[ref.storageKey] {
            return RemoveAfterReadingChoice(value: own, isOverride: true, profileDefault: fallback)
        }
        return RemoveAfterReadingChoice(value: fallback, isOverride: false, profileDefault: fallback)
    }

    mutating func setRemoveAfterReadingDefault(_ value: RemoveAfterReading, profile: UUID) {
        mutateDownloads(profile) { $0.removeAfterReading = value == .default ? nil : value }
    }

    /// Nil resets the series to the profile default.
    mutating func setRemoveAfterReading(_ value: RemoveAfterReading?, for ref: SeriesRef, profile: UUID) {
        mutateDownloads(profile) { $0.removeAfterReadingOverrides[ref.storageKey] = value }
    }

    func keepNextUnreadDefault(profile: UUID) -> Int {
        profileData[profile.uuidString]?.downloads?.keepNextUnread ?? KeepNextUnread.off
    }

    func keepNextUnread(for ref: SeriesRef, profile: UUID) -> KeepNextUnreadChoice {
        let prefs = profileData[profile.uuidString]?.downloads
        let fallback = prefs?.keepNextUnread ?? KeepNextUnread.off
        if let own = prefs?.keepNextUnreadOverrides[ref.storageKey] {
            return KeepNextUnreadChoice(value: own, isOverride: true, profileDefault: fallback)
        }
        return KeepNextUnreadChoice(value: fallback, isOverride: false, profileDefault: fallback)
    }

    mutating func setKeepNextUnreadDefault(_ count: Int, profile: UUID) {
        let value = KeepNextUnread.nearest(count)
        mutateDownloads(profile) { $0.keepNextUnread = value == KeepNextUnread.off ? nil : value }
    }

    /// Nil resets the series to the profile default.
    mutating func setKeepNextUnread(_ count: Int?, for ref: SeriesRef, profile: UUID) {
        mutateDownloads(profile) { $0.keepNextUnreadOverrides[ref.storageKey] = count.map(KeepNextUnread.nearest) }
    }

    /// Series this profile gave their own Keep Next Chapters Downloaded count (not Off).
    func keepNextUnreadSeries(profile: UUID) -> [SeriesRef] {
        (profileData[profile.uuidString]?.downloads?.keepNextUnreadOverrides ?? [:])
            .filter { $0.value > 0 }.keys.compactMap(SeriesRef.init(storageKey:)).sorted { $0.storageKey < $1.storageKey }
    }

    internal mutating func mutateDownloads(_ profile: UUID, _ change: (inout DownloadPreferences) -> Void) {
        var data = profileData[profile.uuidString] ?? ProfileData()
        var prefs = data.downloads ?? DownloadPreferences()
        change(&prefs)
        data.downloads = prefs.isEmpty ? nil : prefs
        profileData[profile.uuidString] = data
    }
}

/// Which downloads Remove After Reading deletes now (docs/DOWNLOADS.md §2).
/// Each profile's rule only removes that profile as an owner; the files go
/// when no owner is left (`DownloadIndex.remove`).
public enum DownloadRemoval {
    /// `profile`'s complete downloads that it finished reading long enough
    /// ago for its rule (`rule` gives the series' Remove After Reading).
    /// None while a reader is open: it may be showing one of them.
    public static func due(in index: DownloadIndex, profile: UUID, whileReading: Bool = false,
                           rule: (SeriesRef) -> RemoveAfterReading, now: Date = Date()) -> [DownloadKey] {
        guard !whileReading else { return [] }
        return index.entries(for: profile).filter { entry in
            rule(entry.key.seriesRef).shouldRemove(entry, finishedAt: entry.finishedAt(profile), now: now)
        }
        .map(\.key).sorted()
    }
}

/// Keep Next Chapters Downloaded (docs/DOWNLOADS.md §2): Off, 1, 3, 5 or 10
/// unread chapters kept on the device, from where the person is reading.
public enum KeepNextUnread {
    public static let off = 0
    public static let choices = [0, 1, 3, 5, 10]

    public static func title(_ count: Int) -> String { count <= 0 ? "Off" : "\(count)" }

    /// The offered count closest to `count` (a newer build's value, or a
    /// garbled one); ties go to the smaller.
    public static func nearest(_ count: Int) -> Int {
        choices.min { (abs($0 - count), $0) < (abs($1 - count), $1) } ?? off
    }

    /// Whether a series takes part: a count above Off, and either a download
    /// of it already or the series' own setting (the profile default never
    /// starts downloading a series nobody downloaded).
    public static func applies(_ choice: KeepNextUnreadChoice, hasDownloads: Bool) -> Bool {
        choice.value > 0 && (hasDownloads || choice.isOverride)
    }

    /// The chapters to queue for `profile`: the next `count` unread from the
    /// continue point (`DownloadChoice.nextUnread`), minus what the profile
    /// already has in the index in any state (a paused or failed one is
    /// left as the person left it).
    public static func chaptersToQueue(_ detail: SeriesDetail, count: Int, index: DownloadIndex,
                                       profile: UUID) -> [Chapter] {
        guard count > 0 else { return [] }
        return DownloadChoice.nextUnread(count).chapters(in: detail).filter { chapter in
            !(index[DownloadKey(chapter)]?.owners.contains(profile) ?? false)
        }
    }
}

public struct KeepNextUnreadChoice: Equatable, Sendable {
    public var value: Int
    public var isOverride: Bool
    public var profileDefault: Int

    /// "Default (Off)", "Default (3)" or "5".
    public var subtitle: String {
        isOverride ? KeepNextUnread.title(value) : "Default (\(KeepNextUnread.title(profileDefault)))"
    }
}

/// When to push queued progress and bookmarks and wake waiting downloads
/// (docs/DOWNLOADS.md §5): once when the network comes back or the app
/// comes to the foreground, at most every `minimumGap` seconds, never for
/// a guest.
public struct SyncTrigger: Sendable {
    public enum Event: Sendable { case networkUp, networkDown, foreground }

    public var minimumGap: TimeInterval
    private var online: Bool?
    private var lastRun: Date?

    public init(minimumGap: TimeInterval = 15) {
        self.minimumGap = minimumGap
    }

    /// Whether to sync now. A network that was already up doesn't count
    /// again; going down only records it.
    public mutating func shouldSync(_ event: Event, isGuest: Bool, now: Date = Date()) -> Bool {
        switch event {
        case .networkDown:
            online = false
            return false
        case .networkUp:
            let wasOnline = online
            online = true
            if wasOnline == true { return false }
        case .foreground:
            if online == false { return false }
        }
        guard !isGuest else { return false }
        if let lastRun, now.timeIntervalSince(lastRun) < minimumGap { return false }
        lastRun = now
        return true
    }
}
