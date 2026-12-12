import XCTest
@testable import MangaCore

final class AppNameTests: XCTestCase {
    func testWrittenNameHasNoSpaceAndTheJapaneseFullStop() {
        XCTAssertEqual(AppName.written, "ato\u{3002}Reader")
        XCTAssertEqual(AppName.mark, "ato\u{3002}")
        XCTAssertFalse(AppName.written.contains(" "))
    }

    func testSpokenSwapsTheWrittenName() {
        XCTAssertEqual(AppName.spoken("Welcome to ato。Reader"), "Welcome to Ato Reader")
        XCTAssertEqual(AppName.spoken("Welcome to ato。"), "Welcome to Ato Reader")
        XCTAssertEqual(AppName.spoken("Library"), "Library")
    }
}
