import XCTest
@testable import MangaCore

final class ServerRowsTests: XCTestCase {
    func testTheRowAboveAServer() {
        let libraries = [["a", "b"], ["c"], []]
        XCTAssertNil(ServerRows.above(0, libraries: libraries))
        XCTAssertEqual(ServerRows.above(1, libraries: libraries)?.server, 0)
        XCTAssertEqual(ServerRows.above(1, libraries: libraries)?.library, "b")
        XCTAssertEqual(ServerRows.above(2, libraries: libraries)?.server, 1)
        XCTAssertNil(ServerRows.above(2, libraries: libraries)?.library, "one library has no row of its own")
    }
}
