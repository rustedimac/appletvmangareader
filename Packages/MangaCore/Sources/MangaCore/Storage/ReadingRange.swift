import Foundation

/// The stretch of days Collection > Stats shows: a calendar week, month
/// or year (the current one, or an earlier one stepped back to), or all.
public enum ReadingRange: String, CaseIterable, Codable, Identifiable, Sendable {
    case week, month, year, all

    public var id: String { rawValue }

    /// One short word, for a tab.
    public var title: String {
        switch self {
        case .week: return "Week"
        case .month: return "Month"
        case .year: return "Year"
        case .all: return "All"
        }
    }

    /// The calendar unit one step covers; nil for All, which has no steps.
    public var unit: Calendar.Component? {
        switch self {
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        case .all: return nil
        }
    }

    /// The calendar week (in the region's first weekday), month or year
    /// holding `date`; nil for All.
    public func period(containing date: Date, calendar: Calendar = .current) -> DateInterval? {
        unit.flatMap { calendar.dateInterval(of: $0, for: date) }
    }

    /// The start of the period `by` steps from the one holding `date`.
    public func step(_ date: Date, by: Int, calendar: Calendar = .current) -> Date {
        guard let unit, let start = period(containing: date, calendar: calendar)?.start else { return date }
        return calendar.date(byAdding: unit, value: by, to: start) ?? date
    }

    /// Whether `a` and `b` fall in the same period (always for All).
    public func samePeriod(_ a: Date, _ b: Date, calendar: Calendar = .current) -> Bool {
        period(containing: a, calendar: calendar)?.start == period(containing: b, calendar: calendar)?.start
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

    /// The months with any reading, as "2026-12" (the month grid's dots).
    var monthsRead: Set<String> {
        Set(days.filter { !$0.value.values.reduce(.zero, +).isEmpty }.keys.map { String($0.prefix(7)) })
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

    /// The log over the period of `range` holding `date` (today when nil),
    /// from its first day through its last or through today, whichever
    /// comes first. All runs from the first day read through today.
    func summary(_ range: ReadingRange, at date: Date? = nil, today: Date = Date(),
                 calendar: Calendar = .current) -> ReadingRangeSummary {
        let now = calendar.startOfDay(for: today)
        let start: Date?
        var end = now
        if let period = range.period(containing: min(date ?? now, now), calendar: calendar) {
            start = period.start
            if let last = calendar.date(byAdding: .day, value: -1, to: period.end) { end = min(calendar.startOfDay(for: last), now) }
        } else {
            start = firstDay(calendar: calendar).map { min($0, now) }
        }
        return Self.summary(range, days: start.map { days(from: $0, through: end, calendar: calendar) } ?? [])
    }

    /// Totals, best day and longest streak over `days` (in order, one per day).
    static func summary(_ range: ReadingRange, days list: [LoggedDay]) -> ReadingRangeSummary {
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
    /// The profile's reading log over the period of `range` holding `date`
    /// (Collection > Stats; nil = the current one).
    func readingSummary(profile: UUID, range: ReadingRange, at date: Date? = nil, today: Date = Date(),
                        calendar: Calendar = .current) -> ReadingRangeSummary {
        (profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: ""))
            .summary(range, at: date, today: today, calendar: calendar)
    }
}

// MARK: Calendar

/// A block of the Stats calendar: the days of one month, or of a whole
/// short range, laid out in weeks.
public struct CalendarBlock: Hashable, Identifiable, Sendable {
    /// "2026-12" for a month; "range" for a block that isn't one month.
    public var id: String
    /// The first day of the month the block shows; nil when the block is a
    /// run of days that needs no title.
    public var month: Date?
    /// Rows of seven, starting on the calendar's first weekday. nil = no
    /// day in that place (before the first day or after the last). A run
    /// (a week, or a month so far) keeps its days under their weekdays.
    public var weeks: [[LoggedDay?]]
    /// The weekday letter over each of the seven columns.
    public var weekdays: [String]
}

/// One calendar month of the reading log.
public struct LoggedMonth: Hashable, Identifiable, Sendable {
    /// The first day of the month.
    public var month: Date
    public var reading: ReadingDay
    public var id: Date { month }
}

/// One series on one day: everything read of it that day.
public struct DaySeriesReading: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    public var reading: ReadingDay
    /// When the first sitting began, in minutes from midnight.
    public var start: Int
    public var sittings: Int
    public var id: SeriesRef { series.ref }
}

/// What a profile read on one day, for the day page of Stats.
public struct DayReading: Hashable, Sendable {
    public var day: LoggedDay
    /// The series that may be shown by name, in the order they were first
    /// opened that day. A hidden or blurred series is in `day.reading` and
    /// not here.
    public var series: [DaySeriesReading]
}

public enum ReadingCalendar {
    /// How many shades a day can have, above "nothing read".
    public static let levels = 4

    /// `days` (in order, one per day) as rows of seven.
    public static func weeks(_ days: [LoggedDay], calendar: Calendar = .current) -> [[LoggedDay?]] {
        guard let first = days.first else { return [] }
        let lead = (calendar.component(.weekday, from: first.day) - calendar.firstWeekday + 7) % 7
        var cells: [LoggedDay?] = Array(repeating: nil, count: lead) + days.map { Optional($0) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// The calendar for a range: one block per month, newest first, or one
    /// untitled block for a short range.
    public static func blocks(_ days: [LoggedDay], byMonth: Bool, calendar: Calendar = .current) -> [CalendarBlock] {
        guard !days.isEmpty else { return [] }
        let symbols = weekdaySymbols(calendar: calendar)
        guard byMonth else {
            return [CalendarBlock(id: "range", month: nil, weeks: weeks(days, calendar: calendar), weekdays: symbols)]
        }
        var order: [String] = []
        var groups: [String: [LoggedDay]] = [:]
        for day in days {
            let key = String(day.key.prefix(7))
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(day)
        }
        return order.reversed().compactMap { key in
            guard let list = groups[key], let first = list.first else { return nil }
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: first.day))
            return CalendarBlock(id: key, month: start, weeks: weeks(list, calendar: calendar), weekdays: symbols)
        }
    }

    /// `days` added up per calendar month, oldest first.
    public static func months(_ days: [LoggedDay], calendar: Calendar = .current) -> [LoggedMonth] {
        var out: [LoggedMonth] = []
        for day in days {
            guard let start = calendar.date(from: calendar.dateComponents([.year, .month], from: day.day)) else { continue }
            if let last = out.indices.last, out[last].month == start {
                out[last].reading = out[last].reading + day.reading
            } else {
                out.append(LoggedMonth(month: start, reading: day.reading))
            }
        }
        return out
    }

    /// The shade of a day: 0 when nothing was read, else 1...`levels` by
    /// its reading time against the range's best day. A day with pages or
    /// chapters and no time still counts as read.
    public static func level(_ reading: ReadingDay, best: Double) -> Int {
        guard !reading.isEmpty else { return 0 }
        guard best > 0, reading.seconds > 0 else { return 1 }
        return min(max(Int((reading.seconds / best * Double(levels)).rounded(.up)), 1), levels)
    }

    /// One-letter weekday names in the calendar's order ("S M T W T F S").
    public static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        let shift = (calendar.firstWeekday - 1 + 7) % 7
        return Array(symbols[shift...] + symbols[..<shift])
    }
}

public extension ReadingRange {
    /// A long range shows a calendar per month and a bar per month.
    var showsMonths: Bool { self == .year || self == .all }
}

public extension AppState {
    /// What the profile read on one local day: the day's totals, and the
    /// series that may be named (`daySessions`), first opened first.
    func dayReading(profile: UUID, gates: [UUID: SeriesGate], on day: Date,
                    calendar: Calendar = .current) -> DayReading {
        let start = calendar.startOfDay(for: day)
        let key = ReadingActivity.dayKey(for: start, calendar: calendar)
        let total = profileData[profile.uuidString]?.activity?.day(key) ?? .zero
        var order: [SeriesRef] = []
        var bySeries: [SeriesRef: DaySeriesReading] = [:]
        for item in daySessions(profile: profile, gates: gates, on: start, calendar: calendar) {
            guard let series = item.series else { continue }
            if var known = bySeries[series.ref] {
                known.reading = known.reading + item.session.reading
                known.sittings += 1
                bySeries[series.ref] = known
            } else {
                order.append(series.ref)
                bySeries[series.ref] = DaySeriesReading(series: series, reading: item.session.reading,
                                                        start: item.session.start, sittings: 1)
            }
        }
        return DayReading(day: LoggedDay(day: start, key: key, reading: total),
                          series: order.compactMap { bySeries[$0] })
    }
}
