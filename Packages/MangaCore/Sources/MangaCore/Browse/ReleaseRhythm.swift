import Foundation

/// How often a favorite gets a chapter, worked out from the days its last
/// ones came out, and saved on `Favorite` (docs/COLLECTION.md, "Likely
/// next"). A guess: only for series that have kept a steady pace.
public struct ReleaseRhythm: Codable, Hashable, Sendable {
    /// When the newest chapter came out.
    public var last: Date
    /// Days from one chapter to the next.
    public var days: Int

    private static let day: TimeInterval = 86_400

    /// Nil for a series that is finished, paused or cancelled, that has fewer
    /// than five release days, or whose gaps differ too much. Gaps are 3 to
    /// 45 days, from the last nine release days.
    init?(_ chapters: [Chapter], status: String?) {
        if let status = status.flatMap(PublicationStatus.init(named:)), status != .ongoing { return nil }
        // The earlier of a chapter's two dates: a source's upload date, not
        // the day the server fetched it, and the day a file was added, not
        // its last rescan.
        let dated = chapters.compactMap { chapter in
            [chapter.updatedAt, chapter.addedAt].compactMap { $0 }.min().map { (chapter: chapter, date: $0) }
        }
        // Chapters that came together count once, and another team's later
        // release of a chapter doesn't count.
        var releases: [Date] = []
        for (chapter, date) in dated.sorted(by: { $0.date > $1.date })
        where releases.last.map({ $0.timeIntervalSince(date) >= Self.day }) ?? true {
            if dated.contains(where: { $0.date < date && $0.chapter.isOtherRelease(of: chapter) }) { continue }
            releases.append(date)
            if releases.count == 9 { break }
        }
        guard releases.count >= 5 else { return nil }
        let gaps = zip(releases, releases.dropFirst()).map { $0.timeIntervalSince($1) / Self.day }
        let usual = gaps.sorted()[gaps.count / 2]
        let steady = gaps.filter { abs($0 - usual) <= max(1.5, usual / 4) }.count
        guard (3...45).contains(usual), steady * 4 >= gaps.count * 3 else { return nil }
        last = releases[0]
        days = Int(usual.rounded())
    }

    private enum CodingKeys: String, CodingKey { case last, days }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        last = c.tolerant(.last, default: .distantPast)
        days = c.tolerant(.days, default: 0)
    }

    /// The day the next chapter is likely, today when it is late. Nil once a
    /// whole turn was missed.
    func due(now: Date, calendar: Calendar) -> Date? {
        guard days > 0, now < last.addingTimeInterval(Double(days) * 2 * Self.day),
              let next = calendar.date(byAdding: .day, value: days, to: last) else { return nil }
        return max(calendar.startOfDay(for: next), calendar.startOfDay(for: now))
    }
}

/// One row of Likely Next: a favorite and the day its next chapter is likely.
public struct UpcomingChapter: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    /// The start of the day.
    public var day: Date
    /// Days from one chapter to the next.
    public var every: Int

    public var id: SeriesRef { series.ref }
}

public extension AppState {
    /// The `favorites` with a steady pace, the one due first on top.
    func upcomingChapters(_ favorites: [Favorite], now: Date = Date(), calendar: Calendar = .current) -> [UpcomingChapter] {
        favorites.compactMap { favorite in
            guard let rhythm = favorite.rhythm, let day = rhythm.due(now: now, calendar: calendar) else { return nil }
            return UpcomingChapter(series: favorite.series, day: day, every: rhythm.days)
        }
        .sorted { ($0.day, $0.series.title) < ($1.day, $1.series.title) }
    }
}
