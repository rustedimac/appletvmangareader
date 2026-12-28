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
    /// `headings`: which blocks are one, whatever full stops it has.
    public static func sentences(in blocks: [String], headings: Set<Int> = [],
                                 split: (String) -> [String]) -> (sentences: [ReadAloudSentence], text: String) {
        var sentences: [ReadAloudSentence] = []
        var text = ""
        var length = 0
        for (i, block) in blocks.enumerated() {
            for piece in headings.contains(i) ? [block] : SentenceEnd.joined(split(block)) {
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

    /// Each block's text as Read Aloud speaks it, by block index; nil for
    /// pictures, rules, audio and video.
    public static func spokenBlocks(_ blocks: [BookBlock]) -> [String?] {
        blocks.map { block in
            switch block {
            case .image, .rule, .media: return nil
            default: return block.plainText
            }
        }
    }

    /// Recorded narration as Read Aloud's sentences: each clip with the
    /// text of the element it reads, placed in the section's compact text
    /// (as `sentences(in:split:)` builds it from `spokenBlocks`). A clip
    /// whose element isn't in the section's text gets empty text (it still
    /// plays; nothing is marked).
    public static func narration(_ overlay: MediaOverlay, in section: BookSection)
        -> [(sentence: ReadAloudSentence, clip: MediaOverlay.Clip)] {
        let spoken = spokenBlocks(section.blocks)
        var starts: [Int] = []
        var length = 0
        for text in spoken {
            starts.append(length)
            length += compact(text ?? "").utf16.count
        }
        var last = 0
        return overlay.clips.map { clip in
            guard let id = clip.textAnchor, let anchor = section.anchors[id], spoken.indices.contains(anchor.block)
            else { return (ReadAloudSentence(text: "", start: last), clip) }
            var pieces: [String] = []
            for b in anchor.block...min(max(anchor.lastBlock, anchor.block), spoken.count - 1) {
                let text = (spoken[b] ?? "") as NSString
                let from = b == anchor.block ? min(anchor.offset, text.length) : 0
                let to = b == anchor.block ? anchor.length.map { min(from + $0, text.length) } ?? text.length : text.length
                pieces.append(text.substring(with: NSRange(location: from, length: to - from)))
            }
            let first = (spoken[anchor.block] ?? "") as NSString
            last = starts[anchor.block] + compact(first.substring(to: min(anchor.offset, first.length))).utf16.count
            let text = pieces.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return (ReadAloudSentence(text: text, start: last), clip)
        }
    }

    private static func find(_ needle: String, in text: String, from: Int) -> Int? {
        let haystack = text as NSString
        guard !needle.isEmpty, from < haystack.length else { return nil }
        #if os(tvOS)
        // Apple TV's page draws small capitals as real capitals.
        let options: NSString.CompareOptions = [.literal, .caseInsensitive]
        #else
        // As the web page's script searches.
        let options: NSString.CompareOptions = .literal
        #endif
        let found = haystack.range(of: needle, options: options, range: NSRange(location: from, length: haystack.length - from))
        return found.location == NSNotFound ? nil : found.location
    }
}

/// The search for a book's next section with something to read (Read Aloud,
/// Word by Word).
public enum NextBookSection: Sendable {
    case found
    /// Past the chapter's last section: nothing is left to read.
    case ended
    /// A section didn't load, or the search was cancelled. Not the end.
    case failed

    /// Goes through the sections from `first` until `read` finds something
    /// to read in one. Runs on the caller's actor, so nothing (a pause)
    /// comes between what `read` keeps and the caller's next line.
    public static func find(from first: Int, count: Int, isolation: isolated (any Actor)? = #isolation,
                            read: (Int) async throws -> Bool) async -> NextBookSection {
        var n = first
        while n < count {
            do {
                if try await read(n) { return .found }
                try Task.checkCancellation()
            } catch { return .failed }
            n += 1
        }
        return .ended
    }
}

/// What Now Playing and the Live Activity say is being read. They show
/// outside the app, so a Blurred book gives no title and no cover there.
public struct ReadAloudCard: Equatable, Sendable {
    /// The chapter, or "Read Aloud".
    public let title: String
    /// Nil when the book isn't named.
    public let series: String?
    public var showsCover: Bool { series != nil }

    public init(title: String, series: String, level: ContentLevel) {
        let isNamed = level < .coverBlurred
        self.title = isNamed ? title : "Read Aloud"
        self.series = isNamed ? series : nil
    }
}
