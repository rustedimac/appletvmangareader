import Foundation

// The text found on a page (docs/LOOKUP.md): lines from the system's text
// recognition, grouped into speech bubbles, with a box per character so a
// tap can be mapped to a word. Everything is in page fractions (0…1 from the
// page's top-left corner), so it holds at any zoom, fit or crop.

public struct TextBox: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var area: Double { max(0, width) * max(0, height) }

    public func contains(x px: Double, y py: Double) -> Bool {
        px >= x && px <= maxX && py >= y && py <= maxY
    }

    public func union(_ other: TextBox) -> TextBox {
        let x0 = min(x, other.x), y0 = min(y, other.y)
        return TextBox(x: x0, y: y0, width: max(maxX, other.maxX) - x0, height: max(maxY, other.maxY) - y0)
    }

    public func intersection(_ other: TextBox) -> TextBox? {
        let x0 = max(x, other.x), y0 = max(y, other.y)
        let x1 = min(maxX, other.maxX), y1 = min(maxY, other.maxY)
        return x1 > x0 && y1 > y0 ? TextBox(x: x0, y: y0, width: x1 - x0, height: y1 - y0) : nil
    }

    /// Shrunk by a fraction of the page on every side (grown, for a negative value).
    public func insetBy(_ d: Double) -> TextBox {
        TextBox(x: x + d, y: y + d, width: width - 2 * d, height: height - 2 * d)
    }

    /// Intersection over union: 1 for the same box, 0 for boxes that don't touch.
    public func overlap(_ other: TextBox) -> Double {
        guard let i = intersection(other) else { return 0 }
        let total = area + other.area - i.area
        return total > 0 ? i.area / total : 0
    }

    /// Squared distance from a point to the box (0 inside it).
    func distanceSquared(x px: Double, y py: Double) -> Double {
        let dx = max(x - px, 0, px - maxX), dy = max(y - py, 0, py - maxY)
        return dx * dx + dy * dy
    }
}

public struct PageTextLine: Codable, Hashable, Sendable {
    public var text: String
    public var box: TextBox
    /// One box per character of `text`; nil where recognition gave none.
    public var characterBoxes: [TextBox?]
    /// Top-to-bottom writing.
    public var isVertical: Bool
    public var confidence: Double
    /// The speech balloon the line sits in (`BalloonFinder`), the same id for
    /// lines of one balloon in one read; nil when none was found.
    public var balloon: Int?
    /// Furigana found by an earlier read of the same picture (the one the
    /// furigana was then painted out of), carried along for its reading.
    public var isFurigana: Bool?

    public init(text: String, box: TextBox, characterBoxes: [TextBox?], isVertical: Bool, confidence: Double = 1,
                balloon: Int? = nil, isFurigana: Bool? = nil) {
        self.text = text; self.box = box; self.characterBoxes = characterBoxes
        self.isVertical = isVertical; self.confidence = confidence; self.balloon = balloon
        self.isFurigana = isFurigana
    }
}

/// Furigana printed beside some of a bubble's characters: the reading the
/// page itself gives them. Kept out of the sentence, but used to check and
/// mend what recognition read (`WordFinder.segment(_:hints:ruby:)`).
public struct PageTextRuby: Codable, Hashable, Sendable {
    /// Character offsets in the bubble's text the reading sits beside.
    public var range: Range<Int>
    /// The furigana, in hiragana.
    public var reading: String

    public init(range: Range<Int>, reading: String) { self.range = range; self.reading = reading }
}

public struct PageTextBubble: Codable, Hashable, Sendable, Identifiable {
    public var id: Int
    /// In reading order: vertical columns right to left, horizontal lines top to bottom.
    public var lines: [PageTextLine]
    public var box: TextBox
    /// The page's furigana for this bubble, in text order (nil in pages read before version 6).
    public var furigana: [PageTextRuby]?

    public init(id: Int, lines: [PageTextLine], box: TextBox, furigana: [PageTextRuby]? = nil) {
        self.id = id; self.lines = lines; self.box = box; self.furigana = furigana
    }

    public var text: String { lines.map(\.text).joined() }

    /// The box of each character of `text`.
    public var characterBoxes: [TextBox?] { lines.flatMap(\.characterBoxes) }

    /// The character under a point, as an offset in `text`: the box that
    /// holds the point, else the nearest character of the bubble.
    public func characterIndex(atX x: Double, y: Double) -> Int? {
        let boxes = characterBoxes
        var best: (index: Int, distance: Double)?
        for (i, box) in boxes.enumerated() {
            guard let box else { continue }
            let d = box.distanceSquared(x: x, y: y)
            if d == 0 { return i }
            if best == nil || d < best!.distance { best = (i, d) }
        }
        return best?.index
    }

    /// One box per line for a range of characters, to highlight a word that
    /// runs over a column break.
    public func boxes(forCharacters range: Range<Int>) -> [TextBox] {
        var out: [TextBox] = []
        var offset = 0
        for line in lines {
            let count = line.characterBoxes.count
            let lower = max(range.lowerBound, offset), upper = min(range.upperBound, offset + count)
            if lower < upper {
                let boxes = line.characterBoxes[(lower - offset)..<(upper - offset)].compactMap { $0 }
                if let first = boxes.first { out.append(boxes.dropFirst().reduce(first) { $0.union($1) }) }
            }
            offset += count
        }
        return out
    }
}

/// Everything recognised on one page.
public struct PageText: Codable, Hashable, Sendable {
    /// Bumped when recognition or grouping changes, so cached pages are redone.
    /// 2: vertical text read as rows is put back into columns
    /// (`PageTextGrouping.columnsFromRows`).
    /// 3: furigana is left out and only lines of a similar size join
    /// (`PageTextGrouping.separatingRuby`).
    /// 4: a vertical bubble in two parts reads its upper part first
    /// (`PageTextGrouping.columnOrder`).
    /// 5: lines in one drawn balloon form one bubble (`BalloonFinder`).
    /// 6: bubbles keep the page's furigana (`PageTextBubble.furigana`).
    /// 7: Korean lines are kept, with their spaces (`isLookUpText`).
    public static let currentVersion = 7

    public var version: Int
    public var bubbles: [PageTextBubble]

    public init(bubbles: [PageTextBubble], version: Int = PageText.currentVersion) {
        self.version = version; self.bubbles = bubbles
    }

    public static let empty = PageText(bubbles: [])

    /// The bubble a tap landed on: the one whose box (grown by `slop`, a
    /// fraction of the page) holds the point; the smallest when boxes overlap.
    public func bubble(atX x: Double, y: Double, slop: Double = 0.008) -> PageTextBubble? {
        bubbles.filter { $0.box.insetBy(-slop).contains(x: x, y: y) }.min { $0.box.area < $1.box.area }
    }
}

public enum PageTextGrouping {
    /// Lines with no Japanese or Korean (page numbers, Latin credits) are left out.
    public static func isLookUpText(_ text: String) -> Bool {
        text.contains { JapaneseText.isJapanese($0) || KoreanText.isHangul($0) }
    }

    /// The size of a line's characters across the line (a column's glyph
    /// width, a row's glyph height), in square-pixel page units. Kana and
    /// punctuation boxes are narrower than kanji, so this is a high
    /// percentile of the character boxes (the full-width characters), never
    /// more than the line's own box.
    static func glyphSize(_ line: PageTextLine, aspect: Double) -> Double {
        let whole = line.isVertical ? line.box.width * aspect : line.box.height
        let sizes = line.characterBoxes.compactMap { $0 }
            .map { line.isVertical ? $0.width * aspect : $0.height }
            .filter { $0 > 0 }
            .sorted()
        guard !sizes.isEmpty else { return whole }
        let across = min(whole, sizes[min(sizes.count - 1, Int(Double(sizes.count) * 0.85))])
        // How far apart the characters sit along the line: kana sit a full
        // em apart however narrow recognition draws them, so a short kana
        // column (って) still measures as big as its kanji neighbour.
        let length = line.isVertical ? line.box.height : line.box.width * aspect
        let pitch = line.text.count >= 2 ? length / Double(line.text.count) : 0
        return max(across, min(pitch, whole * 1.6))
    }

    /// Splits recognised lines into the text and its furigana (ruby): small
    /// kana-only lines set right beside the kanji of a column (on its right)
    /// or of a row (above it), with characters well under the text's size
    /// and shorter than the text. Furigana repeats a reading, so read into
    /// the sentence it garbles it. A short kana line that is part of the
    /// text (いいけど beside a longer column) sits beside no kanji, or is
    /// as big as the text, and stays.
    public static func separatingRuby(_ lines: [PageTextLine], aspect: Double) -> (text: [PageTextLine], ruby: [PageTextLine]) {
        func square(_ b: TextBox) -> TextBox { TextBox(x: b.x * aspect, y: b.y, width: b.width * aspect, height: b.height) }
        let sizes = lines.map { glyphSize($0, aspect: aspect) }
        var isRuby = Array(repeating: false, count: lines.count)
        for (i, line) in lines.enumerated() {
            guard !line.text.isEmpty, line.text.allSatisfy({ JapaneseText.isKana($0) || $0 == "ー" }) else { continue }
            let r = square(line.box)
            isRuby[i] = lines.indices.contains { j in
                let base = lines[j]
                guard j != i, base.isVertical == line.isVertical, sizes[i] < 0.62 * sizes[j] else { return false }
                let b = square(base.box)
                let rLength = line.isVertical ? r.height : r.width
                let bLength = line.isVertical ? b.height : b.width
                guard rLength < 0.9 * bLength else { return false }
                // Furigana is set small along the line too: its characters
                // follow each other at well under the text's pitch.
                let rPitch = rLength / Double(max(1, line.text.count))
                let bPitch = bLength / Double(max(1, base.text.count))
                guard rPitch < 0.75 * bPitch else { return false }
                if line.isVertical {
                    guard r.midX > b.midX, r.x - b.maxX < 0.6 * sizes[j] else { return false }
                } else {
                    guard r.midY < b.midY, b.y - r.maxY < 0.6 * sizes[j] else { return false }
                }
                // Most of it alongside the base's kanji.
                let chars = Array(base.text)
                var alongKanji = 0.0
                for (k, box) in base.characterBoxes.enumerated() {
                    guard k < chars.count, JapaneseText.isKanji(chars[k]), let box else { continue }
                    let c = square(box)
                    alongKanji += line.isVertical ? max(0, min(r.maxY, c.maxY) - max(r.y, c.y))
                                                  : max(0, min(r.maxX, c.maxX) - max(r.x, c.x))
                }
                return alongKanji > 0.5 * rLength
            }
        }
        return (lines.indices.filter { !isRuby[$0] }.map { lines[$0] }, lines.indices.filter { isRuby[$0] }.map { lines[$0] })
    }

    /// Groups lines into bubbles: vertical columns standing side by side, or
    /// horizontal lines stacked, with characters of about the same size (a
    /// caption's big lettering and the small narration beside it stay
    /// apart). Furigana is left out. `aspect` is the page's width over its height.
    public static func bubbles(from lines: [PageTextLine], aspect: Double) -> [PageTextBubble] {
        let known = lines.filter { $0.isFurigana == true }.map(withoutSpaces)
        let read = columnsFromRows(lines.filter { $0.isFurigana != true }.map(withoutSpaces).filter { isLookUpText($0.text) },
                                   aspect: aspect)
        var split = separatingRuby(read, aspect: aspect)
        split.ruby += known
        let lines = split.text
        let sizes = lines.map { glyphSize($0, aspect: aspect) }
        func similar(_ i: Int, _ j: Int) -> Bool {
            min(sizes[i], sizes[j]) >= 0.6 * max(sizes[i], sizes[j])
        }
        let n = lines.count
        var parent = Array(0..<n)
        func find(_ a: Int) -> Int {
            var a = a
            while parent[a] != a { parent[a] = parent[parent[a]]; a = parent[a] }
            return a
        }
        // Compare in a square-pixel space.
        func square(_ b: TextBox) -> TextBox { TextBox(x: b.x * aspect, y: b.y, width: b.width * aspect, height: b.height) }
        for i in 0..<n {
            for j in (i + 1)..<max(i + 1, n) {
                // Lines in one drawn balloon belong together, and lines in
                // two different balloons never do, wherever they sit. The
                // size check still holds: furigana that `separatingRuby`
                // missed is in the balloon too, but much smaller.
                if let one = lines[i].balloon, let two = lines[j].balloon, lines[i].isVertical == lines[j].isVertical {
                    if one == two, similar(i, j) { parent[find(i)] = find(j) }
                    continue
                }
                guard similar(i, j) else { continue }
                let a = square(lines[i].box), b = square(lines[j].box)
                if lines[i].isVertical && lines[j].isVertical {
                    let gap = max(a.x, b.x) - min(a.maxX, b.maxX)
                    let overlap = min(a.maxY, b.maxY) - max(a.y, b.y)
                    if gap < 0.9 * min(a.width, b.width), overlap > -0.3 * min(a.height, b.height) { parent[find(i)] = find(j) }
                } else if !lines[i].isVertical && !lines[j].isVertical {
                    let gap = max(a.y, b.y) - min(a.maxY, b.maxY)
                    let overlap = min(a.maxX, b.maxX) - max(a.x, b.x)
                    if gap < 0.9 * min(a.height, b.height), overlap > 0.2 * min(a.width, b.width) { parent[find(i)] = find(j) }
                }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in 0..<n { groups[find(i), default: []].append(i) }
        let unordered = groups.values.map { group -> (lines: [PageTextLine], box: TextBox) in
            let vertical = group.filter { lines[$0].isVertical }.count * 2 >= group.count
            let sorted = vertical ? columnOrder(group.map { lines[$0] })
                : group.sorted { lines[$0].box.midY < lines[$1].box.midY }.map { lines[$0] }
            return (sorted, sorted.dropFirst().reduce(sorted[0].box) { $0.union($1.box) })
        }
        // Top to bottom, then right to left: stable ids, close to manga reading order.
        let ordered = unordered.sorted {
            abs($0.box.y - $1.box.y) > 0.0001 ? $0.box.y < $1.box.y : $0.box.x > $1.box.x
        }
        return ordered.enumerated().map {
            PageTextBubble(id: $0.offset, lines: $0.element.lines, box: $0.element.box,
                           furigana: furigana(split.ruby, beside: $0.element.lines, aspect: aspect))
        }
    }

    /// Where each furigana line sits in a bubble's text: the characters of
    /// the line it is set beside (on a column's right, above a row) that it
    /// runs alongside for at least a third of their length.
    static func furigana(_ ruby: [PageTextLine], beside lines: [PageTextLine], aspect: Double) -> [PageTextRuby] {
        func square(_ b: TextBox) -> TextBox { TextBox(x: b.x * aspect, y: b.y, width: b.width * aspect, height: b.height) }
        var offsets: [Int] = []
        var position = 0
        for line in lines { offsets.append(position); position += line.characterBoxes.count }
        var out: [PageTextRuby] = []
        for note in ruby {
            let r = square(note.box)
            var best: (line: Int, gap: Double)?
            for (index, line) in lines.enumerated() where line.isVertical == note.isVertical {
                let b = square(line.box)
                let size = glyphSize(line, aspect: aspect)
                let gap = note.isVertical ? r.x - b.maxX : b.y - r.maxY
                let along = note.isVertical ? min(r.maxY, b.maxY) - max(r.y, b.y) : min(r.maxX, b.maxX) - max(r.x, b.x)
                let beside = note.isVertical ? r.midX > b.midX : r.midY < b.midY
                guard beside, gap < 0.6 * size, along > 0 else { continue }
                if best == nil || gap < best!.gap { best = (index, gap) }
            }
            guard let index = best?.line else { continue }
            var characters: [Int] = []
            for (k, box) in lines[index].characterBoxes.enumerated() {
                guard let box else { continue }
                let c = square(box)
                let length = note.isVertical ? c.height : c.width
                let shared = note.isVertical ? min(r.maxY, c.maxY) - max(r.y, c.y) : min(r.maxX, c.maxX) - max(r.x, c.x)
                if length > 0, shared > length / 3 { characters.append(k) }
            }
            guard let first = characters.first, let last = characters.last else { continue }
            let reading = JapaneseText.toHiragana(note.text)
            out.append(PageTextRuby(range: (offsets[index] + first)..<(offsets[index] + last + 1), reading: reading))
        }
        return out.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }
}

extension PageTextGrouping {
    /// A vertical bubble's columns in reading order: right to left, but a
    /// bubble in two parts (columns in an upper part, then more columns
    /// below them) reads the upper part first. Columns that share some
    /// height form a band; bands go top to bottom, each right to left.
    /// Sorting by x alone read 君らの言う / せいぜい / 見た目なんて… when
    /// せいぜい started the lower part a little right of 見た目なんて (John,
    /// 2026-12-03).
    static func columnOrder(_ columns: [PageTextLine]) -> [PageTextLine] {
        let n = columns.count
        var band = Array(0..<n)
        func find(_ a: Int) -> Int {
            var a = a
            while band[a] != a { band[a] = band[band[a]]; a = band[a] }
            return a
        }
        for i in 0..<n {
            for j in (i + 1)..<max(i + 1, n) {
                let a = columns[i].box, b = columns[j].box
                // Share at least a fifth of the shorter column's height.
                if min(a.maxY, b.maxY) - max(a.y, b.y) > 0.2 * min(a.height, b.height) { band[find(i)] = find(j) }
            }
        }
        var bands: [Int: [PageTextLine]] = [:]
        for i in 0..<n { bands[find(i), default: []].append(columns[i]) }
        return bands.values
            .map { $0.sorted { $0.box.midX > $1.box.midX } }
            .sorted { ($0.map(\.box.y).min() ?? 0) < ($1.map(\.box.y).min() ?? 0) }
            .flatMap { $0 }
    }

    /// Drops spaces (recognition puts them between characters that don't
    /// touch, with an empty box) and turns empty boxes into nil.
    static func withoutSpaces(_ line: PageTextLine) -> PageTextLine {
        var text = ""
        var boxes: [TextBox?] = []
        // Korean writes spaces between words: they stay (one each), and the
        // line ends in one, so a bubble's lines don't run into each other.
        let korean = KoreanText.hasHangul(line.text)
        for (i, character) in line.text.enumerated() {
            if character.isWhitespace {
                guard korean, !text.isEmpty, text.last != " " else { continue }
                text.append(" ")
                boxes.append(nil)
                continue
            }
            text.append(character)
            let box = i < line.characterBoxes.count ? line.characterBoxes[i] : nil
            boxes.append(box.flatMap { $0.area > 0 ? $0 : nil })
        }
        if korean, !text.isEmpty, text.last != " " {
            text.append(" ")
            boxes.append(nil)
        }
        var out = line
        out.text = text
        out.characterBoxes = boxes
        return out
    }

    /// Vertical text that recognition read across its columns, as rows.
    /// iOS 27 reads a tight two-column bubble ("明日の材料 / を集めてる") as
    /// five rows of two characters ("を明", "集日", …), each row taking one
    /// character from each column. A stack of at least three such rows, all
    /// equally short (later rows may be shorter: the left column can end
    /// first) and together taller than wide, is rebuilt from its
    /// characters' boxes as one vertical line per column. Lines that aren't
    /// part of such a stack pass through unchanged.
    static func columnsFromRows(_ lines: [PageTextLine], aspect: Double) -> [PageTextLine] {
        let maxRowLength = 3
        let candidates = lines.indices.filter { i in
            let line = lines[i]
            return !line.isVertical && (1...maxRowLength).contains(line.text.count)
                && line.characterBoxes.count == line.text.count && line.characterBoxes.allSatisfy { $0 != nil }
        }
        guard candidates.count >= 3 else { return lines }
        // Stacks: rows top to bottom, each overlapping the one above it
        // sideways and close under it.
        let sorted = candidates.sorted { lines[$0].box.y < lines[$1].box.y }
        var stacks: [[Int]] = []
        for i in sorted {
            let row = lines[i].box
            if let s = stacks.firstIndex(where: { stack in
                let above = lines[stack.last!].box
                let overlap = min(above.maxX, row.maxX) - max(above.x, row.x)
                let gap = row.y - above.maxY
                return overlap > 0.5 * min(above.width, row.width) && gap < 0.5 * min(above.height, row.height)
                    && gap > -0.5 * min(above.height, row.height)
            }) {
                stacks[s].append(i)
            } else {
                stacks.append([i])
            }
        }
        var replaced = Set<Int>()
        var columns: [PageTextLine] = []
        for stack in stacks where stack.count >= 3 {
            let rows = stack.map { lines[$0] }
            // Every row as long as the first, or shorter further down.
            let width = rows[0].text.count
            guard width >= 1, rows.allSatisfy({ $0.text.count <= width }),
                  zip(rows, rows.dropFirst()).allSatisfy({ $0.text.count >= $1.text.count }) else { continue }
            let block = rows.dropFirst().reduce(rows[0].box) { $0.union($1.box) }
            guard block.height > 1.5 * block.width * aspect else { continue }
            // The characters, by column: a new column where the centres
            // jump by more than half a character's width.
            var characters: [(character: Character, box: TextBox, confidence: Double)] = []
            for row in rows {
                for (character, box) in zip(row.text, row.characterBoxes) {
                    if let box { characters.append((character, box, row.confidence)) }
                }
            }
            let charWidths = characters.map(\.box.width).sorted()
            let typical = charWidths[charWidths.count / 2]
            characters.sort { $0.box.midX < $1.box.midX }
            var clusters: [[(character: Character, box: TextBox, confidence: Double)]] = []
            for character in characters {
                if let last = clusters.last?.last, character.box.midX - last.box.midX <= 0.5 * typical {
                    clusters[clusters.count - 1].append(character)
                } else {
                    clusters.append([character])
                }
            }
            guard clusters.count <= width else { continue }
            for cluster in clusters {
                let ordered = cluster.sorted { $0.box.midY < $1.box.midY }
                let box = ordered.dropFirst().reduce(ordered[0].box) { $0.union($1.box) }
                columns.append(PageTextLine(text: String(ordered.map(\.character)), box: box,
                                            characterBoxes: ordered.map { Optional($0.box) }, isVertical: true,
                                            confidence: ordered.map(\.confidence).min() ?? 1,
                                            balloon: Set(rows.map(\.balloon)).count == 1 ? rows[0].balloon : nil))
            }
            replaced.formUnion(stack)
        }
        guard !replaced.isEmpty else { return lines }
        return lines.indices.filter { !replaced.contains($0) }.map { lines[$0] } + columns
    }
}

/// A long vertical-strip page is read in tiles: fed whole, text recognition
/// scales it down and loses the text.
public enum PageTextTiling {
    /// Tiles are this many screens tall.
    public static let tileScreens = 1.5
    /// Neighbouring tiles share this much of a tile.
    public static let overlap = 0.2
    /// A phone screen's height over its width.
    public static let screenAspect = 19.5 / 9.0

    /// Tiles for a page of this pixel size, as page fractions, top to bottom.
    /// One tile (the whole page) unless the page is taller than a tile.
    public static func tiles(pixelWidth: Int, pixelHeight: Int) -> [TextBox] {
        guard pixelWidth > 0, pixelHeight > 0 else { return [] }
        let tileHeight = Double(pixelWidth) * screenAspect * tileScreens
        let height = Double(pixelHeight)
        guard height > tileHeight * 1.1 else { return [TextBox(x: 0, y: 0, width: 1, height: 1)] }
        let step = tileHeight * (1 - overlap)
        var out: [TextBox] = []
        var top = 0.0
        while top < height {
            let h = min(tileHeight, height - top)
            out.append(TextBox(x: 0, y: top / height, width: 1, height: h / height))
            if top + tileHeight >= height { break }
            top += step
        }
        return out
    }

    /// A box inside a tile as a box on the page.
    public static func onPage(_ box: TextBox, tile: TextBox) -> TextBox {
        TextBox(x: tile.x + box.x * tile.width, y: tile.y + box.y * tile.height,
                width: box.width * tile.width, height: box.height * tile.height)
    }

    public static func onPage(_ line: PageTextLine, tile: TextBox) -> PageTextLine {
        var line = line
        line.box = onPage(line.box, tile: tile)
        line.characterBoxes = line.characterBoxes.map { $0.map { onPage($0, tile: tile) } }
        return line
    }

    /// Drops the copies of lines that two overlapping tiles both read: of two
    /// lines over the same spot the longer, then the more confident, stays.
    public static func merged(_ tiles: [[PageTextLine]]) -> [PageTextLine] {
        var kept: [(line: PageTextLine, tile: Int)] = []
        let all = tiles.enumerated().flatMap { tile, lines in lines.map { (line: $0, tile: tile) } }
            .sorted { ($0.line.text.count, $0.line.confidence) > ($1.line.text.count, $1.line.confidence) }
        for candidate in all {
            let duplicate = kept.contains { other in
                guard other.tile != candidate.tile else { return false }
                if other.line.box.overlap(candidate.line.box) > 0.4 { return true }
                // A line cut by a tile edge lies inside the whole line from the next tile.
                guard let shared = other.line.box.intersection(candidate.line.box) else { return false }
                return shared.area > 0.7 * candidate.line.box.area
            }
            if !duplicate { kept.append(candidate) }
        }
        return kept.map(\.line).sorted { $0.box.y != $1.box.y ? $0.box.y < $1.box.y : $0.box.x > $1.box.x }
    }
}

/// Remembers the text of pages already read, so a page is never scanned
/// twice: in memory, and on disk as small JSON files (a cache: it can be
/// deleted at any time and is never backed up or synced). A guest session
/// gets no directory and so keeps nothing on disk.
public final class PageTextCache: @unchecked Sendable {
    private let lock = NSLock()
    private var memory: [String: PageText] = [:]
    private var order: [String] = []
    private let memoryLimit: Int
    private let directory: URL?
    /// Files beyond this many are removed, oldest first.
    private let diskLimit: Int

    public init(directory: URL?, memoryLimit: Int = 200, diskLimit: Int = 3000) {
        self.directory = directory
        self.memoryLimit = memoryLimit
        self.diskLimit = diskLimit
    }

    /// A stable key for a page: where its image comes from. Not secret-bearing
    /// in the file name: the identity is hashed.
    public static func key(forPageIdentity identity: String) -> String {
        // FNV-1a 64-bit, twice with different seeds: stable across launches (Hasher is not).
        func fnv(_ seed: UInt64) -> UInt64 {
            var h = seed
            for byte in identity.utf8 { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
            return h
        }
        return String(format: "%016llx%016llx", fnv(0xcbf29ce484222325), fnv(0x84222325cbf29ce4))
    }

    private func file(_ key: String) -> URL? {
        directory?.appendingPathComponent("\(key).json")
    }

    public func text(for key: String) -> PageText? {
        lock.lock()
        if let hit = memory[key] { lock.unlock(); return hit }
        lock.unlock()
        guard let file = file(key), let data = try? Data(contentsOf: file),
              let text = try? JSONDecoder().decode(PageText.self, from: data),
              text.version == PageText.currentVersion else { return nil }
        remember(text, for: key)
        return text
    }

    public func store(_ text: PageText, for key: String) {
        remember(text, for: key)
        guard let directory, let file = file(key), let data = try? JSONEncoder().encode(text) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    private func remember(_ text: PageText, for key: String) {
        lock.lock(); defer { lock.unlock() }
        if memory[key] == nil { order.append(key) }
        memory[key] = text
        while order.count > memoryLimit { memory[order.removeFirst()] = nil }
    }

    /// Removes the oldest files beyond the limit. Call now and then, off the main thread.
    public func trimDisk() {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]),
              files.count > diskLimit else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 < $1.1 }
        for (file, _) in dated.prefix(files.count - diskLimit) { try? FileManager.default.removeItem(at: file) }
    }

    /// Forgets everything, on disk too.
    public func removeAll() {
        lock.lock(); memory = [:]; order = []; lock.unlock()
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }
}
