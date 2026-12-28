import XCTest
@testable import MangaCore

final class SettingsSearchTests: XCTestCase {
    func testFindsByNameThenByOtherWords() {
        XCTAssertEqual(SettingsSearch.rank("key", name: "Keep Screen On"), nil)
        XCTAssertEqual(SettingsSearch.rank("keep s", name: "Keep Screen On"), 0)
        XCTAssertEqual(SettingsSearch.rank("SCREEN", name: "Keep Screen On"), 1)
        XCTAssertEqual(SettingsSearch.rank("on screen", name: "Keep Screen On"), 1, "in any order")
        XCTAssertEqual(SettingsSearch.rank("dark", name: "Appearance", words: "dark light theme"), 2)
        XCTAssertEqual(SettingsSearch.rank("dark appearance", name: "Appearance", words: "dark light theme"), 2)
        XCTAssertNil(SettingsSearch.rank("creen", name: "Keep Screen On"), "only the start of a word")
        XCTAssertNil(SettingsSearch.rank("dark font", name: "Appearance", words: "dark light theme"), "every word")
        XCTAssertNil(SettingsSearch.rank("  ", name: "Appearance"))
        XCTAssertEqual(SettingsSearch.rank("first line", name: "First-line Indent"), 0)
    }
}
