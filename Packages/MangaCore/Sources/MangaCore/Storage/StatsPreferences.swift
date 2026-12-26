import Foundation

/// A profile's choices about its reading stats (Settings > History and
/// Stats). Both are off until the profile turns them on.
public struct StatsPreferences: Codable, Hashable, Sendable {
    /// Pause Stats: while on, nothing is added to the reading log (no
    /// time, pages, sittings or chapters per day). Progress is still saved.
    public var pausesRecording = false
    /// Show Stats turned off: Collection has no Stats section. Nothing is
    /// deleted, and reading is still logged unless it is paused too.
    public var hidesSection = false
    /// Series kept out of History and Stats (`SeriesRef.storageKey`), the
    /// series page's Hide Activity. Their reading stays in the log, so
    /// turning it off brings them back.
    public var activityHiddenSeries: Set<String> = []

    public init(pausesRecording: Bool = false, hidesSection: Bool = false, activityHiddenSeries: Set<String> = []) {
        self.pausesRecording = pausesRecording
        self.hidesSection = hidesSection
        self.activityHiddenSeries = activityHiddenSeries
    }

    public var isDefault: Bool { self == StatsPreferences() }

    private enum CodingKeys: String, CodingKey { case pausesRecording, hidesSection, activityHiddenSeries }

    // A value this build can't read means off.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pausesRecording = c.tolerant(.pausesRecording, default: false)
        hidesSection = c.tolerant(.hidesSection, default: false)
        activityHiddenSeries = Set(c.tolerantArray(.activityHiddenSeries) as [String])
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pausesRecording, forKey: .pausesRecording)
        try c.encode(hidesSection, forKey: .hidesSection)
        if !activityHiddenSeries.isEmpty { try c.encode(activityHiddenSeries.sorted(), forKey: .activityHiddenSeries) }
    }
}

public extension AppState {
    func statsPreferences(profile: UUID) -> StatsPreferences {
        profileData[profile.uuidString]?.stats ?? StatsPreferences()
    }

    mutating func setStatsPreferences(_ preferences: StatsPreferences, profile: UUID) {
        mutateData(profile) { $0.stats = preferences.isDefault ? nil : preferences }
    }

    /// Hide Activity on the series page: Not Tracked for one series. Out of
    /// History, Stats, trackers, Continue Reading and Home's other rows of
    /// what was read.
    func hidesActivity(of ref: SeriesRef, profile: UUID) -> Bool {
        statsPreferences(profile: profile).activityHiddenSeries.contains(ref.storageKey)
    }

    mutating func setHidesActivity(_ hides: Bool, of ref: SeriesRef, profile: UUID) {
        var preferences = statsPreferences(profile: profile)
        if hides { preferences.activityHiddenSeries.insert(ref.storageKey) } else { preferences.activityHiddenSeries.remove(ref.storageKey) }
        setStatsPreferences(preferences, profile: profile)
    }

    /// The profile's reading log as Stats counts it: without the
    /// series that hide their activity. Everything Stats, Home's At a
    /// Glance, the widget and the goals show reads this, not `ProfileData.activity`.
    func statsActivity(profile: UUID) -> ReadingActivity? {
        let data = profileData[profile.uuidString]
        guard let excluded = data?.stats?.activityHiddenSeries, !excluded.isEmpty else { return data?.activity }
        return data?.activity?.leavingOut(excluded)
    }
}

extension ReadingActivity {
    /// The log without the sittings of `series`, their time, pages and
    /// chapters taken off their days. Reading with no sitting (from before
    /// they were kept) names no series, so it stays.
    func leavingOut(_ series: Set<String>) -> ReadingActivity {
        var out = self
        for (day, devices) in sessions {
            for (device, list) in devices {
                let gone = list.filter { seriesKey(of: $0).map(series.contains) ?? false }
                guard !gone.isEmpty else { continue }
                let kept = list.filter { seriesKey(of: $0).map(series.contains) != true }
                out.sessions[day]?[device] = kept.isEmpty ? nil : kept
                out.takeOff(gone.reduce(.zero) { $0 + $1.reading }, day: day, device: device)
            }
            out.dropDayIfEmpty(day)
        }
        return out
    }

    mutating func takeOff(_ gone: ReadingDay, day: String, device: String) {
        var left = days[day]?[device] ?? .zero
        left.seconds = max(left.seconds - gone.seconds, 0)
        left.pages = max(left.pages - gone.pages, 0)
        left.chapters = max(left.chapters - gone.chapters, 0)
        days[day]?[device] = left.isEmpty ? nil : left
    }

    mutating func dropDayIfEmpty(_ day: String) {
        if sessions[day]?.isEmpty == true { sessions[day] = nil }
        if days[day]?.isEmpty == true { days[day] = nil }
    }
}
