import XCTest
@testable import MangaCore

final class DetailsBesideTests: XCTestCase {
    func testWidthStaysInItsLimitsAndLeavesTheCoversTheirs() {
        XCTAssertEqual(DetailsBeside.width(wanted: 400, page: 1060), 400)
        XCTAssertEqual(DetailsBeside.width(wanted: 100, page: 1060), 280)
        XCTAssertEqual(DetailsBeside.width(wanted: 900, page: 1400), 600)
        XCTAssertEqual(DetailsBeside.width(wanted: 600, page: 1000), 559)
        XCTAssertEqual(DetailsBeside.width(wanted: 600, page: 760), 319)
        XCTAssertEqual(DetailsBeside.width(wanted: 600, page: 0), 280)
    }

    func testCoverGrowsWithTheWidth() {
        XCTAssertEqual([280, 380, 480, 600].map { DetailsBeside.cover(width: $0) }, [96, 123, 150, 150])
    }

    func testDescriptionLeavesTheChaptersSixRows() {
        XCTAssertEqual(DetailsBeside.descriptionLines(height: 600, rows: 3), 26, "the room a short list leaves")
        XCTAssertEqual(DetailsBeside.descriptionLines(height: 504, rows: 11), 6, "six lines over eleven chapters")
        XCTAssertEqual(DetailsBeside.descriptionLines(height: 600, rows: 240), 4)
        XCTAssertEqual([314, 315, 349, 350].map { DetailsBeside.descriptionLines(height: $0) }, [0, 3, 5, 5])
    }
}
