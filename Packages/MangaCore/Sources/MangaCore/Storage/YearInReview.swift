import Foundation

/// Collection > Stats, Year in Review: one calendar year of the reading log
/// (docs/COLLECTION.md). Derived from the log; nothing extra is saved.
public struct YearInReview: Hashable, Sendable {
    public var year: Int
    /// January 1 through December 31, or through today while the year runs.
    public var summary: ReadingRangeSummary
    /// The month with the most reading time.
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
}

public extension AppState {
    /// Whether the profile read anything in `year`: a cheap check for
    /// Stats' "2026 in Review" button, without building the review.
    func hasReading(profile: UUID, inYear year: Int) -> Bool {
        let prefix = String(format: "%04d-", year)
        return profileData[profile.uuidString]?.activity?.days.contains {
            $0.key.hasPrefix(prefix) && !$0.value.values.reduce(.zero, +).isEmpty
        } ?? false
    }

    /// The profile's reading in `year`; nil when it read nothing that year.
    func yearInReview(profile: UUID, gates: [UUID: SeriesGate], year: Int, today: Date = Date(),
                      calendar: Calendar = .current) -> YearInReview? {
        guard let activity = profileData[profile.uuidString]?.activity,
              let first = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let next = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)),
              let yearEnd = calendar.date(byAdding: .day, value: -1, to: next) else { return nil }
        let last = min(yearEnd, calendar.startOfDay(for: today))
        guard first <= last else { return nil }
        let summary = ReadingActivity.summary(.year, days: activity.days(from: first, through: last, calendar: calendar))
        guard summary.activeDays > 0 else { return nil }
        return YearInReview(
            year: year,
            summary: summary,
            busiestMonth: ReadingCalendar.months(summary.days, calendar: calendar)
                .filter { $0.reading.seconds > 0 }.max { $0.reading.seconds < $1.reading.seconds },
            series: readingBreakdown(profile: profile, gates: gates, from: first, through: last, calendar: calendar).series)
    }
}
