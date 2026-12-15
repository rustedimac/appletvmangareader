import Foundation

/// A stat that stays locked on Collection > Stats until the reading log
/// reaches its milestone.
public enum HiddenStat: String, CaseIterable, Identifiable, Sendable {
    /// Time in sittings that began at night (`DayPart.night`, 22 to 5).
    case nightOwl
    /// Time in sittings that began from 5 up to 7.
    case earlyBird
    /// The longest sitting.
    case marathon
    /// The most chapters finished in one day.
    case bingeDay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .nightOwl: return "Night Owl"
        case .earlyBird: return "Early Bird"
        case .marathon: return "Marathon"
        case .bingeDay: return "Binge Day"
        }
    }

    /// Shown while locked: where to look, not the number to reach.
    public var hint: String {
        switch self {
        case .nightOwl: return "Read at night"
        case .earlyBird: return "Read before 7 AM"
        case .marathon: return "One long sitting"
        case .bingeDay: return "One big day"
        }
    }

    /// What unlocks it: seconds, or chapters for `bingeDay`.
    public var milestone: Double {
        switch self {
        case .nightOwl: return 5 * 3600
        case .earlyBird: return 3 * 3600
        case .marathon: return 2 * 3600
        case .bingeDay: return 20
        }
    }
}

/// How far the reading log is toward one hidden stat.
public struct HiddenStatProgress: Hashable, Identifiable, Sendable {
    public var stat: HiddenStat
    /// Seconds, or chapters for `bingeDay`.
    public var value: Double

    public var id: String { stat.rawValue }
    public var isUnlocked: Bool { value >= stat.milestone }
}

public extension ReadingActivity {
    /// Every hidden stat over the whole log, in `HiddenStat.allCases`
    /// order, from the sittings whose series `counts` allows.
    func hiddenStats(counts: (String) -> Bool) -> [HiddenStatProgress] {
        var night = 0.0, early = 0.0, longest = 0.0, mostChapters = 0
        for day in sessions.keys {
            var chapters = 0
            for sitting in sessions(on: day) {
                guard let key = seriesKey(of: sitting), counts(key) else { continue }
                chapters += sitting.chapters
                longest = max(longest, sitting.seconds)
                if DayPart(minuteOfDay: sitting.start) == .night {
                    night += sitting.seconds
                } else if sitting.start < 7 * 60 {
                    early += sitting.seconds
                }
            }
            mostChapters = max(mostChapters, chapters)
        }
        let values: [HiddenStat: Double] = [.nightOwl: night, .earlyBird: early, .marathon: longest,
                                            .bingeDay: Double(mostChapters)]
        return HiddenStat.allCases.map { HiddenStatProgress(stat: $0, value: values[$0] ?? 0) }
    }
}

public extension AppState {
    /// The profile's hidden stats. Only series it can be shown by name
    /// count (`nameableSeries`), so a stat never unlocks from reading the
    /// profile can't see.
    func hiddenStats(profile: UUID, gates: [UUID: SeriesGate]) -> [HiddenStatProgress] {
        let names = nameableSeries(profile: profile, gates: gates)
        return (profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: ""))
            .hiddenStats { names[$0] != nil }
    }
}
