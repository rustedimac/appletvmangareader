import Foundation

/// What Read Aloud speaks for one PDF page.
public struct PDFReadAloudPage: Hashable, Sendable {
    /// The page's words as running text, ending with the rest of a sentence
    /// that goes on over the page break.
    public var text: String
    /// Where each UTF-16 unit of `ReadAloudText.compact(text)` sits in the
    /// page's own string.
    public var places: [Int]
    /// The units after those: where they sit in the next page's string.
    public var nextPlaces: [Int]

    /// The characters `range` of the spoken text covers on the page
    /// (`next: false`) or on the one after it.
    public func characters(_ range: Range<Int>, next: Bool = false) -> Range<Int>? {
        let units = next ? nextPlaces : places
        let start = next ? places.count : 0
        let part = range.clamped(to: start..<(start + units.count))
        guard !part.isEmpty else { return nil }
        return units[part.lowerBound - start]..<(units[part.upperBound - 1 - start] + 1)
    }
}

/// Turns the text layer of a PDF into text to speak (docs/READ_ALOUD.md): a
/// PDF only knows printed lines, so lines are joined, words cut by a hyphen
/// made whole, and running headers, footers and page numbers left out.
public enum PDFReadAloudText {
    /// Page `index`, zero-based. `string` gives a page's own string, nil
    /// outside the document; up to three pages either side are asked for.
    public static func page(_ index: Int, string: (Int) -> String?) -> PDFReadAloudPage {
        let own = body(index, string: string)
        let taken = carried(from: body(index - 1, string: string), into: own)
        let next = body(index + 1, string: string)
        let kept = own.dropFirst(taken)
        // A page that is all one long sentence belongs to the page before.
        let rest = kept.isEmpty ? [] : Array(next.prefix(carried(from: own, into: next)))
        var text = String.UnicodeScalarView()
        text.append(contentsOf: kept.map(\.scalar))
        if !rest.isEmpty {
            text.append(contentsOf: joint(Array(kept), rest))
            text.append(contentsOf: rest.map(\.scalar))
        }
        return PDFReadAloudPage(text: String(text).trimmingCharacters(in: .whitespacesAndNewlines),
                                places: places(Array(kept)), nextPlaces: places(rest))
    }

    private static func places(_ units: [Unit]) -> [Int] {
        units.filter { !$0.isSpace }.flatMap { unit in (0..<unit.scalar.utf16.count).map { unit.place + $0 } }
    }

    /// A character and where it starts in the page's string, in UTF-16.
    private struct Unit {
        var scalar: Unicode.Scalar
        var place: Int
        var isSpace: Bool { scalar.properties.isWhitespace || scalar == "\u{FEFF}" }
    }

    // MARK: One page

    private static func body(_ index: Int, string: (Int) -> String?) -> [Unit] {
        guard let page = string(index) else { return [] }
        let lines = lines(of: page)
        let neighbours = [-2, -1, 1, 2].compactMap { string(index + $0) }.map(Self.lines)
        let heads = Set(neighbours.flatMap { $0.prefix(2).map(shape) })
        let feet = Set(neighbours.flatMap { $0.suffix(2).map(shape) })
        var out: [Unit] = []
        for (n, line) in lines.enumerated() {
            let repeats = (n < 2 && heads.contains(shape(line))) || (n >= lines.count - 2 && feet.contains(shape(line)))
            let edge = n < 2 || n >= lines.count - 2
            if edge, isPageNumber(line) || (repeats && !endsSentence(line)) { continue }
            if !out.isEmpty {
                if cutsWord(out, line) {
                    out.removeLast()
                } else {
                    out += joint(out, line).map { Unit(scalar: $0, place: 0) }
                }
            }
            out += line
        }
        return out
    }

    /// The page's lines with words on them, trimmed, without soft hyphens.
    private static func lines(of page: String) -> [[Unit]] {
        var lines: [[Unit]] = [[]]
        var place = 0
        for scalar in page.unicodeScalars {
            let unit = Unit(scalar: scalar, place: place)
            place += scalar.utf16.count
            if CharacterSet.newlines.contains(scalar) {
                lines.append([])
            } else if scalar != "\u{AD}", !(unit.isSpace && lines[lines.count - 1].isEmpty) {
                lines[lines.count - 1].append(unit)
            }
        }
        return lines.compactMap { line in
            line.lastIndex { !$0.isSpace }.map { Array(line[...$0]) }
        }
    }

    /// A line without spaces and digits, so "Chapter 2 · 31" repeats "Chapter 2 · 33".
    private static func shape(_ line: [Unit]) -> String {
        var out = String.UnicodeScalarView()
        out.append(contentsOf: line.filter { !$0.isSpace && $0.scalar.properties.numericType == nil }.map(\.scalar))
        return String(out).lowercased()
    }

    /// "12", "- 12 -", "xii".
    private static func isPageNumber(_ line: [Unit]) -> Bool {
        var text = String.UnicodeScalarView()
        text.append(contentsOf: line.map(\.scalar))
        return String(text).range(of: #"^[-–—|\[(\s]*(\d{1,4}|[ivxlc]+)[-–—|\])\s]*$"#, options: .regularExpression) != nil
    }

    // MARK: Joining

    private static func cutsWord(_ before: [Unit], _ after: [Unit]) -> Bool {
        guard before.count > 1, let last = before.last?.scalar, last == "-" || last == "\u{2010}",
              let first = after.first else { return false }
        return before[before.count - 2].scalar.properties.isAlphabetic && first.scalar.properties.isLowercase
    }

    /// A space between two lines, or nothing where the script has none.
    private static func joint(_ before: [Unit], _ after: [Unit]) -> [Unicode.Scalar] {
        guard let a = before.last?.scalar, let b = after.first?.scalar else { return [] }
        return isUnspaced(a) && isUnspaced(b) ? [] : [" "]
    }

    private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        WordByWord.isCJK(Character(scalar)) || (0x3000...0x303F).contains(scalar.value) || (0xFF00...0xFF60).contains(scalar.value)
    }

    // MARK: Sentences over a page break

    /// How many units of `next` finish the sentence `page` ends in.
    private static func carried(from page: [Unit], into next: [Unit]) -> Int {
        // A page with no full stop at all is a title or a table, and a
        // capital starts something new.
        guard !endsSentence(page), page.indices.contains(where: { isStop(page, $0) }),
              let first = next.first, !first.scalar.properties.isUppercase,
              var end = next.indices.first(where: { isStop(next, $0) }) else { return 0 }
        while end + 1 < next.count, closers.contains(next[end + 1].scalar) { end += 1 }
        while end + 1 < next.count, next[end + 1].isSpace { end += 1 }
        return end + 1
    }

    private static let closers = Set("\"'”’»)]」』）】》〉".unicodeScalars)
    private static let wideStops = Set("。！？｡".unicodeScalars)
    private static let stops = Set(".!?…".unicodeScalars)

    /// A stop ends a sentence; "3.5" and "a.m" don't.
    private static func isStop(_ units: [Unit], _ index: Int) -> Bool {
        if wideStops.contains(units[index].scalar) { return true }
        guard stops.contains(units[index].scalar) else { return false }
        let after = units[(index + 1)...].first { !closers.contains($0.scalar) }
        return after?.isSpace ?? true
    }

    private static func endsSentence(_ units: [Unit]) -> Bool {
        units.lastIndex { !closers.contains($0.scalar) }.map { isStop(units, $0) } ?? false
    }
}
