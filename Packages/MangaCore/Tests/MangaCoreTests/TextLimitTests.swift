import XCTest
@testable import MangaCore

final class TextLimitTests: XCTestCase {
    func testLimits() {
        XCTAssertEqual(TextLimit.serverName.max, 32)
        XCTAssertEqual(TextLimit.profileName.max, 20)
        XCTAssertEqual(TextLimit.search.max, 100)
        XCTAssertEqual(TextLimit.username.max, 254)
        XCTAssertEqual(TextLimit.password.max, 256)
        // A Kavita OPDS URL can be pasted into the API key field.
        XCTAssertEqual(TextLimit.apiKey.max, TextLimit.address.max)
        // Layer names are cut to the same length when saved.
        XCTAssertEqual(TextLimit.layerName.max, AnnotationLayer.nameLimit)
        XCTAssertTrue(TextLimit.layerName.showsCounter)
    }

    func testTypingUnderTheLimitIsNeverRewritten() {
        let limit = TextLimit.serverName
        XCTAssertNil(limit.clamped(old: "", new: "Home Kavita"))
        XCTAssertNil(limit.clamped(old: "Home Kavita", new: "Home Kavit"))
        XCTAssertNil(limit.clamped(old: "", new: String(repeating: "a", count: 32)))
    }

    func testTypingOrPastingPastTheLimitIsCutBack() {
        let limit = TextLimit.serverName
        let full = String(repeating: "a", count: 32)
        XCTAssertEqual(limit.clamped(old: full, new: full + "b"), full)
        let pasted = String(repeating: "Lantern Harbor ", count: 3)
        XCTAssertEqual(limit.clamped(old: "", new: pasted), String(pasted.prefix(32)))
    }

    func testOlderLongValuesCanBeShortenedButNotGrow() {
        let limit = TextLimit.profileName
        let old = String(repeating: "x", count: 30)
        // Deleting a character from a 30-character name saved before limits.
        XCTAssertNil(limit.clamped(old: old, new: String(old.dropLast())))
        // Adding one keeps it as it was rather than chopping it to 20.
        XCTAssertEqual(limit.clamped(old: old, new: old + "y"), old)
    }

    func testCountsWhatPeopleSee() {
        let limit = TextLimit.profileName
        let emoji = String(repeating: "👨‍👩‍👧", count: 20)
        XCTAssertNil(limit.clamped(old: "", new: emoji))
        XCTAssertEqual(limit.clamped(old: emoji, new: emoji + "é"), emoji)
    }

    func testCounterOnlyNearTheLimitAndOnlyForNames() {
        XCTAssertNil(TextLimit.serverName.counter(for: String(repeating: "a", count: 23)))
        XCTAssertEqual(TextLimit.serverName.counter(for: String(repeating: "a", count: 24)), "24/32")
        XCTAssertEqual(TextLimit.profileName.counter(for: String(repeating: "a", count: 15)), "15/20")
        XCTAssertNil(TextLimit.address.counter(for: String(repeating: "a", count: 2048)))
    }
}
