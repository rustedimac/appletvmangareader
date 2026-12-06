import XCTest
@testable import MangaCore

/// The model layer of "meaning in context" (docs/LOOKUP.md): what Apple's
/// on-device model is asked, and how its answer is read. The model itself
/// only runs in `ModelPickBenchmarkTests` on a Mac with Apple Intelligence.
final class ModelPickTests: XCTestCase {
    private let finder = LookupTestDictionary.finder
    private let dictionary = LookupTestDictionary.dictionary

    func testOptionsCoverEveryUndecidedEntry() {
        let c = finder.lookup("あつい")
        let group = LookupCandidates.undecided(c, usage: nil, translation: nil)
        let options = ModelPick.options(c, candidates: group, usage: nil)
        XCTAssertEqual(Set(options.map(\.word)), ["暑い", "熱い", "厚い"])
        XCTAssertLessThanOrEqual(options.count, ModelPick.maxOptions)
        XCTAssertTrue(options.allSatisfy { $0.glosses.count <= 3 })
    }

    func testOptionsFollowTheGrammar() {
        let c = finder.lookup("結構")
        let options = ModelPick.options(c, candidates: [0], usage: .adverb)
        XCTAssertEqual(options.map(\.sense), [3], "only the adverb sense")
    }

    func testPromptNumbersTheMeanings() {
        let c = finder.lookup("あつい")
        let options = ModelPick.options(c, candidates: [0, 1], usage: nil)
        let prompt = ModelPick.prompt(sentence: "今日はあついね", surface: "あつい", options: options)
        XCTAssertTrue(prompt.hasPrefix("Sentence: 今日はあついね\nWord: あつい\nMeanings:\n1. "))
        XCTAssertTrue(prompt.contains("\n2. "))
        XCTAssertEqual(ModelPick.option(answer: 1, in: options), options[0])
        XCTAssertNil(ModelPick.option(answer: 0, in: options))
        XCTAssertNil(ModelPick.option(answer: options.count + 1, in: options))
    }

    func testTheModelPickLeadsTheCard() {
        let match = finder.lookup("結構").first { $0.entry.headword == "結構" }!
        let card = LookupCard(match: match, dictionary: dictionary, usage: .adverb, translation: "Let's go.", modelSense: 3)
        XCTAssertEqual(card.pick, LookupCard.SensePick(senses: [3], source: .model))
        // Even when it's the first sense: the model read the sentence.
        XCTAssertEqual(LookupCard(match: match, dictionary: dictionary, modelSense: 0).pick?.senses, [0])
    }
}
