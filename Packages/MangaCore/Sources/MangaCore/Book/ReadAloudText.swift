import Foundation

/// One sentence Read Aloud speaks: its text, and where it starts in its
/// section's text with the spaces taken out (`ReadAloudText.compact`), in
/// UTF-16 units.
public struct ReadAloudSentence: Hashable, Sendable {
    public var text: String
    public var start: Int

    public init(text: String, start: Int) {
        self.text = text
        self.start = start
    }
}

/// Read Aloud's text for one section of a book (docs/READ_ALOUD.md).
///
/// The sentences come from the parsed section, so Read Aloud runs without
/// the reader open. To show a sentence on the reader's page, it is found
/// again in the page's own text as "the n-th time this text appears", with
/// spaces taken out on both sides: the book's markup breaks lines and
/// spaces where the parsed text doesn't, and the page holds a little the
/// parsed text leaves out (notes), so counted offsets would drift.
public enum ReadAloudText {
    /// The text with every space and line break taken out, as the page
    /// script compares it (JavaScript's `\s`).
    public static func compact(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        out.append(contentsOf: text.unicodeScalars.filter { !($0.properties.isWhitespace || $0 == "\u{FEFF}") })
        return String(out)
    }

    /// The section's sentences in reading order, and its compact text.
    /// `blocks` are its text blocks (no pictures); `split` cuts one into
    /// sentences. Sentences with nothing to say (a lone dash) are left out.
    public static func sentences(in blocks: [String], split: (String) -> [String]) -> (sentences: [ReadAloudSentence], text: String) {
        var sentences: [ReadAloudSentence] = []
        var text = ""
        var length = 0
        for block in blocks {
            for piece in split(block) {
                let spoken = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                let compact = compact(spoken)
                guard compact.unicodeScalars.contains(where: { $0.properties.isAlphabetic || $0.properties.numericType != nil })
                else {
                    text += compact
                    length += compact.utf16.count
                    continue
                }
                sentences.append(ReadAloudSentence(text: spoken, start: length))
                text += compact
                length += compact.utf16.count
            }
        }
        return (sentences, text)
    }

    /// Which time, counting from 0, the sentence's text appears in the
    /// section's compact text, searched as the page script searches.
    public static func ordinal(of sentence: ReadAloudSentence, in text: String) -> Int {
        let needle = compact(sentence.text)
        var count = 0
        var at = 0
        while let found = find(needle, in: text, from: at), found < sentence.start {
            count += 1
            at = found + needle.utf16.count
        }
        return count
    }

    /// Where the `ordinal`-th `snippet` starts in `text`, if it's there.
    public static func offset(of snippet: String, ordinal: Int, in text: String) -> Int? {
        var at = 0
        var seen = 0
        while let found = find(snippet, in: text, from: at) {
            if seen == ordinal { return found }
            seen += 1
            at = found + snippet.utf16.count
        }
        return nil
    }

    /// The sentence holding compact offset `offset`.
    public static func index(at offset: Int, in sentences: [ReadAloudSentence]) -> Int {
        max(0, (sentences.lastIndex { $0.start <= offset }) ?? 0)
    }

    /// The sentence at `fraction` (0...1) of the section's text, for a
    /// place saved as a share of the section (`BookPosition`).
    public static func index(atFraction fraction: Double, in sentences: [ReadAloudSentence], text: String) -> Int {
        index(at: Int(Double(text.utf16.count) * min(max(fraction, 0), 1)), in: sentences)
    }

    /// How far into the section the sentence starts, 0...1.
    public static func fraction(of sentence: ReadAloudSentence, in text: String) -> Double {
        let length = text.utf16.count
        return length > 0 ? Double(sentence.start) / Double(length) : 0
    }

    private static func find(_ needle: String, in text: String, from: Int) -> Int? {
        let haystack = text as NSString
        guard !needle.isEmpty, from < haystack.length else { return nil }
        let found = haystack.range(of: needle, options: .literal, range: NSRange(location: from, length: haystack.length - from))
        return found.location == NSNotFound ? nil : found.location
    }
}
