import Foundation

/// What the Word List gained over a stretch of days (Collection > Stats >
/// More Stats > Words Saved): what was saved in it and is still in the
/// list. It names no word and no series, so it needs no content rules.
public struct SavedWords: Hashable, Sendable {
    public struct Day: Hashable, Identifiable, Sendable {
        /// The start of the day (or, from `months`, of the month).
        public var day: Date
        public var count: Int
        public var id: Date { day }
    }

    /// Every day of the stretch, oldest first, days without a save included.
    public var days: [Day]
    public var words: Int
    public var phrases: Int
    /// The day with the most saves, the latest of equals; nil without any.
    public var bestDay: Day?

    public var isEmpty: Bool { words + phrases == 0 }

    /// `days` added up per calendar month, oldest first.
    public func months(calendar: Calendar = .current) -> [Day] {
        days.reduce(into: []) { out, day in
            guard let start = calendar.dateInterval(of: .month, for: day.day)?.start else { return }
            if out.last?.day == start {
                out[out.count - 1].count += day.count
            } else {
                out.append(Day(day: start, count: day.count))
            }
        }
    }
}

public extension WordList {
    /// The day the oldest entry still in the list was saved.
    var firstSaved: Date? { entries.map(\.createdAt).min() }

    /// The words and phrases first saved on each day from `first` through
    /// `last`. Saving one again from another page doesn't count again.
    func saved(from first: Date, through last: Date, calendar: Calendar = .current) -> SavedWords {
        var out = SavedWords(days: [], words: 0, phrases: 0)
        let byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.createdAt) }
        var day = calendar.startOfDay(for: first)
        while day <= last {
            let saved = byDay[day] ?? []
            let words = saved.filter { $0.kind == .word }.count
            out.words += words
            out.phrases += saved.count - words
            out.days.append(SavedWords.Day(day: day, count: saved.count))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = calendar.startOfDay(for: next)
        }
        out.bestDay = out.days.filter { $0.count > 0 }.max { ($0.count, $0.day) < ($1.count, $1.day) }
        return out
    }
}
