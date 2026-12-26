import Foundation

/// Everything the profile's reading log holds for one series. Derived from
/// the sittings; nothing extra is saved. Not shown anywhere at the moment:
/// the series page's Your Reading block was taken off (John, 2026-12-20).
public struct SeriesReadingTotals: Hashable, Sendable {
    public var reading: ReadingDay
    public var sittings: Int
    /// The first and the latest day with a sitting.
    public var firstDay: Date
    public var lastDay: Date
}

public extension ReadingActivity {
    /// The sittings of the series stored under `key`; nil when there are none.
    func readingTotals(series key: String, calendar: Calendar = .current) -> SeriesReadingTotals? {
        // A server remap can leave the same key at two indices.
        let indices = Set(seriesKeys.indices.filter { seriesKeys[$0] == key })
        guard !indices.isEmpty else { return nil }
        var reading = ReadingDay.zero
        var sittings = 0
        var first: String?
        var last: String?
        for (day, devices) in sessions {
            for session in devices.values.joined() where indices.contains(session.series) {
                reading = reading + session.reading
                sittings += 1
                if first.map({ day < $0 }) ?? true { first = day }
                if last.map({ day > $0 }) ?? true { last = day }
            }
        }
        guard sittings > 0, let first, let last,
              let firstDay = Self.date(fromDayKey: first, calendar: calendar),
              let lastDay = Self.date(fromDayKey: last, calendar: calendar) else { return nil }
        return SeriesReadingTotals(reading: reading, sittings: sittings, firstDay: firstDay, lastDay: lastDay)
    }
}

public extension AppState {
    /// What the profile read of one series, all time; nil when nothing.
    func seriesReading(profile: UUID, series: SeriesRef, calendar: Calendar = .current) -> SeriesReadingTotals? {
        profileData[profile.uuidString]?.activity?.readingTotals(series: series.storageKey, calendar: calendar)
    }
}

public extension TimeLeft {
    /// Pages left in a series' chapters not marked read: each one's pages
    /// past the last page read. Nil when any chapter is an EPUB or text
    /// book, whose counts are sections, not pages, or when an unread
    /// chapter's page count isn't known yet (0, as servers report chapters
    /// never opened).
    static func seriesPagesLeft(_ chapters: [Chapter]) -> Int? {
        guard !chapters.contains(where: {
            $0.format == .epub || $0.format == .text || (!$0.isRead && $0.pageCount == 0)
        }) else { return nil }
        return chapters.filter { !$0.isRead }.reduce(0) { $0 + max(0, $1.pageCount - $1.lastPageRead) }
    }
}
