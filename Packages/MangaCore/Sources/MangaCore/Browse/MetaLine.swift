import Foundation

/// Dot-separated detail lines ("Nagano · Ongoing · 17 of 1242 read") that
/// wrap cleanly: a line breaks only after a " · ", never inside a phrase
/// marked whole, and a dot never starts a line (John, 2026-11-29: "17 of"
/// was left on one line and "1242 read" on the next).
public enum MetaLine {
    public static let noBreakSpace = "\u{00A0}"
    /// What `join` puts between parts.
    public static let separator = noBreakSpace + "· "

    /// The parts joined by " · ", with the dot kept on the end of the part
    /// before it so the next line starts with a part, not a dot.
    public static func join(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: separator)
    }

    /// A phrase that wraps as one word, such as "17 of 1242 read".
    public static func whole(_ phrase: String) -> String {
        phrase.replacingOccurrences(of: " ", with: noBreakSpace)
    }

    /// An existing " · " line (e.g. `SeriesPlacement.line`) made to wrap
    /// only after its dots.
    public static func wrapping(_ line: String) -> String {
        line.replacingOccurrences(of: " · ", with: noBreakSpace + "· ")
    }
}
