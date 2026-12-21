import Foundation

/// One series' reading this week against last week (Collection > Stats,
/// What You Read).
public struct SeriesChange: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    public var thisWeek: Double
    public var lastWeek: Double
    public var id: SeriesRef { series.ref }
    /// Seconds more (or, below zero, fewer) than last week.
    public var change: Double { thisWeek - lastWeek }
}

public extension AppState {
    /// The series whose reading changed most between this calendar week so
    /// far (`calendar`'s first weekday) and the same days of last week, at
    /// most `limit`, biggest change first. Only series the profile can be
    /// shown by name.
    func weekOverWeek(profile: UUID, gates: [UUID: SeriesGate], now: Date = Date(), limit: Int = 5,
                      calendar: Calendar = .current) -> [SeriesChange] {
        guard let thisStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let lastStart = calendar.date(byAdding: .day, value: -7, to: thisStart),
              let lastEnd = calendar.date(byAdding: .day, value: -7, to: now) else { return [] }
        let this = readingBreakdown(profile: profile, gates: gates, from: thisStart, through: now, calendar: calendar)
        let last = readingBreakdown(profile: profile, gates: gates, from: lastStart, through: lastEnd, calendar: calendar)
        var changes: [SeriesRef: SeriesChange] = [:]
        for entry in this.series {
            changes[entry.series.ref] = SeriesChange(series: entry.series, thisWeek: entry.reading.seconds, lastWeek: 0)
        }
        for entry in last.series {
            changes[entry.series.ref, default: SeriesChange(series: entry.series, thisWeek: 0, lastWeek: 0)]
                .lastWeek = entry.reading.seconds
        }
        let moved = changes.values.filter { abs($0.change) >= 60 }
        return Array(moved.sorted { (abs($0.change), $1.series.title) > (abs($1.change), $0.series.title) }.prefix(limit))
    }
}
