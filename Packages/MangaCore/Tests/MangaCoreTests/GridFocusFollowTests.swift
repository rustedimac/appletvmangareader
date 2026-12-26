import XCTest
@testable import MangaCore

final class GridFocusFollowTests: XCTestCase {
    /// 6 columns, 40 posters: rows 0...6, the last row has 4.
    private func target(_ from: Int?, _ to: Int) -> GridFocusFollow.Target? {
        GridFocusFollow.target(from: from, to: to, columns: 6, count: 40)
    }

    func testDownOneRowCentresTheFocusedRow() {
        XCTAssertEqual(target(2, 8), .center(index: 8))
        XCTAssertEqual(target(17, 23), .center(index: 23))
        // From a row's last poster onto the next row's first: one row down.
        XCTAssertEqual(target(11, 12), .center(index: 12))
    }

    func testUpOneRowCentresTheFocusedRow() {
        XCTAssertEqual(target(26, 20), .center(index: 20))
        XCTAssertEqual(target(18, 12), .center(index: 12))
        // Onto the second row: the first row to the top edge.
        XCTAssertEqual(target(15, 9), .top(index: 3))
        // Onto the first row: the system scrolls to it.
        XCTAssertNil(target(8, 2))
    }

    func testAcrossAndJumpsDoNothing() {
        XCTAssertNil(target(8, 9), "Across")
        XCTAssertNil(target(30, 2), "More than one row up: a jump")
        XCTAssertNil(target(2, 20), "More than one row: an A–Z jump or Fast Scroll scrolls itself")
        XCTAssertNil(target(nil, 8), "The first focus in the grid")
    }

    func testNearTheEndBringsTheLastRowToTheBottom() {
        // Row 5 has only row 6 below it: centring would ask past the end.
        XCTAssertEqual(target(26, 32), .bottom(index: 38))
        // The poster below is past the short last row: its last poster.
        XCTAssertEqual(target(29, 35), .bottom(index: 39))
        // The last row has nothing below it.
        XCTAssertNil(target(32, 38))
    }

    func testOutOfRangeDoesNothing() {
        XCTAssertNil(GridFocusFollow.target(from: 0, to: 6, columns: 0, count: 40))
        XCTAssertNil(target(2, 40))
        XCTAssertNil(target(-1, 5))
    }
}
