import Foundation

/// The stretch of days Collection > Stats shows.
public enum ReadingRange: String, CaseIterable, Codable, Sendable {
    case week, month, year, all

    /// How many days it covers, ending today; nil = from the first day
    /// with any reading.
    public var dayCount: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .year: return 365
        case .all: return nil
        }
    }
}

/// One calendar day of the reading log.
public struct LoggedDay: Hashable, Identifiable, Sendable {
    /// The start of the day.
    public var day: Date
    /// `ReadingActivity.dayKey` of it.
    public var key: String
    public var reading: ReadingDay
    public var id: String { key }
}

/// A run of days in a row with reading.
public struct ReadingStreak: Hashable, Sendable {
    public var days: Int
    public var first: Date
    public var last: Date
}

/// The reading log over a range of days, for the range picker, the
/// calendar heatmap and the tiles beside them. It names no series, so it
/// needs no content rules.
public struct ReadingRangeSummary: Hashable, Sendable {
    public var range: ReadingRange
    /// Every day of the range, oldest first, days without reading included
    /// (one cell each on the heatmap). Empty when nothing was ever read.
    public var days: [LoggedDay]
    public var total: ReadingDay
    /// Days of the range with any reading.
    public var activeDays: Int
    /// The day with the most reading time; nil when the range has none.
    public var bestDay: LoggedDay?
    /// The longest run of days in a row inside the range.
    public var longestStreak: ReadingStreak?

    /// Reading time per day that had any.
    public var secondsPerActiveDay: Double { activeDays > 0 ? total.seconds / Double(activeDays) : 0 }
}

public extension ReadingActivity {
    /// The first day with any reading.
    func firstDay(calendar: Calendar = .current) -> Date? {
        days.filter { !$0.value.values.reduce(.zero, +).isEmpty }.keys
            .compactMap { Self.date(fromDayKey: $0, calendar: calendar) }.min()
    }

    /// Each day from `first` through `last`, oldest first, with what was
    /// read on it (zero for days without reading).
    func days(from first: Date, through last: Date, calendar: Calendar = .current) -> [LoggedDay] {
        var out: [LoggedDay] = []
        var date = calendar.startOfDay(for: first)
        let end = calendar.startOfDay(for: last)
        while date <= end {
            let key = Self.dayKey(for: date, calendar: calendar)
            out.append(LoggedDay(day: date, key: key, reading: day(key)))
            guard let next = calendar.date(byAdding: .day, value: 1, to: date), next > date else { break }
            date = next
        }
        return out
    }

    /// The longest run of days in a row with reading in `days` (which are
    /// in order, one per day); the latest one when two are as long.
    static func longestStreak(in days: [LoggedDay]) -> ReadingStreak? {
        var best: ReadingStreak?
        var run: ReadingStreak?
        for day in days {
            guard !day.reading.isEmpty else { run = nil; continue }
            run = ReadingStreak(days: (run?.days ?? 0) + 1, first: run?.first ?? day.day, last: day.day)
            if let run, run.days >= (best?.days ?? 0) { best = run }
        }
        return best
    }

    /// The log over `range`, ending on `today`.
    func summary(_ range: ReadingRange, today: Date = Date(), calendar: Calendar = .current) -> ReadingRangeSummary {
        let end = calendar.startOfDay(for: today)
        let start: Date?
        if let count = range.dayCount {
            start = calendar.date(byAdding: .day, value: -(count - 1), to: end)
        } else {
            start = firstDay(calendar: calendar).map { min($0, end) }
        }
        let list = start.map { days(from: $0, through: end, calendar: calendar) } ?? []
        let active = list.filter { !$0.reading.isEmpty }
        return ReadingRangeSummary(
            range: range,
            days: list,
            total: active.reduce(.zero) { $0 + $1.reading },
            activeDays: active.count,
            bestDay: active.filter { $0.reading.seconds > 0 }.max { ($0.reading.seconds, $0.key) < ($1.reading.seconds, $1.key) },
            longestStreak: Self.longestStreak(in: list))
    }
}

public extension AppState {
    /// The profile's reading log over `range` (Collection > Stats).
    func readingSummary(profile: UUID, range: ReadingRange, today: Date = Date(),
                        calendar: Calendar = .current) -> ReadingRangeSummary {
        (profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: ""))
            .summary(range, today: today, calendar: calendar)
    }
}
