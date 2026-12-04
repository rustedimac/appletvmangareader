import XCTest
@testable import MangaCore

/// Finding the drawn balloon around lines of text (docs/LOOKUP.md).
final class BalloonFinderTests: XCTestCase {
    /// A white picture with outlines drawn into it.
    private struct Canvas {
        let width: Int, height: Int
        var ink: [Bool]
        init(_ width: Int, _ height: Int) { self.width = width; self.height = height; ink = Array(repeating: false, count: width * height) }
        mutating func dot(_ x: Int, _ y: Int) { if x >= 0, y >= 0, x < width, y < height { ink[y * width + x] = true } }
        /// A rectangle's outline, 2 px thick.
        mutating func outline(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
            for x in x0...x1 { for t in 0..<2 { dot(x, y0 + t); dot(x, y1 - t) } }
            for y in y0...y1 { for t in 0..<2 { dot(x0 + t, y); dot(x1 - t, y) } }
        }
        /// Solid ink, like a column of glyphs.
        mutating func block(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
            for y in y0...y1 { for x in x0...x1 { dot(x, y) } }
        }
        var map: InkMap { InkMap(width: width, height: height, ink: ink) }
        func box(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> TextBox {
            TextBox(x: Double(x0) / Double(width), y: Double(y0) / Double(height),
                    width: Double(x1 - x0) / Double(width), height: Double(y1 - y0) / Double(height))
        }
    }

    func testLinesInOneBalloonShareItAndNeighboursDont() {
        var c = Canvas(200, 200)
        c.outline(10, 10, 90, 150)     // balloon A
        c.outline(110, 10, 190, 150)   // balloon B
        c.block(60, 30, 70, 120); c.block(40, 50, 50, 110)   // two columns in A
        c.block(150, 30, 160, 100)                           // one column in B
        let ids = BalloonFinder.balloons(for: [c.box(60, 30, 70, 120), c.box(40, 50, 50, 110), c.box(150, 30, 160, 100)], in: c.map)
        XCTAssertNotNil(ids[0])
        XCTAssertEqual(ids[0], ids[1])
        XCTAssertNotNil(ids[2])
        XCTAssertNotEqual(ids[0], ids[2])
    }

    func testTwoLobesJoinedByAGapAreOneBalloon() {
        var c = Canvas(200, 220)
        // An upper-right lobe and a lower-left lobe, open to each other.
        c.outline(100, 10, 190, 110)
        c.outline(20, 90, 130, 200)
        // Clear the walls where they cross, so the insides form one shape.
        for y in 90...110 { for x in 100...130 { c.ink[y * c.width + x] = false } }
        c.block(160, 20, 170, 90)      // upper column
        c.block(50, 110, 60, 190)      // lower column
        let ids = BalloonFinder.balloons(for: [c.box(160, 20, 170, 90), c.box(50, 110, 60, 190)], in: c.map)
        XCTAssertNotNil(ids[0])
        XCTAssertEqual(ids[0], ids[1])
    }

    func testTextOutsideAClosedOutlineHasNoBalloon() {
        var c = Canvas(200, 200)
        c.block(60, 30, 70, 120)   // narration straight on the picture
        XCTAssertEqual(BalloonFinder.balloons(for: [c.box(60, 30, 70, 120)], in: c.map), [nil])
    }

    func testAHairlineGapIsClosedByThickening() {
        var c = Canvas(200, 200)
        c.outline(10, 10, 110, 110)
        c.ink[10 * c.width + 60] = false; c.ink[11 * c.width + 60] = false   // a one-pixel gap in the top edge
        c.block(55, 40, 65, 90)
        let box = c.box(55, 40, 65, 90)
        XCTAssertEqual(BalloonFinder.balloons(for: [box], in: c.map), [nil], "the inside leaks out through the gap")
        XCTAssertNotNil(BalloonFinder.balloons(for: [box], in: c.map.thickened())[0])
    }

    func testGreyValuesBecomeInk() {
        let map = InkMap(width: 3, height: 1, gray: [0, 139, 200])
        XCTAssertEqual(map.ink, [true, true, false])
    }

    // MARK: Grouping

    private func column(_ text: String, x: Double, y: Double, balloon: Int?) -> PageTextLine {
        let h = 0.03
        let boxes = text.indices.enumerated().map { i, _ in TextBox(x: x, y: y + Double(i) * h, width: 0.03, height: h) }
        return PageTextLine(text: text, box: TextBox(x: x, y: y, width: 0.03, height: Double(text.count) * h),
                            characterBoxes: boxes, isVertical: true, balloon: balloon)
    }

    /// A column that starts well above the others still joins them when
    /// they share a balloon, and reads first (it is the rightmost).
    func testOneBalloonJoinsColumnsTheirPositionsWouldSplit() {
        let lines = [column("静粛に", x: 0.60, y: 0.02, balloon: 4), column("してください", x: 0.50, y: 0.20, balloon: 4)]
        let bubbles = PageTextGrouping.bubbles(from: lines, aspect: 0.7)
        XCTAssertEqual(bubbles.map(\.text), ["静粛にしてください"])
    }

    /// Small kana left over in a balloon (furigana the ruby check missed)
    /// doesn't join its text.
    func testSmallTextInTheSameBalloonStaysOut() {
        let small = PageTextLine(text: "もどれ", box: TextBox(x: 0.64, y: 0.02, width: 0.012, height: 0.036),
                                 characterBoxes: (0..<3).map { TextBox(x: 0.64, y: 0.02 + Double($0) * 0.012, width: 0.012, height: 0.012) },
                                 isVertical: true, balloon: 4)
        let lines = [column("どう？", x: 0.60, y: 0.02, balloon: 4), small]
        XCTAssertEqual(PageTextGrouping.bubbles(from: lines, aspect: 0.7).map(\.text).sorted(), ["どう？", "もどれ"].sorted())
    }

    /// Side-by-side columns in two different balloons stay apart.
    func testTwoBalloonsNeverJoin() {
        let lines = [column("こんにちは", x: 0.54, y: 0.1, balloon: 1), column("さようなら", x: 0.50, y: 0.1, balloon: 2)]
        XCTAssertEqual(PageTextGrouping.bubbles(from: lines, aspect: 0.7).count, 2)
    }

    /// Without balloons, grouping works from positions as before.
    func testWithoutBalloonsPositionsDecide() {
        let lines = [column("こんにちは", x: 0.54, y: 0.1, balloon: nil), column("さようなら", x: 0.50, y: 0.1, balloon: nil)]
        XCTAssertEqual(PageTextGrouping.bubbles(from: lines, aspect: 0.7).map(\.text), ["こんにちはさようなら"])
    }
}
