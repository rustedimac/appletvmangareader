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
    /// Series that don't count in Stats (`SeriesRef.storageKey`), the
    /// series page's Count in Stats. Their reading stays in the log, so
    /// counting one again brings it back.
    public var leftOutSeries: Set<String> = []

    public init(pausesRecording: Bool = false, hidesSection: Bool = false, leftOutSeries: Set<String> = []) {
        self.pausesRecording = pausesRecording
        self.hidesSection = hidesSection
        self.leftOutSeries = leftOutSeries
    }

    public var isDefault: Bool { self == StatsPreferences() }

    private enum CodingKeys: String, CodingKey { case pausesRecording, hidesSection, leftOutSeries }

    // A value this build can't read means off.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pausesRecording = c.tolerant(.pausesRecording, default: false)
        hidesSection = c.tolerant(.hidesSection, default: false)
        leftOutSeries = Set(c.tolerantArray(.leftOutSeries) as [String])
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pausesRecording, forKey: .pausesRecording)
        try c.encode(hidesSection, forKey: .hidesSection)
        if !leftOutSeries.isEmpty { try c.encode(leftOutSeries.sorted(), forKey: .leftOutSeries) }
    }
}

public extension AppState {
    func statsPreferences(profile: UUID) -> StatsPreferences {
        profileData[profile.uuidString]?.stats ?? StatsPreferences()
    }

    mutating func setStatsPreferences(_ preferences: StatsPreferences, profile: UUID) {
        mutateData(profile) { $0.stats = preferences.isDefault ? nil : preferences }
    }

    func countsInStats(_ ref: SeriesRef, profile: UUID) -> Bool {
        !statsPreferences(profile: profile).leftOutSeries.contains(ref.storageKey)
    }

    mutating func setCountsInStats(_ counts: Bool, _ ref: SeriesRef, profile: UUID) {
        var preferences = statsPreferences(profile: profile)
        if counts { preferences.leftOutSeries.remove(ref.storageKey) } else { preferences.leftOutSeries.insert(ref.storageKey) }
        setStatsPreferences(preferences, profile: profile)
    }

    /// The profile's reading log as Stats counts it: without the series
    /// left out. Everything Stats, Home's At a Glance, the widget and the
    /// goals show reads this, not `ProfileData.activity`.
    func statsActivity(profile: UUID) -> ReadingActivity? {
        let data = profileData[profile.uuidString]
        guard let leftOut = data?.stats?.leftOutSeries, !leftOut.isEmpty else { return data?.activity }
        return data?.activity?.leavingOut(leftOut)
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
