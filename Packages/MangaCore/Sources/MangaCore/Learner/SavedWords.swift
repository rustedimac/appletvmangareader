import Foundation

/// Words over a stretch of days (Collection > Stats > More Stats > Words):
/// what was saved to the Word List in it and is still there, or what was
/// looked up. It names no word and no series, so it needs no content rules.
/// Also the pages read in Japanese (`AppState.japanesePages`), as `words`.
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

    /// How many different kanji the words in the list are written with
    /// (phrases don't count).
    var kanjiSaved: Int {
        Set(entries.lazy.filter { $0.kind == .word }.flatMap(\.text).filter(JapaneseText.isKanji)).count
    }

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

    /// How many entries were last sent to Anki from `first` through `last`.
    func sentToAnki(from first: Date, through last: Date) -> Int {
        entries.filter { $0.sentToAnkiAt.map { $0 >= first && $0 <= last } ?? false }.count
    }

    /// One more lookup on the day of `date`, of `word`, with JLPT level
    /// `jlpt` when it has one.
    mutating func countLookup(of word: String, jlpt: Int? = nil, at date: Date = Date(), calendar: Calendar = .current) {
        let day = ReadingActivity.dayKey(for: date, calendar: calendar)
        lookupDays = lookupDays ?? [:]
        lookupDays?[day, default: 0] += 1
        lookupWords = lookupWords ?? [:]
        lookupWords?[day, default: [:]][word, default: 0] += 1
        guard let jlpt else { return }
        lookupLevels = lookupLevels ?? [:]
        lookupLevels?[day, default: [:]][jlpt, default: 0] += 1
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

    /// The lookups from `first` through `last` of words with a JLPT level,
    /// per level from N5 up. A level without a lookup has an empty bar; no
    /// bars when none had a level.
    func jlptLevels(from first: Date, through last: Date, calendar: Calendar = .current) -> [PatternBar] {
        let from = ReadingActivity.dayKey(for: first, calendar: calendar)
        let through = ReadingActivity.dayKey(for: last, calendar: calendar)
        let days = (lookupLevels ?? [:]).filter { $0.key >= from && $0.key <= through }.values
        guard !days.isEmpty else { return [] }
        return (1...5).reversed().map { level in
            PatternBar(id: "n\(level)", name: "N\(level)", seconds: Double(days.reduce(0) { $0 + ($1[level] ?? 0) }))
        }
    }

    /// The words looked up most from `first` through `last`, and the kanji
    /// in the looked-up words, at most `limit` each, most first. Only what
    /// came up more than once.
    func mostLookedUp(from first: Date, through last: Date, limit: Int,
                      calendar: Calendar = .current) -> (words: [PatternBar], kanji: [PatternBar]) {
        let from = ReadingActivity.dayKey(for: first, calendar: calendar)
        let through = ReadingActivity.dayKey(for: last, calendar: calendar)
        var words: [String: Int] = [:], kanji: [String: Int] = [:]
        for (day, counts) in lookupWords ?? [:] where day >= from && day <= through {
            words.merge(counts, uniquingKeysWith: +)
        }
        for (word, count) in words {
            for character in Set(word) where JapaneseText.isKanji(character) { kanji[String(character), default: 0] += count }
        }
        func top(_ counts: [String: Int]) -> [PatternBar] {
            counts.filter { $0.value > 1 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(limit)
                .map { PatternBar(id: $0.key, name: $0.key, seconds: Double($0.value)) }
        }
        return (top(words), top(kanji))
    }
}

public extension AppState {
    /// The pages read on each day from `first` (nil: the first day with any)
    /// through `last` in series their server says are in Japanese; only
    /// series the profile can be shown by name.
    func japanesePages(profile: UUID, gates: [UUID: SeriesGate], from first: Date?, through last: Date,
                       calendar: Calendar = .current) -> SavedWords {
        let activity = statsActivity(profile: profile) ?? ReadingActivity(deviceID: "")
        let japanese = nameableSeries(profile: profile, gates: gates).keys.filter {
            seriesLanguages?[$0].flatMap(SeriesFacts.languageName) == "Japanese"
        }
        let keys = Set(japanese)
        let pages = activity.sessions.mapValues { devices in
            devices.values.joined().filter { activity.seriesKey(of: $0).map(keys.contains) ?? false }.reduce(0) { $0 + $1.pages }
        }.filter { $0.value > 0 }
        let start = first ?? pages.keys.min().flatMap { ReadingActivity.date(fromDayKey: $0, calendar: calendar) } ?? last
        return SavedWords(from: start, through: last, calendar: calendar) { day in
            (pages[ReadingActivity.dayKey(for: day, calendar: calendar)] ?? 0, 0)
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
