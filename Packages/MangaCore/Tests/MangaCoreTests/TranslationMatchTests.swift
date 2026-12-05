import XCTest
@testable import MangaCore

/// The translation layer of "meaning in context" (docs/LOOKUP.md): the sense
/// whose meanings show up in the bubble's English translation leads. Made-up
/// sentences and translations.
final class TranslationMatchTests: XCTestCase {
    private let finder = LookupTestDictionary.finder
    private let dictionary = LookupTestDictionary.dictionary

    private func entry(_ headword: String) -> LookupEntry {
        finder.lookup(headword).first { $0.entry.headword == headword }!.entry
    }

    func testWordsDropNotesAndStem() {
        XCTAssertEqual(TranslationMatch.words("hot (to the touch)"), ["hot"])
        XCTAssertTrue(TranslationMatch.words("It's hotter than yesterday!").contains("hot"))
        XCTAssertEqual(TranslationMatch.stem("tasting"), TranslationMatch.stem("tasted"))
        XCTAssertEqual(TranslationMatch.stem("biggest"), "big")
    }

    func testTheSenseInTheTranslationLeads() {
        // 「このケーキ結構おいしい」 -> "This cake is quite tasty."
        let senses = entry("結構").senses
        XCTAssertEqual(TranslationMatch.pick(senses, translation: "This cake is quite tasty."), [3])
        // 「もう結構です」 -> "That's enough.": "sufficient; enough", not "quite".
        XCTAssertEqual(TranslationMatch.pick(senses, translation: "That's enough."), [1])
    }

    func testNoPickWithoutAMatch() {
        XCTAssertNil(TranslationMatch.pick(entry("結構").senses, translation: "Let's go home."))
    }

    func testCandidateEntriesCompare() {
        // 「今日はあっつい」 -> "It's so hot today": 暑い and 熱い mention hot, 厚い (thick) doesn't.
        let hot = "It's so hot today."
        XCTAssertEqual(TranslationMatch.bestScore(entry("暑い").senses, translation: hot), 1)
        XCTAssertEqual(TranslationMatch.bestScore(entry("厚い").senses, translation: hot), 0)
        XCTAssertEqual(TranslationMatch.bestScore(entry("厚い").senses, translation: "This book is thick."), 1)
    }

    func testTheTranslationChoosesBetweenEntries() {
        // あつい is 暑い, 熱い or 厚い; whichever the dictionary puts first, "hot" never leaves 厚い (thick) on top.
        let candidates = finder.lookup("あつい")
        XCTAssertEqual(Set(candidates.prefix(3).map(\.entry.headword)), ["暑い", "熱い", "厚い"])
        let hot = TranslationMatch.betterCandidate(candidates, translation: "It's so hot today.").map { candidates[$0] } ?? candidates[0]
        XCTAssertNotEqual(hot.entry.headword, "厚い")
        let thick = TranslationMatch.betterCandidate(candidates, translation: "This book is thick.").map { candidates[$0] } ?? candidates[0]
        XCTAssertEqual(thick.entry.headword, "厚い")
        XCTAssertNil(TranslationMatch.betterCandidate(candidates, translation: "Let's go home."), "no match: the order stays")
    }

    func testTheGrammarNarrowsFirst() {
        // 「これは大変だ」 -> "This is serious.": among the な-adjective senses.
        let senses = entry("大変").senses
        let fits = SenseFit.fits(senses, usage: [.noun, .adjNa])
        XCTAssertFalse(fits.contains(0), "the adverb (very) is out")
        XCTAssertEqual(TranslationMatch.pick(senses, translation: "This is serious.", among: fits), [2])
    }

    func testCardUsesTheTranslationThenTheGrammar() {
        let match = finder.lookup("結構").first { $0.entry.headword == "結構" }!
        let byTranslation = LookupCard(match: match, dictionary: dictionary, usage: nil, translation: "This cake is quite tasty.")
        XCTAssertEqual(byTranslation.pick, LookupCard.SensePick(senses: [3], source: .translation))
        let byGrammar = LookupCard(match: match, dictionary: dictionary, usage: .adverb, translation: "Let's go home.")
        XCTAssertEqual(byGrammar.pick, LookupCard.SensePick(senses: [3], source: .grammar))
        XCTAssertNil(LookupCard(match: match, dictionary: dictionary).pick)
    }
}
