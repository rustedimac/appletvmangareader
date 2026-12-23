import Foundation

/// Organizing the Word List (docs/WORD_LIST.md, "Organize"): status, tags
/// (automatic ones from what an entry already holds, plus the person's
/// own), sorts and the lookup signals that come from Recently Looked Up.

public enum WordStatus: String, Codable, Hashable, Sendable, CaseIterable {
    case new, learning, known

    public var title: String {
        switch self {
        case .new: "New"
        case .learning: "Learning"
        case .known: "Known"
        }
    }
}

/// A tag on an entry, as shown: its name (after renames) and where it came from.
public struct WordTag: Hashable, Sendable, Identifiable {
    /// The automatic name, or the person's tag as typed: what filters and
    /// removals keep.
    public var key: String
    public var name: String
    public var isAutomatic: Bool
    public var id: String { key }
}

public enum WordListSort: String, CaseIterable, Sendable {
    /// Saved or seen most recently first.
    case newest
    /// あいうえお order of the reading.
    case kana
    /// Looked up most often first.
    case mostLookedUp
    /// Looked up often but not lately: words you may be forgetting.
    case fading
    /// Seen in the most series first.
    case common

    public var title: String {
        switch self {
        case .newest: "Date Saved"
        case .kana: "Kana"
        case .mostLookedUp: "Times Looked Up"
        case .fading: "Fading"
        case .common: "Common in Your Manga"
        }
    }

    /// The order's name, as listed or `reversed`.
    public func directionLabel(reversed: Bool) -> String {
        switch self {
        case .newest: reversed ? "Oldest First" : "Newest First"
        case .kana: reversed ? "ん to あ" : "あ to ん"
        case .mostLookedUp, .fading, .common: reversed ? "Least First" : "Most First"
        }
    }
}

/// How often a word was looked up, from Recently Looked Up.
public struct WordLookups: Sendable {
    public var count: Int
    public var last: Date?
    public init(count: Int = 0, last: Date? = nil) { self.count = count; self.last = last }
}

extension WordList {
    /// Looked up this many times earns the "Keeps coming up" tag.
    public static let keepsComingUpAt = 3
    public static let keepsComingUp = "Keeps coming up"
    /// The automatic tag on Korean words and phrases.
    public static let korean = "Korean"
    /// Words too basic for "Keeps coming up" (they'd fill it).
    static let basicWords: Set<String> = ["の", "は", "を", "が", "に", "で", "と", "も", "へ", "や", "か", "な", "ね", "よ",
                                          "だ", "です", "ます", "する", "いる", "ある", "なる", "この", "その", "あの",
                                          "これ", "それ", "あれ", "ない", "て", "た"]

    /// The tags an entry shows: automatic ones it hasn't had removed (series,
    /// JLPT level, word type, status, Keeps coming up), then its own.
    public func tags(of entry: WordListEntry, lookups: WordLookups = WordLookups()) -> [WordTag] {
        let removed = Set(entry.removedTags ?? [])
        let auto = Self.automaticTags(entry, lookups: lookups).filter { !removed.contains($0) }
        let own = (entry.tags ?? []).filter { !auto.contains($0) }
        return auto.map { WordTag(key: $0, name: renamedTags?[$0] ?? $0, isAutomatic: true) }
            + own.map { WordTag(key: $0, name: renamedTags?[$0] ?? $0, isAutomatic: false) }
    }

    /// Every automatic tag the entry's data gives, removed ones included.
    public static func automaticTagKeys(_ entry: WordListEntry, lookups: WordLookups) -> [String] {
        automaticTags(entry, lookups: lookups)
    }

    static func automaticTags(_ entry: WordListEntry, lookups: WordLookups) -> [String] {
        var out: [String] = []
        for title in entry.appearances.map(\.series.title) where !out.contains(title) { out.append(title) }
        // Korean words and phrases are told apart from Japanese ones.
        if entry.language == "ko" { out.append(korean) }
        if entry.kind == .word {
            if let jlpt = entry.jlpt { out.append("N\(jlpt)") }
            if let level = entry.koreanLevel.flatMap(KoreanLevel.init(rawValue:)) { out.append(level.title) }
            if let type = wordType(entry.partsOfSpeech) { out.append(type) }
            out.append((entry.status ?? .new).title)
        }
        if lookups.count >= keepsComingUpAt, !basicWords.contains(entry.text) { out.append(keepsComingUp) }
        return out
    }

    /// "Verb", "Adjective", "Adverb", "Expression" or "Noun" from the
    /// card's part-of-speech names ("godan verb", "な-adjective"…).
    static func wordType(_ names: [String]) -> String? {
        let words = names.flatMap { $0.split(separator: " ").map(String.init) }
        func has(_ test: (String) -> Bool) -> Bool { words.contains(where: test) }
        if has({ $0 == "verb" }) { return "Verb" }
        if has({ $0.hasSuffix("adjective") }) { return "Adjective" }
        if has({ $0 == "adverb" || $0.hasSuffix("-adverb") }) { return "Adverb" }
        if has({ $0 == "expression" }) { return "Expression" }
        if has({ $0 == "noun" }) { return "Noun" }
        return nil
    }

    /// The automatic tag that finds a series' saved words, or nil when no
    /// entry has it.
    public func seriesTag(of series: SeriesRef) -> String? {
        for entry in entries {
            if let title = entry.appearances.first(where: { $0.series.ref == series })?.series.title,
               !(entry.removedTags ?? []).contains(title) { return title }
        }
        return nil
    }

    /// Every tag on the list, automatic ones first, each once, for the chip row.
    public func allTags(lookups: (WordListEntry) -> WordLookups) -> [WordTag] {
        var seen = Set<String>(), auto: [WordTag] = [], own: [WordTag] = []
        for entry in entries {
            for tag in tags(of: entry, lookups: lookups(entry)) where seen.insert(tag.key).inserted {
                if tag.isAutomatic { auto.append(tag) } else { own.append(tag) }
            }
        }
        return auto + own.sorted { $0.name < $1.name }
    }

    /// `entries` narrowed to every tag in `keys` and put in `sort` order.
    public func organized(_ entries: [WordListEntry], tags keys: Set<String>, sort: WordListSort,
                          lookups: (WordListEntry) -> WordLookups) -> [WordListEntry] {
        let kept = keys.isEmpty ? entries : entries.filter { e in
            keys.isSubset(of: Set(tags(of: e, lookups: lookups(e)).map(\.key)))
        }
        /// `kept` in order of `key`, worked out once for each word.
        func ordered<Key>(_ key: (WordListEntry) -> Key, _ before: (Key, Key) -> Bool) -> [WordListEntry] {
            kept.map { ($0, key($0)) }.sorted { before($0.1, $1.1) }.map(\.0)
        }
        switch sort {
        case .newest: return kept
        case .kana:
            return ordered({ WordListEntry.searchKey($0.reading ?? $0.text) }, <)
        case .mostLookedUp:
            return ordered({ lookups($0).count }, >)
        case .fading:
            let now = Date()
            // Often, then longest ago: count divided by days since.
            func score(_ e: WordListEntry) -> Double {
                let l = lookups(e)
                guard l.count > 1, let last = l.last else { return 0 }
                return Double(l.count) * max(1, now.timeIntervalSince(last) / 86_400)
            }
            return ordered(score, >)
        case .common:
            func series(_ e: WordListEntry) -> Int { Set(e.appearances.map(\.series.ref)).count }
            return ordered(series, >)
        }
    }

    // MARK: Changes

    public mutating func setStatus(_ status: WordStatus, for id: String) {
        edit(id) { $0.status = status == .new ? nil : status }
    }

    /// Puts an automatic tag back or takes it off, or adds or removes one of the person's own.
    public mutating func setTag(_ key: String, on: Bool, automatic: Bool, for id: String) {
        edit(id) { e in
            if automatic {
                var removed = Set(e.removedTags ?? [])
                if on { removed.remove(key) } else { removed.insert(key) }
                e.removedTags = removed.isEmpty ? nil : removed.sorted()
            } else {
                var own = e.tags ?? []
                own.removeAll { $0 == key }
                if on { own.append(key) }
                e.tags = own.isEmpty ? nil : own
            }
        }
    }

    /// Renames a tag everywhere. An automatic tag keeps its key, so it
    /// still follows the data; the person's own tags change on every entry.
    public mutating func renameTag(_ tag: WordTag, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if tag.isAutomatic {
            var names = renamedTags ?? [:]
            names[tag.key] = name == tag.key ? nil : name
            renamedTags = names.isEmpty ? nil : names
        } else {
            for i in entries.indices {
                guard var own = entries[i].tags, let at = own.firstIndex(of: tag.key) else { continue }
                own.remove(at: at)
                if !own.contains(name) { own.insert(name, at: at) }
                entries[i].tags = own
            }
        }
    }

    /// A word looked up again after it was marked Known goes back to Learning.
    public mutating func lookedUpAgain(_ id: String) {
        if entry(id)?.status == .known { setStatus(.learning, for: id) }
    }

    private mutating func edit(_ id: String, _ change: (inout WordListEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
    }
}
