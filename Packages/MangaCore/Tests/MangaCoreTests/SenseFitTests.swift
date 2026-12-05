import XCTest
@testable import MangaCore

/// The grammar layer of "meaning in context" (docs/LOOKUP.md): how a word is
/// used in made-up sentences, and which senses the card puts under "In this
/// sentence". Tokenizer hints are written out so results don't depend on
/// the OS version.
final class SenseFitTests: XCTestCase {
    private let finder = LookupTestDictionary.finder
    private let dictionary = LookupTestDictionary.dictionary

    private func token(_ text: String, _ boundaries: [Int], _ surface: String,
                       file: StaticString = #filePath, line: UInt = #line) -> LookupToken? {
        let tokens = finder.segment(text, hints: TokenizerHints(boundaries: Set(boundaries)))
        let t = tokens.first { $0.surface == surface }
        XCTAssertNotNil(t, "\(surface) in \(tokens.map(\.surface))", file: file, line: line)
        return t
    }

    /// The glosses of the senses picked for the word in the sentence, first gloss each.
    private func picked(_ text: String, _ boundaries: [Int], _ surface: String) -> [String]? {
        guard let t = token(text, boundaries, surface), let match = t.match else { return nil }
        let card = LookupCard(match: match, dictionary: dictionary, usage: t.usage)
        return card.pick.map { $0.senses.map { card.senses[$0].glosses[0] } }
    }

    func testUsageFromTheNextWord() {
        XCTAssertEqual(token("ケーキ結構おいしい", [3, 5, 9], "結構")?.usage, .adverb, "before an adjective with no particle")
        XCTAssertEqual(token("結構な話", [2, 3, 4], "結構")?.usage, .adjNa, "before な")
        XCTAssertEqual(token("大変だ", [2, 3], "大変")?.usage, [.noun, .adjNa], "before the copula")
        XCTAssertEqual(token("結構を", [2, 3], "結構")?.usage, .noun, "before a case particle")
        XCTAssertNil(token("結構", [2], "結構")?.usage, "nothing after it: can't tell")
    }

    func testUsageFromHowTheWordIsBuilt() {
        XCTAssertEqual(token("勉強しなければ", [7], "勉強しなければ")?.usage, .suru)
        XCTAssertEqual(token("早く", [2], "早く")?.usage, .adverb)
        XCTAssertEqual(token("疲れた", [3], "疲れた")?.usage, .verb)
    }

    func testAdverbSenseIsPickedBeforeAnAdjective() {
        // 「このケーキ結構おいしい」: 結構 means "quite" here, not "splendid".
        XCTAssertEqual(picked("ケーキ結構おいしい", [3, 5, 9], "結構"), ["rather"])
    }

    func testNaAdjectiveSensesArePickedBeforeTheCopula() {
        // 「これは大変だ」: not the adverb "very" that JMdict lists first.
        let senses = picked("大変だ", [2, 3], "大変")
        XCTAssertEqual(senses?.first, "immense")
        XCTAssertFalse(senses?.contains("very") ?? true)
    }

    func testNoPickWhenTheFirstSenseAlreadyFits() {
        // 「結構な話」: the first sense (splendid) is a な-adjective already.
        XCTAssertNil(picked("結構な話", [2, 3, 4], "結構"))
        // 「大変おいしい」: the first sense is the adverb.
        XCTAssertNil(picked("大変おいしい", [2, 6], "大変"))
    }

    func testEntryThatFitsComesFirst() {
        // 「大分疲れた」: before a verb 大分 is だいぶ (adverb), never the place name おおいた.
        let t = token("大分疲れた", [2, 5], "大分")
        XCTAssertEqual(t?.match?.entry.readings.first?.text, "だいぶ")
        // The noun before a particle: the place name fits, the adverb doesn't.
        let place = token("大分へ", [2, 3], "大分")
        XCTAssertEqual(place?.match?.entry.readings.first?.text, "おおいた")
        XCTAssertEqual(place?.surfaceReading, "おおいた")
    }

    func testSenseClasses() {
        XCTAssertEqual(SenseFit.usages(of: LookupSense(partsOfSpeech: ["adv", "adv-to"], glosses: ["x"])), .adverb)
        XCTAssertEqual(SenseFit.usages(of: LookupSense(partsOfSpeech: ["n", "vs", "vt"], glosses: ["x"])), [.noun, .suru])
        XCTAssertEqual(SenseFit.usages(of: LookupSense(partsOfSpeech: ["v5k", "vi"], glosses: ["x"])), .verb)
        XCTAssertEqual(SenseFit.usages(of: LookupSense(partsOfSpeech: ["exp"], glosses: ["x"])), [], "an expression says nothing")
        // Senses with no tags (meanings in another language often have none) are never set apart.
        let untagged = [LookupSense(partsOfSpeech: [], glosses: ["a"]), LookupSense(partsOfSpeech: [], glosses: ["b"])]
        XCTAssertNil(SenseFit.fittingSenses(untagged, usage: .adverb))
    }
}

final class LookupCandidatesTests: XCTestCase {
    private let finder = LookupTestDictionary.finder

    private func names(_ candidates: [WordMatch], _ group: [Int]) -> Set<String> { Set(group.map { candidates[$0].entry.headword }) }

    func testSameSoundingWordsAreAllShown() {
        // 「あっつい」 alone: 暑い, 熱い and 厚い are equally likely.
        let c = finder.lookup("あつい")
        XCTAssertEqual(names(c, LookupCandidates.undecided(c, usage: nil, translation: nil)), ["暑い", "熱い", "厚い"])
    }

    func testTheTranslationNarrowsTheGroup() {
        let c = finder.lookup("あつい")
        // "hot": weather or touch, not thick.
        XCTAssertEqual(names(c, LookupCandidates.undecided(c, usage: nil, translation: "It's so hot today.")), ["暑い", "熱い"])
        // "thick": only one is left, so nothing to list.
        XCTAssertEqual(LookupCandidates.undecided(c, usage: nil, translation: "This book is thick."), [])
        // A translation that matches none keeps all three.
        XCTAssertEqual(LookupCandidates.undecided(c, usage: nil, translation: "Let's go home.").count, 3)
    }

    func testAWordThatStandsAloneListsNothing() {
        XCTAssertEqual(LookupCandidates.undecided(finder.lookup("食べる"), usage: nil, translation: nil), [])
        // 分かる (common) and 分かつ read differently: never listed together.
        XCTAssertEqual(LookupCandidates.undecided(finder.lookup("分かって"), usage: nil, translation: nil), [])
    }
}
