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

    /// A year is a bar per month, and so is All once it is longer than two
    /// months; anything shorter is a bar per day.
    public var chartsByMonth: Bool { range == .year || (range == .all && days.count > 62) }

    /// `days` and, for a period still running, its days to come (nothing
    /// read), so the calendar and the bars always show the whole week,
    /// month or year.
    public func wholePeriod(calendar: Calendar = .current) -> [LoggedDay] {
        guard let last = days.last?.day, let next = calendar.date(byAdding: .day, value: 1, to: last),
              let end = range.period(containing: last, calendar: calendar)?.end, next < end else { return days }
        return days + ReadingActivity(deviceID: "").days(from: next, through: end.addingTimeInterval(-1), calendar: calendar)
    }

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
            // A day can start at 01:00 (the clock goes forward at midnight); the next starts at 00:00 again.
            guard let next = calendar.date(byAdding: .day, value: 1, to: date).map({ calendar.startOfDay(for: $0) }),
                  next > date else { break }
            date = next
        }
        return out
    }

    /// The longest run of days in a row with reading in `days` (which are
    /// in order, one per day), with `restDays` as in `streak`; the latest one
    /// when two are as long.
    static func longestStreak(in days: [LoggedDay], restDays: Int = 0, calendar: Calendar = .current) -> ReadingStreak? {
        var best: ReadingStreak?
        // The run so far: the days with reading and the rest days between.
        var read: [Date] = [], rested: [Date] = []
        for day in days {
            if !day.reading.isEmpty {
                read.append(day.day)
                if read.count >= (best?.days ?? 0) { best = ReadingStreak(days: read.count, first: read[0], last: day.day) }
            } else if !read.isEmpty {
                rested.append(day.day)
                let week = lastWeek(of: rested, upTo: restDays + 1, calendar: calendar)
                guard week.count > restDays else { continue }
                // One too many: the run starts after the week's first rest day.
                read.removeAll { $0 < week[0] }
                rested.removeAll { $0 < read.first ?? .distantFuture }
            }
        }
        return best
    }

    /// The log over the period of `range` holding `date` (today when nil),
    /// from its first day through its last or through today, whichever
    /// comes first. All runs from the first day read through today.
    func summary(_ range: ReadingRange, at date: Date? = nil, today: Date = Date(), restDays: Int = 0,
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
        return Self.summary(range, days: start.map { days(from: $0, through: end, calendar: calendar) } ?? [],
                            restDays: restDays, calendar: calendar)
    }

    /// Totals, best day and longest streak over `days` (in order, one per day).
    static func summary(_ range: ReadingRange, days list: [LoggedDay], restDays: Int = 0,
                        calendar: Calendar = .current) -> ReadingRangeSummary {
        let active = list.filter { !$0.reading.isEmpty }
        return ReadingRangeSummary(
            range: range,
            days: list,
            total: active.reduce(.zero) { $0 + $1.reading },
            activeDays: active.count,
            bestDay: active.filter { $0.reading.seconds > 0 }.max { ($0.reading.seconds, $0.key) < ($1.reading.seconds, $1.key) },
            longestStreak: Self.longestStreak(in: list, restDays: restDays, calendar: calendar))
    }
}

public extension AppState {
    /// The profile's reading log over the period of `range` holding `date`
    /// (Collection > Stats; nil = the current one).
    func readingSummary(profile: UUID, range: ReadingRange, at date: Date? = nil, today: Date = Date(),
                        calendar: Calendar = .current) -> ReadingRangeSummary {
        (statsActivity(profile: profile) ?? ReadingActivity(deviceID: ""))
            .summary(range, at: date, today: today, restDays: goals(profile: profile).restDays ?? 0, calendar: calendar)
    }
}

// MARK: Calendar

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
    /// opened that day. A Hidden or locked series is in `day.reading` and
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

    /// The reading time that gets the strongest shade: what the longest
    /// quarter of the days read start at, so one very long day doesn't
    /// leave every other day faint.
    public static func fullShade(_ days: [LoggedDay]) -> Double {
        let times = days.map(\.reading.seconds).filter { $0 > 0 }.sorted()
        return times.isEmpty ? 0 : times[(times.count * 3 + 3) / 4 - 1]
    }

    /// The shade of a day: 0 when nothing was read, else 1...`levels` by
    /// its reading time against `full` (`fullShade`), the strongest from
    /// there up. A day with pages or chapters and no time still counts as
    /// read.
    public static func level(_ reading: ReadingDay, full: Double) -> Int {
        guard !reading.isEmpty else { return 0 }
        guard full > 0, reading.seconds > 0 else { return 1 }
        return min(max(Int((reading.seconds / full * Double(levels)).rounded(.up)), 1), levels)
    }

    /// One-letter weekday names in the calendar's order ("S M T W T F S").
    public static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        let shift = (calendar.firstWeekday - 1 + 7) % 7
        return Array(symbols[shift...] + symbols[..<shift])
    }
}

public extension AppState {
    /// What the profile read on one local day: the day's totals, and the
    /// series that may be named (`daySessions`), first opened first.
    func dayReading(profile: UUID, gates: [UUID: SeriesGate], on day: Date,
                    calendar: Calendar = .current) -> DayReading {
        let start = calendar.startOfDay(for: day)
        let key = ReadingActivity.dayKey(for: start, calendar: calendar)
        let total = statsActivity(profile: profile)?.day(key) ?? .zero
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
