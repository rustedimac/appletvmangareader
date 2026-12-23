import Foundation

/// How long the chapters left in the series being read would take (Stats >
/// What You Read > Reading): at the profile's usual pace over the last
/// weeks, and at its fastest and slowest four weeks in a row among them.
public struct BacklogPace: Hashable, Sendable {
    /// Chapters finished a week.
    public var usual: Double
    public var fastest: Double
    public var slowest: Double

    /// The weeks looked back on, and the fewest a pace needs.
    static let weeks = 12, fewestWeeks = 4

    /// "84 chapters left. At your usual pace that's about 6 weeks: 4 weeks
    /// at your fastest, 3 months at your slowest." Says "At least" when some
    /// series' length isn't known.
    public func text(left: Int, isAtLeast: Bool) -> String {
        let count = left == 1 ? "1 chapter" : "\(left.formatted()) chapters"
        let usual = Self.duration(weeks: Double(left) / usual)
        var text = "\(isAtLeast ? "At least \(count)" : count) left. At your usual pace that's about \(usual)"
        // Four weeks with nothing finished have no end to name.
        let fast = Self.duration(weeks: Double(left) / fastest)
        let slow = slowest > 0 ? Self.duration(weeks: Double(left) / slowest) : nil
        var ends: [String] = []
        if fast != usual { ends.append("\(fast) at your fastest") }
        if let slow, slow != usual { ends.append("\(slow) at your slowest") }
        if !ends.isEmpty { text += (ends.count == 1 ? ", " : ": ") + ends.joined(separator: ", ") }
        return text + "."
    }

    /// "1 week", "6 weeks", "4 months" from nine weeks, "3 years" from two.
    static func duration(weeks: Double) -> String {
        func count(_ n: Double, _ unit: String) -> String {
            let n = Int(n)
            return n == 1 ? "1 \(unit)" : "\(n.formatted()) \(unit)s"
        }
        let whole = max(1, weeks.rounded(.up))
        if whole < 9 { return count(whole, "week") }
        if whole < 104 { return count((weeks * 7 / 30.44).rounded(), "month") }
        return count((weeks * 7 / 365.25).rounded(), "year")
    }
}

public extension ReadingActivity {
    /// The pace over the last 12 whole weeks before today, or as many as
    /// the log covers; nil under four, or with no chapter finished in them.
    func backlogPace(now: Date = Date(), calendar: Calendar = .current) -> BacklogPace? {
        guard let first = firstDay(calendar: calendar),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
              let logged = calendar.dateComponents([.day], from: first, to: yesterday).day else { return nil }
        let weeks = min(BacklogPace.weeks, (logged + 1) / 7)
        guard weeks >= BacklogPace.fewestWeeks,
              let start = calendar.date(byAdding: .day, value: 1 - weeks * 7, to: yesterday) else { return nil }
        let chapters = days(from: start, through: yesterday, calendar: calendar).map { Double($0.reading.chapters) }
        let perWeek = stride(from: 0, to: chapters.count, by: 7).map { chapters[$0..<min($0 + 7, chapters.count)].reduce(0, +) }
        let usual = perWeek.reduce(0, +) / Double(weeks)
        guard usual > 0 else { return nil }
        let runs = (0...(perWeek.count - BacklogPace.fewestWeeks)).map {
            perWeek[$0..<($0 + BacklogPace.fewestWeeks)].reduce(0, +) / Double(BacklogPace.fewestWeeks)
        }
        return BacklogPace(usual: usual, fastest: runs.max() ?? usual, slowest: runs.min() ?? usual)
    }
}

public extension HistoryEntry {
    /// Chapters left to read: the listing's unread count, or fewer when this
    /// profile has read more since it was saved. Nil when neither is known,
    /// or for a series counted in volumes or books.
    var chaptersLeft: Int? {
        guard (series.countUnit ?? .chapter) == .chapter else { return nil }
        let own = series.chapterCount.map { max(0, $0 - chaptersRead) }
        return [series.unreadChapterCount, own].compactMap { $0 }.min()
    }
}

public extension AppState {
    /// The line over Stats > What You Read > Reading; nil with no pace or
    /// nothing known to be left.
    func backlogLine(_ entries: [HistoryEntry], profile: UUID, now: Date = Date(),
                     calendar: Calendar = .current) -> String? {
        let left = entries.compactMap(\.chaptersLeft)
        let total = left.reduce(0, +)
        guard total > 0, let pace = profileData[profile.uuidString]?.activity?.backlogPace(now: now, calendar: calendar)
        else { return nil }
        return pace.text(left: total, isAtLeast: left.count < entries.count)
    }
}
