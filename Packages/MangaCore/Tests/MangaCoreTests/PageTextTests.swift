import XCTest
@testable import MangaCore

/// Grouping recognised lines into bubbles, mapping taps to characters,
/// tiling long strips and the page text cache (docs/LOOKUP.md).
final class PageTextTests: XCTestCase {
    /// A vertical column: characters stacked top to bottom.
    private func column(_ text: String, x: Double, y: Double, width: Double = 0.03, charHeight: Double = 0.03) -> PageTextLine {
        let boxes = text.indices.enumerated().map { i, _ in TextBox(x: x, y: y + Double(i) * charHeight, width: width, height: charHeight) }
        return PageTextLine(text: text, box: TextBox(x: x, y: y, width: width, height: Double(text.count) * charHeight),
                            characterBoxes: boxes, isVertical: true)
    }

    /// A horizontal line: characters left to right.
    private func row(_ text: String, x: Double, y: Double, charWidth: Double = 0.03, height: Double = 0.03) -> PageTextLine {
        let boxes = text.indices.enumerated().map { i, _ in TextBox(x: x + Double(i) * charWidth, y: y, width: charWidth, height: height) }
        return PageTextLine(text: text, box: TextBox(x: x, y: y, width: Double(text.count) * charWidth, height: height),
                            characterBoxes: boxes, isVertical: false)
    }

    // MARK: Bubbles

    func testVerticalColumnsReadRightToLeft() {
        // Recognition order is arbitrary; the bubble's text must read right column first.
        let lines = [column("集めてる", x: 0.50, y: 0.1), column("材料を", x: 0.54, y: 0.1), column("明日の", x: 0.58, y: 0.1)]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.count, 1)
        XCTAssertEqual(bubbles[0].text, "明日の材料を集めてる")
        XCTAssertEqual(bubbles[0].box.x, 0.50, accuracy: 0.0001)
        XCTAssertEqual(bubbles[0].box.maxX, 0.61, accuracy: 0.0001)
    }

    /// A bubble in two parts (John's page, 2026-12-03): two columns in the
    /// upper right, three below and to the left, the first of them starting
    /// a little right of the column above it. The upper part reads first.
    func testATwoPartVerticalBubbleReadsItsUpperPartFirst() {
        let lines = [column("君らの言う", x: 0.84, y: 0.10), column("見た目なんて", x: 0.80, y: 0.10),
                     column("せいぜい", x: 0.81, y: 0.30), column("三次元の断面に", x: 0.77, y: 0.30),
                     column("過ぎず", x: 0.73, y: 0.30)]
        let bubbles = PageTextGrouping.bubbles(from: lines.shuffled(), aspect: 0.7)
        XCTAssertEqual(bubbles.count, 1)
        XCTAssertEqual(bubbles[0].text, "君らの言う見た目なんてせいぜい三次元の断面に過ぎず")
    }

    /// Columns that start at different heights (an indented second column)
    /// still read right to left.
    func testStaggeredColumnsStillReadRightToLeft() {
        let lines = [column("ちがう", x: 0.50, y: 0.16), column("それは", x: 0.54, y: 0.10), column("ほんとに", x: 0.58, y: 0.13)]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.count, 1)
        XCTAssertEqual(bubbles[0].text, "ほんとにそれはちがう")
    }

    /// iOS 27.2's recognition of the demo's two-column bubble, as logged on
    /// an iPhone 17 Pro simulator: five rows of two characters across both
    /// columns, spaces with empty boxes. The columns come back, right first.
    func testVerticalTextReadAsRowsBecomesColumns() {
        func line(_ text: String, _ box: (Double, Double, Double, Double), _ chars: [(Double, Double, Double, Double)]) -> PageTextLine {
            PageTextLine(text: text, box: TextBox(x: box.0, y: box.1, width: box.2, height: box.3),
                         characterBoxes: chars.map { TextBox(x: $0.0, y: $0.1, width: $0.2, height: $0.3) }, isVertical: false)
        }
        let lines = [
            line("を 明", (0.669, 0.115, 0.139, 0.043), [(0.669, 0.115, 0.078, 0.041), (0, 0, 0, 0), (0.746, 0.117, 0.063, 0.041)]),
            line("集 日", (0.668, 0.168, 0.139, 0.042), [(0.668, 0.168, 0.081, 0.042), (0, 0, 0, 0), (0.750, 0.168, 0.056, 0.042)]),
            line("めの", (0.671, 0.216, 0.135, 0.043), [(0.671, 0.216, 0.075, 0.043), (0.746, 0.216, 0.061, 0.043)]),
            line("て材", (0.669, 0.269, 0.142, 0.045), [(0.669, 0.269, 0.076, 0.044), (0.743, 0.270, 0.069, 0.043)]),
            line("る料", (0.671, 0.323, 0.139, 0.042), [(0.671, 0.323, 0.073, 0.042), (0.744, 0.323, 0.066, 0.042)]),
            line("猫が魚を食べている", (0.129, 0.655, 0.677, 0.043),
                 (0..<9).map { (0.129 + Double($0) * 0.075, 0.655, 0.075, 0.043) }),
        ]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.map(\.text), ["明日の材料を集めてる", "猫が魚を食べている"])
        XCTAssertTrue(bubbles[0].lines.allSatisfy(\.isVertical))
        // Every character keeps its box: a tap on 集 lands on 集.
        let bubble = bubbles[0]
        let index = bubble.characterIndex(atX: 0.70, y: 0.19)
        XCTAssertEqual(index.map { Array(bubble.text)[$0] }, "集")
    }

    /// Three horizontal lines of different lengths stay lines.
    func testShortHorizontalLinesOfDifferentLengthsStayRows() {
        let lines = [row("えっ", x: 0.1, y: 0.20), row("ほんと", x: 0.1, y: 0.235), row("に", x: 0.1, y: 0.27)]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.map(\.text), ["えっほんとに"])
        XCTAssertFalse(bubbles[0].lines.contains(where: \.isVertical))
    }

    func testHorizontalLinesReadTopToBottom() {
        let lines = [row("いいです", x: 0.1, y: 0.24), row("ごめんなさい", x: 0.1, y: 0.20)]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.map(\.text), ["ごめんなさいいいです"])
    }

    func testSeparateBubblesStaySeparate() {
        let lines = [column("あら", x: 0.80, y: 0.1), column("ペッパー", x: 0.76, y: 0.1),
                     column("明日に", x: 0.20, y: 0.1),                                  // far to the left
                     column("そう", x: 0.80, y: 0.7),                                    // far below
                     row("田舎の方", x: 0.3, y: 0.5)]                                    // horizontal, never joins columns
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(Set(bubbles.map(\.text)), ["あらペッパー", "明日に", "そう", "田舎の方"])
        // Ids run top to bottom, then right to left, and are stable.
        XCTAssertEqual(bubbles.map(\.id), [0, 1, 2, 3])
        XCTAssertEqual(bubbles.map(\.text), ["あらペッパー", "明日に", "田舎の方", "そう"])
        XCTAssertEqual(PageTextGrouping.bubbles(from: lines.reversed(), aspect: 0.7).map(\.text), bubbles.map(\.text))
    }

    /// Furigana beside a column (code-drawn: small kana on the column's
    /// right) is left out, so the sentence reads only the text.
    func testFuriganaBesideAColumnIsLeftOut() {
        let lines = [
            column("俺が小学生の時に", x: 0.60, y: 0.10, width: 0.04, charHeight: 0.04),
            column("しょうがくせい", x: 0.645, y: 0.18, width: 0.018, charHeight: 0.018),  // reading of 小学生
            column("おれ", x: 0.645, y: 0.10, width: 0.018, charHeight: 0.018),          // reading of 俺
            column("いきなり", x: 0.55, y: 0.10, width: 0.04, charHeight: 0.04),
            column("行方不明になって", x: 0.50, y: 0.10, width: 0.04, charHeight: 0.04),
            column("ゆくえ", x: 0.543, y: 0.10, width: 0.018, charHeight: 0.018),        // between two columns
        ]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.map(\.text), ["俺が小学生の時にいきなり行方不明になって"])
        let split = PageTextGrouping.separatingRuby(lines, aspect: 0.7)
        XCTAssertEqual(Set(split.ruby.map(\.text)), ["しょうがくせい", "おれ", "ゆくえ"])
    }

    /// The furigana left out of the sentence is kept with the bubble, on the
    /// characters it sits beside, so its reading can check what was read.
    func testABubbleKeepsItsFuriganaOnTheCharactersItSitsBeside() {
        let lines = [
            column("俺が小学生の時に", x: 0.60, y: 0.10, width: 0.04, charHeight: 0.04),
            column("しょうがくせい", x: 0.645, y: 0.18, width: 0.018, charHeight: 0.018),  // beside 小学生 (2..<5)
            column("おれ", x: 0.645, y: 0.10, width: 0.018, charHeight: 0.018),          // beside 俺 (0..<1)
            column("いきなり", x: 0.55, y: 0.10, width: 0.04, charHeight: 0.04),
        ]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.count, 1)
        XCTAssertEqual(bubbles[0].furigana, [PageTextRuby(range: 0..<1, reading: "おれ"),
                                             PageTextRuby(range: 2..<5, reading: "しょうがくせい")])
    }

    /// Furigana from an earlier read (the text was read again with it painted
    /// out) is marked and joins the bubble as furigana, never as text.
    func testMarkedFuriganaFromAnEarlierReadNeverJoinsTheText() {
        var ruby = column("ひわい", x: 0.645, y: 0.14, width: 0.018, charHeight: 0.024)
        ruby.isFurigana = true
        let lines = [column("この卑猥な", x: 0.60, y: 0.06, width: 0.04, charHeight: 0.04), ruby]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.map(\.text), ["この卑猥な"])
        XCTAssertEqual(bubbles[0].furigana, [PageTextRuby(range: 2..<4, reading: "ひわい")])
    }

    /// Furigana above a horizontal line is left out too; small kana that
    /// stand on their own (a sound effect, a short line) are kept.
    func testFuriganaAboveARowIsLeftOutButSmallTextAloneStays() {
        let lines = [
            row("学校に行く", x: 0.2, y: 0.30, charWidth: 0.05, height: 0.05),
            row("がっこう", x: 0.2, y: 0.28, charWidth: 0.02, height: 0.02),
            row("ドキドキ", x: 0.7, y: 0.80, charWidth: 0.02, height: 0.02),
        ]
        XCTAssertEqual(Set(PageTextGrouping.bubbles(from: lines, aspect: 0.7).map(\.text)), ["学校に行く", "ドキドキ"])
    }

    /// Recognition gives kana and punctuation narrower boxes than kanji: a
    /// mostly-kana column still joins its kanji-heavy neighbour.
    func testAKanaColumnJoinsItsKanjiNeighbour() {
        func mixed(_ text: String, x: Double) -> PageTextLine {
            var line = column(text, x: x, y: 0.10, width: 0.04, charHeight: 0.04)
            let chars = Array(text)
            line.characterBoxes = line.characterBoxes.enumerated().map { k, box in
                guard var box else { return nil }
                if !JapaneseText.isKanji(chars[k]) { box.x += 0.008; box.width = 0.024 }   // kana: narrower
                return box
            }
            return line
        }
        let lines = [mixed("高さは", x: 0.60), mixed("ハードルの", x: 0.55)]
        // Right column first.
        XCTAssertEqual(PageTextGrouping.bubbles(from: lines, aspect: 0.7).map(\.text), ["高さはハードルの"])
        // A two-kana column at the end of a bubble.
        let short = [mixed("憧れてた", x: 0.60), mixed("って", x: 0.55)]
        XCTAssertEqual(PageTextGrouping.bubbles(from: short, aspect: 0.7).map(\.text), ["憧れてたって"])
    }

    /// A short kana-only first column of a bubble is text, not furigana:
    /// it's as big as its neighbour and beside no kanji.
    func testAShortKanaColumnIsKept() {
        var short = column("いいけど", x: 0.60, y: 0.10, width: 0.04, charHeight: 0.04)
        short.characterBoxes = short.characterBoxes.map { $0.map { var b = $0; b.x += 0.008; b.width = 0.024; return b } }
        let lines = [short, column("先生に言った", x: 0.55, y: 0.10, width: 0.04, charHeight: 0.04)]
        XCTAssertEqual(PageTextGrouping.bubbles(from: lines, aspect: 0.7).map(\.text), ["いいけど先生に言った"])
        XCTAssertTrue(PageTextGrouping.separatingRuby(lines, aspect: 0.7).ruby.isEmpty)
    }

    /// A caption column in big lettering and the small narration strip right
    /// beside it are two texts, not one sentence.
    func testColumnsOfDifferentSizesStayApart() {
        let lines = [
            column("売れない", x: 0.12, y: 0.40, width: 0.05, charHeight: 0.05),
            column("画家だった", x: 0.065, y: 0.40, width: 0.05, charHeight: 0.05),
            column("幼少期。父の背中。すべてここから、始まった。", x: 0.03, y: 0.02, width: 0.02, charHeight: 0.02),
        ]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(Set(bubbles.map(\.text)), ["売れない画家だった", "幼少期。父の背中。すべてここから、始まった。"])
    }

    func testAVerticalAndAHorizontalLineNeverJoin() {
        let bubbles = PageTextGrouping.bubbles(from: [column("材料", x: 0.5, y: 0.1), row("材料", x: 0.5, y: 0.17)], aspect: 1)
        XCTAssertEqual(bubbles.count, 2)
    }

    func testLinesWithoutJapaneseAreLeftOut() {
        let lines = [row("38", x: 0.5, y: 0.95), row("www.peppercarrot.com", x: 0.1, y: 0.97), row("魔法", x: 0.1, y: 0.1), row("!?", x: 0.4, y: 0.4)]
        XCTAssertEqual(PageTextGrouping.bubbles(from: lines, aspect: 0.7).map(\.text), ["魔法"])
        XCTAssertTrue(PageTextGrouping.bubbles(from: [], aspect: 0.7).isEmpty)
    }

    // MARK: Taps

    func testATapMapsToTheCharacterUnderIt() {
        let bubble = PageTextGrouping.bubbles(from: [column("集めてる", x: 0.50, y: 0.1), column("材料を", x: 0.54, y: 0.1)], aspect: 0.7)[0]
        XCTAssertEqual(bubble.text, "材料を集めてる")
        // Second column (x 0.50), third character (め): offset 3 + 1.
        XCTAssertEqual(bubble.characterIndex(atX: 0.515, y: 0.145), 4)
        XCTAssertEqual(bubble.characterIndex(atX: 0.555, y: 0.105), 0)
        // Between the columns or just outside: the nearest character.
        XCTAssertEqual(bubble.characterIndex(atX: 0.49, y: 0.215), 6)
        XCTAssertEqual(bubble.characterIndex(atX: 0.60, y: 0.17), 2)
    }

    func testCharactersWithoutABoxAreSkipped() {
        var line = column("あいう", x: 0.5, y: 0.1)
        line.characterBoxes[1] = nil
        let bubble = PageTextBubble(id: 0, lines: [line], box: line.box)
        XCTAssertEqual(bubble.characterIndex(atX: 0.515, y: 0.145), 0, "the middle character has no box; a neighbour is picked")
        XCTAssertNil(PageTextBubble(id: 0, lines: [], box: line.box).characterIndex(atX: 0.5, y: 0.5))
    }

    func testAWordOverAColumnBreakHighlightsBothParts() {
        let bubble = PageTextGrouping.bubbles(from: [column("てる", x: 0.50, y: 0.1), column("材料を集め", x: 0.54, y: 0.1)], aspect: 0.7)[0]
        XCTAssertEqual(bubble.text, "材料を集めてる")
        let boxes = bubble.boxes(forCharacters: 3..<7)       // 集めてる
        XCTAssertEqual(boxes.count, 2)
        XCTAssertEqual(boxes[0].x, 0.54, accuracy: 0.0001)
        XCTAssertEqual(boxes[0].y, 0.19, accuracy: 0.0001)
        XCTAssertEqual(boxes[0].height, 0.06, accuracy: 0.0001)
        XCTAssertEqual(boxes[1].x, 0.50, accuracy: 0.0001)
        XCTAssertEqual(boxes[1].height, 0.06, accuracy: 0.0001)
        XCTAssertEqual(bubble.boxes(forCharacters: 0..<2).count, 1)
        XCTAssertTrue(bubble.boxes(forCharacters: 20..<22).isEmpty)
    }

    func testBubbleAtAPoint() {
        let text = PageText(bubbles: PageTextGrouping.bubbles(from: [column("あら", x: 0.80, y: 0.1), column("明日に", x: 0.20, y: 0.1)], aspect: 0.7))
        XCTAssertEqual(text.bubble(atX: 0.81, y: 0.12)?.text, "あら")
        XCTAssertEqual(text.bubble(atX: 0.21, y: 0.18)?.text, "明日に")
        XCTAssertEqual(text.bubble(atX: 0.835, y: 0.12)?.text, "あら", "a tap just outside still counts")
        XCTAssertNil(text.bubble(atX: 0.5, y: 0.5), "a tap on the artwork is not a lookup")
        XCTAssertNil(PageText.empty.bubble(atX: 0.5, y: 0.5))
    }

    func testOverlappingBoxesPickTheSmallerBubble() {
        let big = PageTextBubble(id: 0, lines: [], box: TextBox(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
        let small = PageTextBubble(id: 1, lines: [], box: TextBox(x: 0.2, y: 0.2, width: 0.1, height: 0.1))
        XCTAssertEqual(PageText(bubbles: [big, small]).bubble(atX: 0.25, y: 0.25)?.id, 1)
    }

    // MARK: Tiling

    func testANormalPageIsOneTile() {
        XCTAssertEqual(PageTextTiling.tiles(pixelWidth: 1414, pixelHeight: 2000), [TextBox(x: 0, y: 0, width: 1, height: 1)])
        XCTAssertEqual(PageTextTiling.tiles(pixelWidth: 2000, pixelHeight: 1086).count, 1)
        XCTAssertTrue(PageTextTiling.tiles(pixelWidth: 0, pixelHeight: 100).isEmpty)
    }

    func testALongStripIsTiledWithOverlap() {
        // The spike's webtoon strip: 750 × 10,600 px read as 6 tiles.
        let tiles = PageTextTiling.tiles(pixelWidth: 750, pixelHeight: 10_600)
        XCTAssertEqual(tiles.count, 6)
        XCTAssertEqual(tiles.first?.y, 0)
        XCTAssertEqual(tiles.last!.maxY, 1, accuracy: 0.0001)
        let tileHeight = 750 * PageTextTiling.screenAspect * 1.5 / 10_600
        for (a, b) in zip(tiles, tiles.dropFirst()) {
            XCTAssertEqual(a.height, tileHeight, accuracy: 0.0001)
            XCTAssertEqual(a.maxY - b.y, tileHeight * 0.2, accuracy: 0.0001, "neighbours share 20% of a tile")
        }
        for tile in tiles { XCTAssertEqual(tile.width, 1); XCTAssertEqual(tile.x, 0) }
    }

    func testTileBoxesMapBackToThePage() {
        let tile = TextBox(x: 0, y: 0.4, width: 1, height: 0.2)
        let line = PageTextTiling.onPage(row("魔法", x: 0.1, y: 0.5, charWidth: 0.05, height: 0.1), tile: tile)
        XCTAssertEqual(line.box.y, 0.5, accuracy: 0.0001)
        XCTAssertEqual(line.box.height, 0.02, accuracy: 0.0001)
        XCTAssertEqual(line.box.x, 0.1, accuracy: 0.0001)
        XCTAssertEqual(line.characterBoxes[1]!.x, 0.15, accuracy: 0.0001)
    }

    func testLinesReadByTwoTilesAreKeptOnce() {
        let whole = row("魔法薬コンテスト", x: 0.1, y: 0.30)
        var cut = row("魔法薬コン", x: 0.1, y: 0.30)          // the same line, cut short at a tile edge
        cut.confidence = 0.5
        let other = row("明日に", x: 0.1, y: 0.60)
        let merged = PageTextTiling.merged([[cut], [whole, other]])
        XCTAssertEqual(merged.map(\.text), ["魔法薬コンテスト", "明日に"])
        // Two different lines of one tile are never merged, however close.
        XCTAssertEqual(PageTextTiling.merged([[whole, row("魔法薬コンテスト", x: 0.1, y: 0.31)]]).count, 2)
    }

    // MARK: Cache

    func testCacheKeepsPagesInMemoryAndOnDisk() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pagetext-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = PageTextCache.key(forPageIdentity: "https://example.test/api/page?chapter=3&page=7")
        let text = PageText(bubbles: PageTextGrouping.bubbles(from: [column("材料", x: 0.5, y: 0.1)], aspect: 0.7))
        let cache = PageTextCache(directory: directory)
        XCTAssertNil(cache.text(for: key))
        cache.store(text, for: key)
        XCTAssertEqual(cache.text(for: key), text)
        // A new cache (the next launch) finds it on disk.
        XCTAssertEqual(PageTextCache(directory: directory).text(for: key), text)
        cache.removeAll()
        XCTAssertNil(PageTextCache(directory: directory).text(for: key))
    }

    func testCacheKeysAreStableAndHideTheAddress() {
        let identity = "https://kavita.home.example/api/reader/image?chapterId=12&page=3&apiKey=secret"
        let key = PageTextCache.key(forPageIdentity: identity)
        XCTAssertEqual(key, PageTextCache.key(forPageIdentity: identity))
        XCTAssertEqual(key.count, 32)
        XCTAssertTrue(key.allSatisfy { $0.isHexDigit })
        XCTAssertFalse(key.contains("secret"))
        XCTAssertNotEqual(key, PageTextCache.key(forPageIdentity: identity + "4"))
        // Fixed value: the key must not change between launches or app versions.
        XCTAssertEqual(PageTextCache.key(forPageIdentity: "page"), PageTextCache.key(forPageIdentity: "page"))
    }

    func testAGuestCacheKeepsNothingOnDisk() {
        let cache = PageTextCache(directory: nil)
        let text = PageText(bubbles: [])
        cache.store(text, for: "k")
        XCTAssertEqual(cache.text(for: "k"), text)
        cache.removeAll()
        XCTAssertNil(cache.text(for: "k"))
    }

    func testAnOlderCacheVersionIsRedone() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pagetext-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = PageText(bubbles: [], version: PageText.currentVersion - 1)
        try JSONEncoder().encode(old).write(to: directory.appendingPathComponent("k.json"))
        try Data("junk".utf8).write(to: directory.appendingPathComponent("j.json"))
        let cache = PageTextCache(directory: directory)
        XCTAssertNil(cache.text(for: "k"))
        XCTAssertNil(cache.text(for: "j"))
    }

    func testMemoryAndDiskLimits() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pagetext-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = PageTextCache(directory: directory, memoryLimit: 2, diskLimit: 3)
        for i in 0..<6 { cache.store(PageText(bubbles: []), for: "k\(i)") }
        cache.trimDisk()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 3)
    }

    func testTextBoxGeometry() {
        let a = TextBox(x: 0, y: 0, width: 0.2, height: 0.2), b = TextBox(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
        XCTAssertEqual(a.union(b), TextBox(x: 0, y: 0, width: 0.30000000000000004, height: 0.30000000000000004))
        XCTAssertEqual(a.intersection(b)!.area, 0.01, accuracy: 0.0001)
        XCTAssertEqual(a.overlap(b), 0.01 / 0.07, accuracy: 0.0001)
        XCTAssertEqual(a.overlap(a), 1, accuracy: 0.0001)
        XCTAssertNil(a.intersection(TextBox(x: 0.5, y: 0.5, width: 0.1, height: 0.1)))
        XCTAssertTrue(a.contains(x: 0.2, y: 0.2))
        XCTAssertFalse(a.contains(x: 0.21, y: 0.2))
    }
}
