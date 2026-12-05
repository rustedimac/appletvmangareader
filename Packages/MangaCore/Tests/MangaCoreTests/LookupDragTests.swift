import XCTest
@testable import MangaCore

/// Hold then drag in Look Up (docs/LOOKUP.md "Hold then drag"): the run
/// from the held word to the finger, and what the card shows for it.
final class LookupDragTests: XCTestCase {
    private let finder = LookupTestDictionary.finder

    func testTheRunKeepsTheHeldWordAndReachesTheFinger() {
        XCTAssertEqual(LookupDrag.range(anchor: 2..<4, to: 6), 2..<7, "dragged forward")
        XCTAssertEqual(LookupDrag.range(anchor: 2..<4, to: 0), 0..<4, "dragged back")
        XCTAssertEqual(LookupDrag.range(anchor: 2..<4, to: 3), 2..<4, "still on the held word")
    }

    func testARunTheDictionaryKnowsWholeIsOneWord() {
        let word = finder.word(spanning: 0..<4, in: "ご機嫌様です")
        XCTAssertEqual(word?.surface, "ご機嫌様")
        XCTAssertEqual(word?.match?.lemma, "ご機嫌様")
        XCTAssertEqual(word?.range, 0..<4)
        XCTAssertEqual(finder.word(spanning: 0..<3, in: "ご機嫌様です")?.match?.lemma, "ご機嫌")
    }

    func testRunsThatAreNoWordAreNil() {
        XCTAssertNil(finder.word(spanning: 0..<1, in: "猫が"), "one character is the token's job")
        XCTAssertNil(finder.word(spanning: 0..<3, in: "ご機、嫌"), "punctuation inside")
        XCTAssertNil(finder.word(spanning: 0..<5, in: "ご機嫌様です"), "not one entry")
        XCTAssertNil(finder.word(spanning: 3..<9, in: "ご機嫌"), "outside the text")
        XCTAssertNil(finder.word(spanning: 0..<2, in: "ab"), "no Japanese")
    }

    func testTheCardTakesTheWholeRunElseFollowsTheFinger() throws {
        let text = "ご機嫌様です"
        // The words as a splitter that cut the compound would give them
        // (the segmenter itself keeps ご機嫌様 whole).
        let tokens = [try XCTUnwrap(finder.word(spanning: 0..<3, in: text)),
                      LookupToken(range: 3..<4, surface: "様", match: nil, alternatives: [], surfaceReading: nil),
                      try XCTUnwrap(finder.word(spanning: 4..<6, in: text))]
        let ki = 0, desu = 2
        // Held on ご機嫌 and back on it: the token itself.
        XCTAssertEqual(LookupDrag.target(range: tokens[ki].range, finger: 1, text: text, tokens: tokens, finder: finder), .token(ki))
        // Dragged on to 様: the dictionary has ご機嫌様 whole.
        guard case .run(let run)? = LookupDrag.target(range: 0..<4, finger: 3, text: text, tokens: tokens, finder: finder) else {
            return XCTFail("ご機嫌様 wasn't one word")
        }
        XCTAssertEqual(run.match?.lemma, "ご機嫌様")
        // On to です: no entry for the run, so the card follows the finger.
        XCTAssertEqual(LookupDrag.target(range: 0..<6, finger: 5, text: text, tokens: tokens, finder: finder), .token(desu))
    }
}
