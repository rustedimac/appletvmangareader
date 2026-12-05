import Foundation

// Hold then drag (John, 2026-12-04, docs/LOOKUP.md "Hold then drag"): a hold
// on text opens Look Up on the word under the finger; keep the finger down
// and drag, and the selection runs from the held word to the character
// under the finger. When the dictionary knows that whole run as one entry
// (a compound the segmenter split, a set phrase), the card shows it;
// otherwise the card follows the word under the finger.

public enum LookupDrag {
    /// The characters from the held word to the one under the finger,
    /// either way: the held word always stays inside.
    public static func range(anchor: Range<Int>, to index: Int) -> Range<Int> {
        min(anchor.lowerBound, index)..<max(anchor.upperBound, index + 1)
    }

    /// The longest run a drag looks up whole. Longer runs are sentences,
    /// not entries, so the card follows the finger instead.
    public static let maxRun = 24

    /// What a drag shows on the card.
    public enum Target: Equatable, Sendable {
        /// A word the bubble's segmentation already has (an index into its tokens).
        case token(Int)
        /// A run the dictionary knows whole that isn't one of the tokens.
        case run(LookupToken)
    }

    /// The card for a drag over `range` of a bubble whose finger is on
    /// character `finger`: the run whole when it's a token or a dictionary
    /// entry, else the word under the finger (or the nearest word).
    public static func target(range: Range<Int>, finger: Int, text: String, tokens: [LookupToken],
                              finder: WordFinder) -> Target? {
        if let index = tokens.firstIndex(where: { $0.range == range && $0.isWord }) { return .token(index) }
        if let run = finder.word(spanning: range, in: text) { return .run(run) }
        if let exact = tokens.firstIndex(where: { $0.range.contains(finger) && $0.isWord }) { return .token(exact) }
        let words = tokens.indices.filter { tokens[$0].isWord }
        return words.min { distance(tokens[$0].range, finger) < distance(tokens[$1].range, finger) }.map(Target.token)
    }

    static func distance(_ range: Range<Int>, _ index: Int) -> Int {
        index < range.lowerBound ? range.lowerBound - index : max(0, index - range.upperBound + 1)
    }
}

extension WordFinder {
    /// A run of a bubble's characters as one dictionary word, when the
    /// dictionary has the whole run (inflected forms count): ご機嫌様, not
    /// ご機嫌 + 様. Nil for one character, punctuation, spaces, runs longer
    /// than `LookupDrag.maxRun`, or text the dictionary doesn't know whole.
    public func word(spanning range: Range<Int>, in text: String) -> LookupToken? {
        let chars = Array(text)
        guard range.lowerBound >= 0, range.upperBound <= chars.count,
              range.count >= 2, range.count <= LookupDrag.maxRun else { return nil }
        let run = chars[range]
        guard run.allSatisfy({ JapaneseText.isJapanese($0) || $0.isLetter || $0.isNumber }),
              run.contains(where: JapaneseText.isJapanese) else { return nil }
        let surface = String(run)
        let matches = lookup(surface).map { m -> WordMatch in var m = m; m.surface = surface; return m }
        guard let top = matches.first else { return nil }
        return LookupToken(range: range, surface: surface, match: top,
                           alternatives: Array(matches.dropFirst().prefix(4)),
                           surfaceReading: Self.surfaceReading(surface: surface, lemma: top.lemma, lemmaReading: top.reading))
    }
}
