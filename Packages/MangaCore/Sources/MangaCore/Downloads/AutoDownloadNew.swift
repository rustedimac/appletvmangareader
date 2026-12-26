import Foundation

/// Auto-Download New Chapters (docs/DOWNLOADS.md §6e): a favorited series
/// downloads chapters that appear on its server after the setting is on.
/// A profile default (Settings > Downloads) with a per-series override
/// (the series' Download menu), like Keep Next Chapters Downloaded.
///
/// "New" is measured against what this device last saw of the series (the
/// `AutoDownloadLedger`), not against read state, so turning it on never
/// downloads the back catalogue: the first check only records the chapters
/// there are.
public enum AutoDownloadNew {
    /// At most this many chapters are queued per series per check; the rest
    /// stay "new" and go on the next check.
    public static let maxPerCheck = 10
    /// How often the foreground and background checks load a favorite from
    /// its server (opening the series page always checks).
    public static let checkInterval: TimeInterval = 30 * 60
    /// At most this many favorites are loaded per check, one after another.
    public static let maxSeriesPerCheck = 30

    public static func title(_ on: Bool) -> String { on ? "On" : "Off" }

    /// Only favorites take part, and only with the setting on.
    public static func applies(_ choice: AutoDownloadChoice, isFavorite: Bool) -> Bool {
        isFavorite && choice.value
    }

    public struct Plan: Equatable, Sendable {
        /// Chapters to queue now, in reading order.
        public var chapters: [Chapter]
        /// Chapter IDs to remember as seen.
        public var known: Set<String>
    }

    /// What to queue for `profile` from a series just loaded from its
    /// server, given the chapter IDs seen last time (`known`, nil on the
    /// first check).
    ///
    /// - First check: nothing is queued; every chapter is recorded.
    /// - A series whose chapter IDs all changed (the server re-identified
    ///   them, e.g. after a library rebuild) is recorded afresh, not
    ///   downloaded whole.
    /// - New chapters already read, or that the profile already has in the
    ///   index in any state, are recorded and skipped.
    /// - Past `maxPerCheck`, the rest stay unrecorded for the next check.
    public static func plan(_ detail: SeriesDetail, known: Set<String>?, index: DownloadIndex,
                            profile: UUID, maxPerCheck: Int = maxPerCheck) -> Plan {
        let chapters = detail.chapters
        let current = Set(chapters.map(\.id))
        guard let known else { return Plan(chapters: [], known: current) }
        if !known.isEmpty, !current.isEmpty, known.isDisjoint(with: current) {
            return Plan(chapters: [], known: current)
        }
        let wanted = chapters.filter { chapter in
            !known.contains(chapter.id) && !chapter.isRead
                && !(index[DownloadKey(chapter)]?.owners.contains(profile) ?? false)
        }
        let queued = Array(wanted.prefix(max(0, maxPerCheck)))
        let deferred = Set(wanted.dropFirst(queued.count).map(\.id))
        return Plan(chapters: queued, known: current.subtracting(deferred))
    }

    /// The favorites to load now: due (never checked, or longer ago than
    /// `checkInterval`), oldest check first, at most `limit`.
    public static func dueSeries(_ candidates: [SeriesRef], ledger: AutoDownloadLedger, profile: UUID,
                                 now: Date = Date(), interval: TimeInterval = checkInterval,
                                 limit: Int = maxSeriesPerCheck) -> [SeriesRef] {
        let checked = candidates.map { ($0, ledger[profile, $0]?.checkedAt) }
        return checked
            .filter { _, at in at.map { now.timeIntervalSince($0) >= interval } ?? true }
            .sorted { a, b in
                switch (a.1, b.1) {
                case (nil, nil): return a.0.storageKey < b.0.storageKey
                case (nil, _): return true
                case (_, nil): return false
                case let (x?, y?): return x == y ? a.0.storageKey < b.0.storageKey : x < y
                }
            }
            .prefix(max(0, limit)).map(\.0)
    }
}

/// Auto-Download New Chapters for one series: its own choice or the
/// profile's default, and which it is.
public struct AutoDownloadChoice: Equatable, Sendable {
    public var value: Bool
    public var isOverride: Bool
    public var profileDefault: Bool

    public init(value: Bool, isOverride: Bool, profileDefault: Bool) {
        self.value = value
        self.isOverride = isOverride
        self.profileDefault = profileDefault
    }

    /// "Default (Off)", "Default (On)", "On" or "Off".
    public var subtitle: String {
        isOverride ? AutoDownloadNew.title(value) : "Default (\(AutoDownloadNew.title(profileDefault)))"
    }
}

/// What this device last saw of each auto-downloading favorite, per
/// profile: the chapter IDs and when it checked. Device-local (in the
/// downloads folder, `DownloadStore.autoDownloadLedger`), because the
/// downloads are: another device's check must not mark chapters as seen
/// here.
public struct AutoDownloadLedger: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var known: Set<String>
        public var checkedAt: Date

        public init(known: Set<String>, checkedAt: Date) {
            self.known = known
            self.checkedAt = checkedAt
        }
    }

    /// Keyed by `"<profile>|<SeriesRef.storageKey>"`.
    public var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    static func key(_ profile: UUID, _ ref: SeriesRef) -> String { profile.uuidString + "|" + ref.storageKey }

    public subscript(profile: UUID, ref: SeriesRef) -> Entry? {
        get { entries[Self.key(profile, ref)] }
        set { entries[Self.key(profile, ref)] = newValue }
    }

    /// Drops a profile's entries (profile removed).
    public mutating func removeProfile(_ profile: UUID) {
        let prefix = profile.uuidString + "|"
        entries = entries.filter { !$0.key.hasPrefix(prefix) }
    }

    /// Drops every profile's entries for a server's series (server removed).
    public mutating func removeServer(_ id: UUID) {
        // After the profile's id, as `key` writes it.
        entries = entries.filter { !$0.key.dropFirst(36).hasPrefix("|\(id.uuidString)|") }
    }

    enum CodingKeys: String, CodingKey { case entries }

    /// Tolerant: an entry this build can't read is dropped, which only
    /// means that series records its chapters afresh on the next check.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = c.tolerantDictionary(.entries)
    }
}

public extension DownloadStore {
    /// `Downloads/auto-new.json`; empty when missing or unreadable.
    var autoDownloadLedger: AutoDownloadLedger {
        let url = directory.appendingPathComponent("auto-new.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder.downloads.decode(AutoDownloadLedger.self, from: $0) }
            ?? AutoDownloadLedger()
    }

    func saveAutoDownloadLedger(_ ledger: AutoDownloadLedger) {
        guard let data = try? JSONEncoder.downloads.encode(ledger) else { return }
        try? data.write(to: directory.appendingPathComponent("auto-new.json"), options: .atomic)
    }
}

public extension AppState {
    func autoDownloadNewDefault(profile: UUID) -> Bool {
        profileData[profile.uuidString]?.downloads?.autoDownloadNew ?? false
    }

    func autoDownloadNew(for ref: SeriesRef, profile: UUID) -> AutoDownloadChoice {
        let prefs = profileData[profile.uuidString]?.downloads
        let fallback = prefs?.autoDownloadNew ?? false
        if let own = prefs?.autoDownloadNewOverrides[ref.storageKey] {
            return AutoDownloadChoice(value: own, isOverride: true, profileDefault: fallback)
        }
        return AutoDownloadChoice(value: fallback, isOverride: false, profileDefault: fallback)
    }

    mutating func setAutoDownloadNewDefault(_ on: Bool, profile: UUID) {
        mutateDownloads(profile) { $0.autoDownloadNew = on ? true : nil }
    }

    /// Nil resets the series to the profile default.
    mutating func setAutoDownloadNew(_ on: Bool?, for ref: SeriesRef, profile: UUID) {
        mutateDownloads(profile) { $0.autoDownloadNewOverrides[ref.storageKey] = on }
    }

    /// Whether a new favorite should ask "Download new chapters of your
    /// favorites automatically?": once per profile, and only while
    /// Auto-Download is off.
    func offersAutoDownload(profile: UUID) -> Bool {
        let prefs = profileData[profile.uuidString]?.downloads
        return prefs?.autoDownloadOffered != true && prefs?.autoDownloadNew != true
    }

    mutating func markAutoDownloadOffered(profile: UUID) {
        mutateDownloads(profile) { $0.autoDownloadOffered = true }
    }

    /// The profile's favorites that auto-download new chapters.
    func autoDownloadFavorites(profile: UUID) -> [SeriesRef] {
        visibleFavorites(profile: profile).map(\.series.ref)
            .filter { autoDownloadNew(for: $0, profile: profile).value }
    }
}
