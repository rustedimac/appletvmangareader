import Foundation

/// A part of the day a sitting began in.
public enum DayPart: String, CaseIterable, Identifiable, Sendable {
    case morning, afternoon, evening, night

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .morning: return "Morning"
        case .afternoon: return "Afternoon"
        case .evening: return "Evening"
        case .night: return "Night"
        }
    }

    /// Morning from 5, afternoon from 12, evening from 17, night from 22.
    public init(minuteOfDay: Int) {
        switch minuteOfDay / 60 {
        case 5..<12: self = .morning
        case 12..<17: self = .afternoon
        case 17..<22: self = .evening
        default: self = .night
        }
    }
}

/// One bar of a pattern: a weekday or a part of the day and its time (or,
/// for `WordList.jlptLevels`, a level and its number of lookups).
public struct PatternBar: Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var seconds: Double
    /// What a number of things is out of ("3 of 84"); nil for a time.
    public var total: Int? = nil
}

/// When and how the profile reads over a stretch of days (Collection >
/// Stats, Reading Patterns). Counts only; no series is named.
public struct ReadingPatterns: Hashable, Sendable {
    /// Seven bars in the calendar's week order, from the day totals.
    public var weekdays: [PatternBar]
    /// Four bars, from the sittings (each counts where it began).
    public var dayParts: [PatternBar]
    public var sittings: Int
    public var averageSitting: Double
    public var longestSitting: Double
    /// The day of the longest sitting.
    public var longestSittingDay: Date?
    /// Pages a minute over the sittings; nil with no timed pages.
    public var pagesPerMinute: Double?
    /// Seven rows in `weekdays` order, 24 hours each: the sittings' time,
    /// spread over the hours each one spanned (a day's sittings stay in
    /// it, `ReadingActivity.add`).
    public var hours: [[Double]] = []
    /// Read in books, with the speed over the sittings that have any.
    public var text = BookText.zero
    public var wordsPerMinute: Double?
    public var charactersPerMinute: Double?

    public var isEmpty: Bool { sittings == 0 && weekdays.allSatisfy { $0.seconds == 0 } }
}

public extension ReadingActivity {
    /// The patterns of `days` (in order, as `days(from:through:)` gives them).
    func patterns(_ days: [LoggedDay], calendar: Calendar = .current) -> ReadingPatterns {
        var byWeekday = [Double](repeating: 0, count: 7)
        var byPart: [DayPart: Double] = [:]
        var count = 0, pages = 0
        var seconds = 0.0
        var text = BookText.zero, wordSeconds = 0.0, characterSeconds = 0.0
        var longest: (seconds: Double, day: Date)?
        var byHour = [[Double]](repeating: [Double](repeating: 0, count: 24), count: 7)
        func spread(_ sitting: ReadingSession, weekday: Int) {
            let start = min(sitting.start, sitting.end), end = sitting.end
            guard end > start else { byHour[weekday][start / 60] += sitting.seconds; return }
            for hour in (start / 60)...((end - 1) / 60) {
                let minutes = min(end, (hour + 1) * 60) - max(start, hour * 60)
                byHour[weekday][hour] += sitting.seconds * Double(minutes) / Double(end - start)
            }
        }
        for day in days {
            let weekday = (calendar.component(.weekday, from: day.day) - 1 + 7) % 7
            byWeekday[weekday] += day.reading.seconds
            for sitting in sessions(on: day.key) where sitting.seconds > 0 {
                count += 1
                seconds += sitting.seconds
                pages += sitting.pages
                text = text + sitting.text
                if sitting.text.words > 0 { wordSeconds += sitting.seconds }
                if sitting.text.characters > 0 { characterSeconds += sitting.seconds }
                byPart[DayPart(minuteOfDay: sitting.start), default: 0] += sitting.seconds
                spread(sitting, weekday: weekday)
                if sitting.seconds > (longest?.seconds ?? 0) { longest = (sitting.seconds, day.day) }
            }
        }
        let names = calendar.standaloneWeekdaySymbols
        let shift = (calendar.firstWeekday - 1 + 7) % 7
        let order = names.count == 7 ? Array(0..<7).map { ($0 + shift) % 7 } : []
        var patterns = ReadingPatterns(
            weekdays: order.map { PatternBar(id: "weekday.\($0 + 1)", name: names[$0], seconds: byWeekday[$0]) },
            dayParts: DayPart.allCases.map { PatternBar(id: $0.rawValue, name: $0.title, seconds: byPart[$0] ?? 0) },
            sittings: count,
            averageSitting: count > 0 ? seconds / Double(count) : 0,
            longestSitting: longest?.seconds ?? 0,
            longestSittingDay: longest?.day,
            pagesPerMinute: seconds > 0 && pages > 0 ? Double(pages) / (seconds / 60) : nil)
        patterns.hours = order.map { byHour[$0] }
        patterns.text = text
        if text.words > 0 { patterns.wordsPerMinute = Double(text.words) / (wordSeconds / 60) }
        if text.characters > 0 { patterns.charactersPerMinute = Double(text.characters) / (characterSeconds / 60) }
        return patterns
    }
}

public extension AppState {
    /// The profile's reading patterns over a summary's days.
    func readingPatterns(profile: UUID, days: [LoggedDay], calendar: Calendar = .current) -> ReadingPatterns {
        (profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: "")).patterns(days, calendar: calendar)
    }
}
