import XCTest
@testable import MangaCore

/// Matching what Siri heard to profile names and series titles
/// (docs/SHORTCUTS.md). Titles here are made up.
final class SpokenNameMatcherTests: XCTestCase {
    func testSameNameIgnoringCaseSpacesPunctuationAndWidth() {
        XCTAssertEqual(SpokenNameMatcher.score("lantern chronicles", names: ["Lantern Chronicles!"]), 1)
        XCTAssertEqual(SpokenNameMatcher.score("abc", names: ["ＡＢＣ"]), 1)
        XCTAssertEqual(SpokenNameMatcher.score("cafe", names: ["Café"]), 1)
    }

    func testKatakanaHiraganaAndRomajiMatch() {
        XCTAssertEqual(SpokenNameMatcher.score("らんたん", names: ["ランタン"]), 1)
        XCTAssertEqual(SpokenNameMatcher.score("rantan", names: ["ランタン"]), 1)
    }

    func testKanjiIsNotReadAsChinese() {
        XCTAssertNil(SpokenNameMatcher.romaji(of: "灯台日記"))
        XCTAssertEqual(SpokenNameMatcher.romaji(of: "ランタン"), "rantan")
    }

    func testMisheardAndPartialNamesStillMatch() {
        XCTAssertGreaterThan(SpokenNameMatcher.score("lanter chronicle", names: ["Lantern Chronicles"]), 0.6)
        XCTAssertGreaterThan(SpokenNameMatcher.score("lantern", names: ["Lantern Chronicles"]), 0.6)
        XCTAssertLessThan(SpokenNameMatcher.score("ocean", names: ["Lantern Chronicles"]), 0.6)
    }

    func testOtherNamesCount() {
        XCTAssertEqual(SpokenNameMatcher.score("harbor lights", names: ["港の灯", "Harbor Lights"]), 1)
    }

    func testRankBestFirstThenInputOrder() {
        let items = ["Lantern Chronicles", "Lantern", "Ocean Song", "Lantern"]
        let ranked = SpokenNameMatcher.rank(Array(items.enumerated()), query: "lantern") { [$0.element] }
        XCTAssertEqual(ranked.map(\.offset), [1, 3, 0])
    }

    func testEmptyQueryMatchesNothing() {
        XCTAssertEqual(SpokenNameMatcher.score("  ", names: ["Lantern"]), 0)
    }
}
