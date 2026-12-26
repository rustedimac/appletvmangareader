import Foundation

/// A place a search found in a book: the `ordinal`-th match (from 0) in
/// section `section`, with the words around it.
public struct BookSearchHit: Hashable, Sendable, Identifiable {
    public var section: Int
    public var ordinal: Int
    public var snippet: String

    public init(section: Int, ordinal: Int, snippet: String) {
        self.section = section
        self.ordinal = ordinal
        self.snippet = snippet
    }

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
            BookSearchHit(section: section, ordinal: ordinal, snippet: snippet(text, around: range))
        }
    }

    /// The match with about `radius` characters each side, on one line,
    /// with "…" where it was cut.
    public static func snippet(_ text: String, around range: Range<String.Index>, radius: Int = 40) -> String {
        let start = text.index(range.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        let line = text[start..<end].replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return (start > text.startIndex ? "…" : "") + line + (end < text.endIndex ? "…" : "")
    }
}
