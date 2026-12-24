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
    /// The longest break between two reading days, in days.
    case comeback
    /// Languages read for at least `polyglotSeconds` each.
    case polyglot
    /// Different kanji in the Word List's words (iPhone and iPad).
    case kanjiHunter
    /// The age of the oldest series a chapter was finished of, in years.
    case timeTraveler

    /// An hour in a language counts it, so opening one chapter doesn't.
    static let polyglotSeconds = 3600.0

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .nightOwl: return "Night Owl"
        case .earlyBird: return "Early Bird"
        case .marathon: return "Marathon"
        case .bingeDay: return "Binge Day"
        case .couchTime: return "Couch Time"
        case .webtoonDistance: return "Webtoon Distance"
        case .comeback: return "Comeback"
        case .polyglot: return "Polyglot"
        case .kanjiHunter: return "Kanji Hunter"
        case .timeTraveler: return "Time Traveler"
        }
    }

    /// What unlocks it: seconds, chapters for `bingeDay`, metres for
    /// `webtoonDistance`, days for `comeback`, languages for `polyglot`, kanji for
    /// `kanjiHunter`, years for `timeTraveler`.
    public var milestone: Double {
        switch self {
        case .nightOwl: return 5 * 3600
        case .earlyBird: return 3 * 3600
        case .marathon: return 2 * 3600
        case .bingeDay: return 20
        case .couchTime: return 10 * 3600
        case .webtoonDistance: return 1000
        case .comeback: return 60
        case .polyglot: return 3
        case .kanjiHunter: return 100
        case .timeTraveler: return 50
        }
    }
}

/// How far the reading log is toward one hidden stat.
public struct HiddenStatProgress: Hashable, Identifiable, Sendable {
    public var stat: HiddenStat
    /// In the unit of `HiddenStat.milestone`.
    public var value: Double

    public var id: String { stat.rawValue }
    public var isUnlocked: Bool { value >= stat.milestone }
}

public extension ReadingActivity {
    /// Every hidden stat over the whole log, in `HiddenStat.allCases`
    /// order, from the sittings whose series `counts` allows (Comeback goes
    /// by every day read). `onTV`: this
    /// log's device is an Apple TV, so its own sittings are couch time
    /// (elsewhere Couch Time stays at zero). `language` names a series'
    /// language and `released` the year it came out, nil when it isn't
    /// known. `kanji`: `WordList.kanjiSaved`, as the Word List isn't in the log.
    func hiddenStats(onTV: Bool = false, kanji: Int = 0, calendar: Calendar = .current,
                     language: (String) -> String? = { _ in nil },
                     released: (String) -> Int? = { _ in nil },
                     counts: (String) -> Bool) -> [HiddenStatProgress] {
        var night = 0.0, early = 0.0, longest = 0.0, mostChapters = 0, couch = 0.0, metres = 0.0, age = 0
        var languages: [String: Double] = [:]
        // The day keys' years are the device calendar's, release years aren't.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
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
                if let name = language(key) { languages[name, default: 0] += sitting.seconds }
                if sitting.chapters > 0, let out = released(key), let date = Self.date(fromDayKey: day, calendar: calendar) {
                    age = max(age, gregorian.component(.year, from: date) - out)
                }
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
        // Every day with reading time, also in series that can't be named:
        // those days weren't a break.
        let dates = days.filter { $0.value.values.contains { $0.seconds > 0 } }
            .compactMap { Self.date(fromDayKey: $0.key, calendar: calendar) }.sorted()
        let longestBreak = zip(dates, dates.dropFirst())
            .compactMap { calendar.dateComponents([.day], from: $0, to: $1).day }.max() ?? 0
        let spoken = languages.values.filter { $0 >= HiddenStat.polyglotSeconds }.count
        let values: [HiddenStat: Double] = [.nightOwl: night, .earlyBird: early, .marathon: longest,
                                            .bingeDay: Double(mostChapters), .couchTime: couch,
                                            .webtoonDistance: metres, .comeback: Double(longestBreak),
                                            .polyglot: Double(spoken), .kanjiHunter: Double(kanji),
                                            .timeTraveler: Double(age)]
        return HiddenStat.allCases.map { HiddenStatProgress(stat: $0, value: values[$0] ?? 0) }
    }
}

public extension AppState {
    /// The profile's hidden stats. Only series it can be shown by name
    /// count (`nameableSeries`), so a stat never unlocks from reading the
    /// profile can't see.
    func hiddenStats(profile: UUID, gates: [UUID: SeriesGate], onTV: Bool = false, kanji: Int = 0) -> [HiddenStatProgress] {
        let names = nameableSeries(profile: profile, gates: gates)
        return (profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: ""))
            .hiddenStats(onTV: onTV, kanji: kanji, language: { seriesLanguages?[$0].flatMap(SeriesFacts.languageName) },
                         released: { seriesReleases?[$0]?.year }, counts: { names[$0] != nil })
    }
}
