import XCTest
@testable import MangaCore

final class BookLineLengthTests: XCTestCase {
    func testNarrowColumnsArentJustified() {
        // Letters 8 pt wide: 70 of them are 560 pt, 45 are 360 pt.
        XCTAssertFalse(BookLineLength.isJustified(column: 355, line: 560))
        XCTAssertTrue(BookLineLength.isJustified(column: 361, line: 560))
    }

    func testMarginsStillChangeTheLine() {
        XCTAssertEqual(560 * BookLineLength.share(.narrow), 640, accuracy: 0.01)
        XCTAssertEqual(560 * BookLineLength.share(.normal), 560)
        XCTAssertEqual(560 * BookLineLength.share(.wide), 480, accuracy: 0.01)
    }
}
