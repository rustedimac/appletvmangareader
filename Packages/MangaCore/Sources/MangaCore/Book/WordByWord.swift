import Foundation

/// One card Word by Word shows (docs/WORD_BY_WORD.md): a word with the
/// punctuation that follows it, or in Japanese and Chinese a short chunk.
public struct WordCard: Hashable, Sendable {
    public enum Pause: Int, Comparable, Sendable {
        case none, comma, sentence, paragraph
        public static func < (a: Pause, b: Pause) -> Bool { a.rawValue < b.rawValue }
    }

    public var text: String
    /// The character the eye rests on (`WordByWord.focusIndex`).
    public var focus: Int
    /// Letters for timing; a Japanese or Chinese character counts 2.5.
    public var weight: Double
    public var pause: Pause
    /// Where the card starts in its block's text with the spaces left out
    /// (`ReadAloudText.compact`), in UTF-16 units.
    public var offset: Int
    /// No space before it in the text ("well-" / "known", 吾輩は / 猫である).
    public var joinsPrevious: Bool

    public init(text: String, focus: Int, weight: Double, pause: Pause, offset: Int = 0, joinsPrevious: Bool = false) {
        self.text = text
        self.focus = focus
        self.weight = weight
        self.pause = pause
        self.offset = offset
        self.joinsPrevious = joinsPrevious
    }
}

/// Word by Word (speed reading, RSVP): a block of text cut into cards, and
/// how long each one stays up.
public enum WordByWord {
    public static let defaultSpeed = 300
    public static let speeds = Array(stride(from: 100, through: 1000, by: 25))

    /// Cards for one block of text. `words` gives each word's range in it
    /// (`NLTokenizer(unit: .word)` in the app). A word keeps what follows it
    /// up to the next word (", " or "。"), opening quotes and brackets move
    /// on to the next word, and pieces with no space between them in
    /// Japanese or Chinese are joined into chunks (`joins`).
    /// `isHeading`: one sentence, whatever full stops it has.
    public static func cards(in block: String, words: [Range<String.Index>], isHeading: Bool = false) -> [WordCard] {
        var pieces: [String] = []
        var starts: [String.Index] = []
        var glues: [Bool] = []
        // Opening quotes moving on to the next word, from the block's start.
        var carried = words.first.map { block[..<$0.lowerBound].filter(opening.contains) } ?? ""
        for (i, range) in words.enumerated() {
            let end = i + 1 < words.count ? words[i + 1].lowerBound : block.endIndex
            var piece = carried + block[range.lowerBound..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            carried = ""
            // A straight quote opens only after a space ("said, "Stop.").
            while let last = piece.last, piece.count > 1, opening.contains(last),
                  !"\"'".contains(last) || piece.dropLast().last?.isWhitespace == true {
                carried = String(last) + carried
                piece = String(piece.dropLast()).trimmingCharacters(in: .whitespaces)
            }
            let glued = i > 0 && !block[words[i - 1].upperBound..<range.lowerBound].contains(where: \.isWhitespace)
            if glued, let last = pieces.last, joins(last, piece) {
                pieces[pieces.count - 1] = last + piece
            } else {
                pieces.append(piece)
                starts.append(range.lowerBound)
                glues.append(glued)
            }
        }
        var offset = 0
        var from = block.startIndex
        var sentence = 0 // The piece it starts with.
        return pieces.enumerated().compactMap { i, text in
            // Counted on from the piece before: long blocks have thousands.
            offset += ReadAloudText.compact(String(block[from..<starts[i]])).utf16.count
            from = starts[i]
            guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
            var pause = pauseAfter(text)
            if pause == .sentence, i + 1 < pieces.count {
                if isHeading || SentenceEnd.goesOn(pieces[sentence...i].map { $0[...] }, next: pieces[i + 1][...], opensBlock: sentence == 0) {
                    pause = .none
                } else {
                    sentence = i + 1
                }
            }
            if i == pieces.count - 1 { pause = .paragraph }
            return WordCard(text: text, focus: focusIndex(text), weight: weight(text), pause: pause, offset: offset,
                            joinsPrevious: glues[i])
        }
    }

    /// Cards back as the text they were cut from.
    public static func text(of cards: some Sequence<WordCard>) -> String {
        cards.reduce(into: "") { text, card in
            if !text.isEmpty, !card.joinsPrevious { text += " " }
            text += card.text
        }
    }

    /// Whether `next` joins the chunk `current` with no space between: a
    /// chunk ends after punctuation, where Japanese hiragana gives way to
    /// kanji or katakana (吾輩は / 猫である), and at 4 or more characters
    /// otherwise (Chinese). Only between Japanese and Chinese characters.
    static func joins(_ current: String, _ next: String) -> Bool {
        guard let a = current.last(where: { !$0.isPunctuation }), let b = next.first,
              isCJK(a), isCJK(b), pauseAfter(current) == .none else { return false }
        if isHiragana(b) { return true }
        if isHiragana(a) { return false }
        return current.filter(isCJK).count < 4 && current.filter(isCJK).count + next.filter(isCJK).count <= 6
    }

    /// The character to pin: about a third into the word, skipping leading
    /// quotes; the middle of a Japanese or Chinese chunk.
    public static func focusIndex(_ text: String) -> Int {
        let chars = Array(text)
        let start = chars.firstIndex(where: { $0.isLetter || $0.isNumber }) ?? 0
        let letters = chars[start...].prefix { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" || $0 == "-" }.count
        if chars.indices.contains(start), isCJK(chars[start]) { return start + max(0, letters - 1) / 2 }
        let offset = switch letters {
        case ...1: 0
        case 2...5: 1
        case 6...9: 2
        case 10...13: 3
        default: 4
        }
        return min(start + offset, max(0, chars.count - 1))
    }

    static func weight(_ text: String) -> Double {
        text.reduce(0) { $0 + (isCJK($1) ? 2.5 : ($1.isLetter || $1.isNumber ? 1 : 0)) }
    }

    static func pauseAfter(_ text: String) -> WordCard.Pause {
        if text.hasSuffix(".,") { return .comma } // "e.g.," and "etc.," end no sentence
        let tail = text.reversed().prefix { !($0.isLetter || $0.isNumber) }
        if tail.contains(where: { ".!?。！？…".contains($0) }) { return .sentence }
        if tail.contains(where: { ",;:、，；：—".contains($0) }) { return .comma }
        return .none
    }

    /// Seconds a card stays up at `speed` words a minute. `byLength`
    /// (Timing by Word Length) scales it from 0.8x for short words to 2x
    /// for very long ones; punctuation always adds a pause.
    public static func duration(of card: WordCard, speed: Int, byLength: Bool) -> Double {
        let base = 60 / Double(max(1, speed))
        let scale = byLength ? min(2, max(0.8, 0.6 + 0.08 * card.weight)) : 1
        let pause: Double = switch card.pause {
        case .none: 0
        case .comma: 0.5
        case .sentence: 1.2
        case .paragraph: 1.5
        }
        return base * (scale + pause)
    }

    static let opening: Set<Character> = ["「", "『", "（", "(", "“", "‘", "\"", "[", "¿", "¡", "《", "〈", "【"]

    static func isCJK(_ c: Character) -> Bool {
        c.unicodeScalars.contains { s in
            switch s.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x31F0...0x31FF, 0xFF66...0xFF9F: true
            default: false
            }
        }
    }

    static func isHiragana(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { (0x3040...0x309F).contains($0.value) }
    }
}
