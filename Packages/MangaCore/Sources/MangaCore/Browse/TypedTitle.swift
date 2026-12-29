import Foundation

/// Letters typed to reach a title, as in Finder: those within a second of each
/// other are one word.
public struct TypedWord: Sendable {
    public private(set) var text = ""
    private var last = -Double.infinity

    public init() {}

    /// `now` in seconds. True: a new word. Nil: a space with no word before it,
    /// which is the page's.
    public mutating func type(_ letters: String, at now: Double) -> Bool? {
        let isNew = now - last > 1
        if isNew, letters == " " { return nil }
        text = isNew ? letters : text + letters
        last = now
        return isNew
    }
}

public extension [Chapter] {
    /// The one whose number is typed, or the volume in a series made of those.
    func numbered(_ typed: String) -> Chapter? {
        guard let number = Double(typed) else { return nil }
        return first { $0.number == number } ?? first { $0.volume == number }
    }
}

extension AlphabetIndex {
    /// Case, accents and leading quotes don't matter. Kana finds kanji titles by
    /// their reading, a Korean consonant the titles under it.
    public static func starts(_ title: String, with typed: String) -> Bool {
        guard let first = typed.unicodeScalars.first else { return false }
        let key = key(for: title)
        if !(0xAC00...0xD7A3).contains(first.value), let consonant = hangulInitial(first) { return key.letter == consonant }
        if hiragana(first) != nil, key.text.hasPrefix(toHiragana(typed)) { return true }
        return title.drop { !$0.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) }
            .range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
    }

    /// The first title from `start` on that starts with `typed`, then from the top.
    public static func title(startingWith typed: String, in titles: [String], from start: Int = 0) -> Int? {
        (Array(titles.indices.dropFirst(start)) + titles.indices.prefix(start)).first { starts(titles[$0], with: typed) }
    }

    /// Whether titles that start with `typed` can still come after `last`, the last
    /// few loaded in title order. A few: a server can file "The Hobbit" under H.
    public static func canFollow(_ last: [String], _ typed: String, descending: Bool) -> Bool {
        let wanted = key(for: typed).rank
        return last.isEmpty || last.contains { title in
            let now = key(for: title).rank
            // Servers have their own places for "#" and kanji.
            if now == 0 || title.unicodeScalars.first(where: CharacterSet.alphanumerics.contains).map(isHan) == true { return true }
            return descending ? now >= wanted : now <= wanted
        }
    }
}
