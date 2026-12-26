import Foundation

/// Collection > Stats, Year in Review and Monthly Recap: one calendar year,
/// or one month, of the reading log (docs/COLLECTION.md). Derived from the
/// log; nothing extra is saved.
public struct YearInReview: Hashable, Sendable {
    public var year: Int
    /// 1...12 for a Monthly Recap; nil for the whole year.
    public var month: Int?
    /// The year's or month's days, through today while it runs.
    public var summary: ReadingRangeSummary
    /// The month with the most reading time (a whole year only).
    public var busiestMonth: LoggedMonth?
    /// The year's series that the profile can see by name, most time first
    /// (`AppState.readingBreakdown`); hidden and blurred ones are left out.
    public var series: [SeriesReading]

    /// The year a review covers on `today`: the running year in December,
    /// the year just ended in January, and none the rest of the year.
    public static func year(on today: Date, calendar: Calendar = .current) -> Int? {
        let parts = calendar.dateComponents([.year, .month], from: today)
        guard let year = parts.year, let month = parts.month else { return nil }
        switch month {
        case 12: return year
        case 1: return year - 1
        default: return nil
        }
    }

    /// The month a Monthly Recap covers on `today`: the month just ended,
    /// during the first `recapDays` days of the next one; else none.
    public static func recapMonth(on today: Date, calendar: Calendar = .current) -> (year: Int, month: Int)? {
        guard calendar.component(.day, from: today) <= recapDays,
              let earlier = calendar.date(byAdding: .month, value: -1, to: today) else { return nil }
        let parts = calendar.dateComponents([.year, .month], from: earlier)
        guard let year = parts.year, let month = parts.month else { return nil }
        return (year, month)
    }

    /// Days into a month that the last month's recap is offered.
    public static let recapDays = 7
}

public extension AppState {
    /// Whether the profile read anything in `year` (or one month of it): a
    /// cheap check for Stats' review buttons, without building the review.
    func hasReading(profile: UUID, inYear year: Int, month: Int? = nil) -> Bool {
        let prefix = month.map { String(format: "%04d-%02d-", year, $0) } ?? String(format: "%04d-", year)
        return statsActivity(profile: profile)?.days.contains {
            $0.key.hasPrefix(prefix) && !$0.value.values.reduce(.zero, +).isEmpty
        } ?? false
    }

    /// The profile's reading in `year`, or in one `month` of it (1...12);
    /// nil when it read nothing then.
    func yearInReview(profile: UUID, gates: [UUID: SeriesGate], year: Int, month: Int? = nil, today: Date = Date(),
                      calendar: Calendar = .current) -> YearInReview? {
        guard let activity = statsActivity(profile: profile),
              let first = calendar.date(from: DateComponents(year: year, month: month ?? 1, day: 1)),
              let next = calendar.date(byAdding: month == nil ? .year : .month, value: 1, to: first),
              let periodEnd = calendar.date(byAdding: .day, value: -1, to: next) else { return nil }
        let last = min(periodEnd, calendar.startOfDay(for: today))
        guard first <= last else { return nil }
        let summary = ReadingActivity.summary(month == nil ? .year : .month,
                                              days: activity.days(from: first, through: last, calendar: calendar),
                                              restDays: goals(profile: profile).restDays ?? 0, calendar: calendar)
        guard summary.activeDays > 0 else { return nil }
        return YearInReview(
            year: year,
            month: month,
            summary: summary,
            busiestMonth: month != nil ? nil : ReadingCalendar.months(summary.days, calendar: calendar)
                .filter { $0.reading.seconds > 0 }.max { $0.reading.seconds < $1.reading.seconds },
            series: readingBreakdown(profile: profile, gates: gates, from: first, through: last, calendar: calendar).series)
    }
}
