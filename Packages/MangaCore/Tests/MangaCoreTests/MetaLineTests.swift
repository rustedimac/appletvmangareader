import XCTest
@testable import MangaCore

final class MetaLineTests: XCTestCase {
    let nbsp = "\u{00A0}"

    func testDotsStayWithThePartBefore() {
        XCTAssertEqual(MetaLine.join(["Nagano", "Ongoing", ""]), "Nagano\(nbsp)· Ongoing")
        XCTAssertEqual(MetaLine.join([]), "")
    }

    func testWholePhraseHasNoBreakableSpaces() {
        let read = MetaLine.whole("17 of 1242 read")
        XCTAssertFalse(read.contains(" "))
        XCTAssertEqual(read.replacingOccurrences(of: nbsp, with: " "), "17 of 1242 read")
    }

    func testWrappingKeepsTheTextButMovesBreaksAfterDots() {
        let line = MetaLine.wrapping("suwayomi.test · EN · from Example Source")
        XCTAssertEqual(line, "suwayomi.test\(nbsp)· EN\(nbsp)· from Example Source")
        XCTAssertEqual(line.replacingOccurrences(of: nbsp, with: " "), "suwayomi.test · EN · from Example Source")
    }
}
