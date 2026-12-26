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

    public init(pausesRecording: Bool = false, hidesSection: Bool = false) {
        self.pausesRecording = pausesRecording
        self.hidesSection = hidesSection
    }

    public var isDefault: Bool { self == StatsPreferences() }

    private enum CodingKeys: String, CodingKey { case pausesRecording, hidesSection }

    // A value this build can't read means off.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pausesRecording = c.tolerant(.pausesRecording, default: false)
        hidesSection = c.tolerant(.hidesSection, default: false)
    }
}

public extension AppState {
    func statsPreferences(profile: UUID) -> StatsPreferences {
        profileData[profile.uuidString]?.stats ?? StatsPreferences()
    }

    mutating func setStatsPreferences(_ preferences: StatsPreferences, profile: UUID) {
        mutateData(profile) { $0.stats = preferences.isDefault ? nil : preferences }
    }
}
