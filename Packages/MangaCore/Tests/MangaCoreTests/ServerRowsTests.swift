import XCTest
@testable import MangaCore

final class ServerRowsTests: XCTestCase {
    func testTheLibraryAServerOpensOn() {
        XCTAssertEqual(ServerRows.opened(["a", "b"], last: "b", isPageOpen: false), "b")
        XCTAssertEqual(ServerRows.opened(["a", "b"], last: "gone", isPageOpen: false), "a")
        XCTAssertNil(ServerRows.opened(["a", "b"], last: "b", isPageOpen: true), "it would close the page")
        XCTAssertNil(ServerRows.opened(["a"], last: "a", isPageOpen: false))
    }

    func testTheRowAboveAServer() {
        let rows = [["a", "b"], []]
        XCTAssertNil(ServerRows.above(0, rows: rows))
        XCTAssertEqual(ServerRows.above(1, rows: rows)?.server, 0)
        XCTAssertEqual(ServerRows.above(1, rows: rows)?.row, "b")
        XCTAssertEqual(ServerRows.above(2, rows: rows)?.server, 1)
        XCTAssertNil(ServerRows.above(2, rows: rows)?.row, "nothing under it")
    }
}
