import Foundation

/// How a search query matches a series, and the order results are shown
/// in (John, 2026-11-30: "most matching series title at the top").
///
/// Search looks in titles, authors and genres. Each server client returns
/// its title matches first, then series by a matching author, then series
/// with a matching genre or tag; `rank(_:query:)` then orders the title
/// matches: exact title, title starting with the query, a word in the
/// title starting with it, the query anywhere in the title. Series found
/// only by author or genre follow in the order the client gave (author
/// before genre, each by title).
public enum SearchMatch {
    /// Case, width and accent insensitive form for comparing. Hangul stays
    /// in whole syllables: accent folding splits 한 into its letters
    /// (ᄒ ᅡ ᆫ), so the result is composed again.
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 0 exact title, 1 title starts with the query, 2 a word in the title
    /// starts with it, 3 the query is inside a word; nil when the title
    /// doesn't contain the query.
    public static func titleRank(_ title: String, query: String) -> Int? {
        let t = fold(title), q = fold(query)
        guard !q.isEmpty, let first = t.range(of: q) else { return nil }
        if t == q { return 0 }
        if first.lowerBound == t.startIndex { return 1 }
        var searchStart = t.startIndex
        while let r = t.range(of: q, range: searchStart..<t.endIndex) {
            if r.lowerBound == t.startIndex || !isWordCharacter(t[t.index(before: r.lowerBound)]) { return 2 }
            searchStart = t.index(after: r.lowerBound)
        }
        return 3
    }

    /// Whether the text has the phrase as whole words, as a quoted search
    /// on Google does: "chronicles 1" isn't in "Chronicles 17". Scripts
    /// written without spaces (Japanese, Chinese, Korean endings, Thai: all
    /// from U+0E00 up) have no word edges to check, so there it may start
    /// or end anywhere.
    public static func containsPhrase(_ text: String, _ phrase: String) -> Bool {
        let t = fold(text), p = fold(phrase)
        guard let head = p.first, let tail = p.last else { return false }
        func oneWord(_ a: Character, _ b: Character) -> Bool {
            [a, b].allSatisfy { isWordCharacter($0) && $0.unicodeScalars.first!.value < 0x0E00 }
        }
        var searchStart = t.startIndex
        while let r = t.range(of: p, range: searchStart..<t.endIndex) {
            let startsWord = r.lowerBound == t.startIndex || !oneWord(t[t.index(before: r.lowerBound)], head)
            let endsWord = r.upperBound == t.endIndex || !oneWord(tail, t[r.upperBound])
            if startsWord && endsWord { return true }
            searchStart = t.index(after: r.lowerBound)
        }
        return false
    }

    /// Whether a person's name matches: the query anywhere in it.
    public static func nameMatches(_ name: String, query: String) -> Bool {
        let q = fold(query)
        return !q.isEmpty && fold(name).contains(q)
    }

    /// Whether a genre or tag matches: the whole name, or its start once
    /// the query has three or more characters ("rom" finds Romance). A
    /// shorter fragment would pull in every series of a common genre while
    /// the title is still being typed.
    public static func genreMatches(_ genre: String, query: String) -> Bool {
        let g = fold(genre), q = fold(query)
        guard !q.isEmpty else { return false }
        return g == q || (q.count >= 3 && g.hasPrefix(q))
    }

    /// The order results are shown in (see the type's comment). Stable:
    /// series of the same rank keep the client's order, title matches of
    /// the same rank go by title.
    public static func rank(_ series: [SeriesSummary], query: String) -> [SeriesSummary] {
        let keyed = series.enumerated().map { (index: $0.offset, rank: titleRank($0.element.title, query: query) ?? 4,
                                               item: $0.element) }
        return keyed.sorted { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.rank < 4 {
                let order = a.item.title.localizedStandardCompare(b.item.title)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return a.index < b.index
        }.map(\.item)
    }

    /// `primary` followed by the series of `more` not already in it.
    public static func merge(_ primary: [SeriesSummary], _ more: [SeriesSummary]...) -> [SeriesSummary] {
        var seen = Set(primary.map(\.ref))
        var out = primary
        for list in more {
            for item in list where seen.insert(item.ref).inserted { out.append(item) }
        }
        return out
    }

    private static func isWordCharacter(_ c: Character) -> Bool {
        c.isLetter || c.isNumber
    }
}
