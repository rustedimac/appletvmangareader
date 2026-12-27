import XCTest
@testable import MangaCore

final class CoverColumnsTests: XCTestCase {
    func testOneColumnAtATimeFromEndToEnd() {
        for width in stride(from: 300.0, through: 2400, by: 7) {
            let columns = CoverColumns(width: width, gap: 16)
            var size = 82.0
            while let bigger = columns.size(from: size, by: -1, in: 82...190) {
                XCTAssertEqual(columns.count(size: bigger), columns.count(size: size) - 1)
                XCTAssertGreaterThan(bigger, size)
                size = bigger
            }
            XCTAssertLessThanOrEqual(columns.count(size: size) - columns.count(size: 190), 0)
            while let smaller = columns.size(from: size, by: 1, in: 82...190) { size = smaller }
            XCTAssertEqual(columns.count(size: size), columns.count(size: 82))
        }
    }
}
