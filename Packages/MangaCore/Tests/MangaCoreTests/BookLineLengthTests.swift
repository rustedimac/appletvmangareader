import XCTest
@testable import MangaCore

final class BookLineLengthTests: XCTestCase {
    func testNarrowColumnsArentJustified() {
        // Letters 8 pt wide: 70 of them are 560 pt, 45 are 360 pt.
        XCTAssertEqual(BookLineLength.shortest(line: 560), 360)
        XCTAssertFalse(BookLineLength.isJustified(column: 355, line: 560, script: .latin))
        XCTAssertTrue(BookLineLength.isJustified(column: 361, line: 560, script: .latin))
        XCTAssertFalse(BookLineLength.isJustified(column: 355, line: 680, script: .korean))
        XCTAssertTrue(BookLineLength.isJustified(column: 200, line: 680, script: .japanese))
    }

    func testMarginsStillChangeTheLine() {
        XCTAssertEqual(560 * BookLineLength.share(.narrow), 640, accuracy: 0.01)
        XCTAssertEqual(560 * BookLineLength.share(.normal), 560)
        XCTAssertEqual(560 * BookLineLength.share(.wide), 480, accuracy: 0.01)
    }
}
