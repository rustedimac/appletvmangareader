import Foundation

/// A place a search found in a book: the `ordinal`-th match (from 0) in
/// section `section`, with the words around it.
public struct BookSearchHit: Hashable, Sendable, Identifiable {
    public var section: Int
    public var ordinal: Int
    /// UTF-16 offset of the match in the section's text.
    public var offset: Int
    /// The words before the match, the match, and the words after it.
    public var before: String
    public var match: String
    public var after: String

    public var id: String { "\(section).\(ordinal)" }
}

/// Search inside a book. Matching ignores case only (not accents), the
/// same way the page script finds the n-th match again on screen, and
/// matches don't overlap. Picture descriptions aren't searched: they
/// aren't on the page.
public enum BookSearch {
    /// More than this many places is past useful; the list stops there.
    public static let maxHits = 300

    /// A query worth searching: two letters, or one character of a script
    /// without spaces between words (Japanese, Chinese, Korean).
    public static func normalized(_ query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        if q.count >= 2 || q.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) { return q }
        return nil
    }

    /// The text a search reads in a section: every block but pictures.
    public static func text(of section: BookSection) -> String {
        section.blocks.compactMap { block -> String? in
            if case .image = block { return nil }
            return block.plainText
        }.joined(separator: "\n")
    }

    /// Where each element with an `id` starts in `text(of:)`, in UTF-16: the
    /// chapter a hit is in is the last one starting at or before its `offset`.
    public static func anchorOffsets(in section: BookSection) -> [String: Int] {
        var starts: [Int] = [], length = 0
        for block in section.blocks {
            starts.append(length)
            if case .image = block { continue }
            length += block.plainText.utf16.count + 1
        }
        return section.anchors.mapValues { starts.indices.contains($0.block) ? starts[$0.block] + $0.offset : length }
    }

    /// Find Next (`step` 1) and Find Previous (-1), round the book. With none
    /// opened yet: the first from `section` on, or the last before it.
    public static func next(_ step: Int, from opened: BookSearchHit.ID?, in hits: [BookSearchHit], section: Int) -> BookSearchHit? {
        guard !hits.isEmpty else { return nil }
        if let at = hits.firstIndex(where: { $0.id == opened }) { return hits[(at + step + hits.count) % hits.count] }
        return step > 0 ? hits.first { $0.section >= section } ?? hits.first : hits.last { $0.section < section } ?? hits.last
    }

    public static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var from = text.startIndex
        while from < text.endIndex, let r = text.range(of: query, options: .caseInsensitive, range: from..<text.endIndex) {
            out.append(r)
            from = r.upperBound
        }
        return out
    }

    public static func occurrences(of query: String, in text: String) -> Int {
        ranges(of: query, in: text).count
    }

    /// `query` as a pattern for a page's own text, which still has the file's
    /// line breaks and soft hyphens (`text(of:)` doesn't), so the n-th place
    /// on the page is the n-th in the list.
    /// shortcut: a line break in `<pre>` counts as a space here and not in
    /// the list; read those apart if picks after one land a place early.
    public static func pagePattern(for query: String) -> String {
        query.map { $0 == " " ? #"[^\S\u00A0]+"# : NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: #"\u00AD*"#)
    }

    /// Up to `limit` hits in one section's text.
    public static func hits(section: Int, text: String, query: String, limit: Int = maxHits) -> [BookSearchHit] {
        ranges(of: query, in: text).prefix(max(0, limit)).enumerated().map { ordinal, range in
            let words = snippet(text, around: range)
            return BookSearchHit(section: section, ordinal: ordinal, offset: range.lowerBound.utf16Offset(in: text),
                                 before: words.before, match: String(text[range]), after: words.after)
        }
    }

    /// About `radius` characters each side of the match, from its own
    /// paragraph only, with "…" where that was cut. It begins at a whole word,
    /// where there are spaces (not in Japanese or Chinese).
    static func snippet(_ text: String, around range: Range<String.Index>, radius: Int = 40) -> (before: String, after: String) {
        let start = text.index(range.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        var before = text[start..<range.lowerBound], after = text[range.upperBound..<end]
        var cutsBefore = start > text.startIndex, cutsAfter = end < text.endIndex
        if let line = before.lastIndex(where: \.isNewline) { (before, cutsBefore) = (before[before.index(after: line)...], false) }
        if cutsBefore, !text[text.index(before: before.startIndex)].isWhitespace,
           let space = before.prefix(radius / 2).firstIndex(where: \.isWhitespace) { before = before[space...] }
        if let line = after.firstIndex(where: \.isNewline) { (after, cutsAfter) = (after[..<line], false) }
        return ((cutsBefore ? "…" : "") + before.drop(while: \.isWhitespace), after + (cutsAfter ? "…" : ""))
    }
}
