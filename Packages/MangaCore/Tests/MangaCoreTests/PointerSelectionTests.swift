import XCTest
@testable import MangaCore

final class PointerSelectionTests: XCTestCase {
    /// Three in a row: 0 1 2 / 3 4 5 / 6 7.
    private let grid = [PointerSelection<Int>.Block(ids: Array(0...7), columns: 3)]

    func testClickCommandAndShift() {
        var s = PointerSelection<Int>()
        s.click(1)
        s.extend(to: 4, in: grid)
        XCTAssertEqual(s.selected, [1, 2, 3, 4])
        s.extend(to: 0, in: grid)
        XCTAssertEqual(s.selected, [0, 1], "The run turns around its first item")
        s.toggle(6)
        XCTAssertEqual(s.selected, [0, 1, 6])
        s.toggle(1)
        XCTAssertEqual(s.selected, [0, 6])
        s.click(5)
        XCTAssertEqual(s.selected, [5])
        s.clear()
        s.extend(to: 3, in: grid)
        XCTAssertEqual(s.selected, [3], "Shift with nothing selected is a click")
    }

    func testArrowsMoveByItemAndByRow() {
        var s = PointerSelection<Int>()
        s.move(.down, extending: false, in: grid)
        XCTAssertEqual(s.selected, [0], "The first item, without a click")
        s.move(.previous, extending: false, in: grid)
        XCTAssertEqual(s.selected, [0])
        s.move(.down, extending: false, in: grid)
        s.move(.next, extending: true, in: grid)
        XCTAssertEqual(s.selected, [3, 4])
        s.move(.down, extending: true, in: grid)
        XCTAssertEqual(s.selected, [3, 4, 5, 6, 7])
        s.click(5)
        s.move(.down, extending: false, in: grid)
        XCTAssertEqual(s.selected, [7], "A shorter last row: its last item")
        s.move(.down, extending: false, in: grid)
        XCTAssertEqual(s.selected, [7])
    }

    func testArrowsCrossFromShelfToShelf() {
        let shelves = [PointerSelection<Int>.Block(ids: [0, 1, 2], columns: 3), .init(ids: [], columns: 1),
                       .init(ids: [10, 11], columns: 2)]
        var s = PointerSelection<Int>()
        s.click(2)
        s.move(.down, extending: false, in: shelves)
        XCTAssertEqual(s.lead, 11)
        s.move(.up, extending: false, in: shelves)
        XCTAssertEqual(s.lead, 1)
        s.click(2)
        s.move(.next, extending: false, in: shelves)
        XCTAssertEqual(s.lead, 10)
    }

    func testAnArrowAfterABoxGoesOnFromIt() {
        var s = PointerSelection<Int>()
        s.box([4, 5], adding: [])
        s.move(.next, extending: true, in: grid)
        XCTAssertEqual(s.selected, [4, 5])
        s.box([4, 7], adding: [])
        s.clear()
        s.box([4, 7], adding: [])
        s.move(.previous, extending: false, in: grid)
        XCTAssertEqual(s.selected, [3])
    }

    func testABoxAddsWithCommandAndHiddenItemsGo() {
        var s = PointerSelection<Int>()
        s.click(7)
        s.box([0, 1], adding: s.selected)
        XCTAssertEqual(s.selected, [0, 1, 7])
        s.box([0], adding: [])
        XCTAssertEqual(s.selected, [0])
        s.selectAll(in: grid)
        XCTAssertEqual(s.selected.count, 8)
        s.keep([.init(ids: [2, 3], columns: 3)])
        XCTAssertEqual(s.selected, [2, 3])
        XCTAssertNil(s.anchor)
    }
}
