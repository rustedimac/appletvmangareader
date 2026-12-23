import Foundation

/// Words over a stretch of days (Collection > Stats > More Stats > Words):
/// what was saved to the Word List in it and is still there, or what was
/// looked up. It names no word and no series, so it needs no content rules.
public struct SavedWords: Hashable, Sendable {
    public struct Day: Hashable, Identifiable, Sendable {
        /// The start of the day (or, from `months`, of the month).
        public var day: Date
        public var count: Int
        public var id: Date { day }
    }

    /// Every day of the stretch, oldest first, days without any included.
    public var days: [Day]
    public var words: Int
    public var phrases: Int
    /// The day with the most, the latest of equals; nil without any.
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
        let byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.createdAt) }
        return SavedWords(from: first, through: last, calendar: calendar) { day in
            let saved = byDay[day] ?? []
            let words = saved.filter { $0.kind == .word }.count
            return (words, saved.count - words)
        }
    }

    /// One more lookup on the day of `date`.
    mutating func countLookup(at date: Date = Date(), calendar: Calendar = .current) {
        lookupDays = lookupDays ?? [:]
        lookupDays?[ReadingActivity.dayKey(for: date, calendar: calendar), default: 0] += 1
    }

    /// The first day with a lookup counted.
    var firstLookup: Date? {
        lookupDays?.keys.min().flatMap { ReadingActivity.date(fromDayKey: $0) }
    }

    /// The lookups on each day from `first` through `last`, a word looked up
    /// twice counted twice.
    func lookedUp(from first: Date, through last: Date, calendar: Calendar = .current) -> SavedWords {
        SavedWords(from: first, through: last, calendar: calendar) { day in
            (lookupDays?[ReadingActivity.dayKey(for: day, calendar: calendar)] ?? 0, 0)
        }
    }

    /// Recently Looked Up's words last looked up from `first` through
    /// `last`, by JLPT level from N5 up, each word once. Words without a
    /// level aren't counted, and a level without a word has an empty bar;
    /// no bars when no word has a level.
    func jlptLevels(from first: Date, through last: Date) -> [PatternBar] {
        let levels = entries.filter { (first...max(first, last)).contains($0.updatedAt) }.compactMap(\.jlpt)
        guard !levels.isEmpty else { return [] }
        return (1...5).reversed().map { level in
            PatternBar(id: "n\(level)", name: "N\(level)", seconds: Double(levels.filter { $0 == level }.count))
        }
    }
}

private extension SavedWords {
    init(from first: Date, through last: Date, calendar: Calendar, count: (Date) -> (words: Int, phrases: Int)) {
        self.init(days: [], words: 0, phrases: 0)
        var day = calendar.startOfDay(for: first)
        while day <= last {
            let found = count(day)
            words += found.words
            phrases += found.phrases
            days.append(Day(day: day, count: found.words + found.phrases))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = calendar.startOfDay(for: next)
        }
        bestDay = days.filter { $0.count > 0 }.max { ($0.count, $0.day) < ($1.count, $1.day) }
    }
}
