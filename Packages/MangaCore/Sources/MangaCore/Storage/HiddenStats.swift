import Foundation

/// A stat that isn't on Collection > Stats at all until the reading log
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
    /// Time read on Apple TV (sittings logged by this Apple TV).
    case couchTime
    /// Metres scrolled in the vertical (webtoon) reader.
    case webtoonDistance

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .nightOwl: return "Night Owl"
        case .earlyBird: return "Early Bird"
        case .marathon: return "Marathon"
        case .bingeDay: return "Binge Day"
        case .couchTime: return "Couch Time"
        case .webtoonDistance: return "Webtoon Distance"
        }
    }

    /// What unlocks it: seconds, chapters for `bingeDay`, metres for
    /// `webtoonDistance`.
    public var milestone: Double {
        switch self {
        case .nightOwl: return 5 * 3600
        case .earlyBird: return 3 * 3600
        case .marathon: return 2 * 3600
        case .bingeDay: return 20
        case .couchTime: return 10 * 3600
        case .webtoonDistance: return 1000
        }
    }
}

/// How far the reading log is toward one hidden stat.
public struct HiddenStatProgress: Hashable, Identifiable, Sendable {
    public var stat: HiddenStat
    /// Seconds, chapters for `bingeDay`, metres for `webtoonDistance`.
    public var value: Double

    public var id: String { stat.rawValue }
    public var isUnlocked: Bool { value >= stat.milestone }
}

public extension ReadingActivity {
    /// Every hidden stat over the whole log, in `HiddenStat.allCases`
    /// order, from the sittings whose series `counts` allows. `onTV`: this
    /// log's device is an Apple TV, so its own sittings are couch time
    /// (elsewhere Couch Time stays at zero).
    func hiddenStats(onTV: Bool = false, counts: (String) -> Bool) -> [HiddenStatProgress] {
        var night = 0.0, early = 0.0, longest = 0.0, mostChapters = 0, couch = 0.0, metres = 0.0
        for day in sessions.keys {
            var chapters = 0
            if onTV {
                for sitting in sessions[day]?[deviceID] ?? [] {
                    guard let key = seriesKey(of: sitting), counts(key) else { continue }
                    couch += sitting.seconds
                }
            }
            for sitting in sessions(on: day) {
                guard let key = seriesKey(of: sitting), counts(key) else { continue }
                chapters += sitting.chapters
                metres += sitting.metres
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
                                            .bingeDay: Double(mostChapters), .couchTime: couch,
                                            .webtoonDistance: metres]
        return HiddenStat.allCases.map { HiddenStatProgress(stat: $0, value: values[$0] ?? 0) }
    }
}

public extension AppState {
    /// The profile's hidden stats. Only series it can be shown by name
    /// count (`nameableSeries`), so a stat never unlocks from reading the
    /// profile can't see.
    func hiddenStats(profile: UUID, gates: [UUID: SeriesGate], onTV: Bool = false) -> [HiddenStatProgress] {
        let names = nameableSeries(profile: profile, gates: gates)
        return (profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: ""))
            .hiddenStats(onTV: onTV) { names[$0] != nil }
    }
}
