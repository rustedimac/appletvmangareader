import NaturalLanguage
import XCTest
@testable import MangaCore

final class SentenceEndTests: XCTestCase {
    /// As Read Aloud and One Sentence cut a paragraph.
    private func sentences(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return ReadAloudText.sentences(in: [text]) { _ in
            tokenizer.tokens(for: text.startIndex..<text.endIndex).map { String(text[$0]) }
        }.sentences.map(\.text)
    }

    /// Cut at every full stop, so the test doesn't hang on Apple's tokenizer.
    private func joined(_ pieces: String...) -> [String] { SentenceEnd.joined(pieces) }

    func testShortFormsAndNumbersGoOn() {
        XCTAssertEqual(joined("Mr. ", "Darcy bowed to Mrs. ", "Long."), ["Mr. Darcy bowed to Mrs. Long."])
        XCTAssertEqual(joined("She lived in St. ", "Petersburg."), ["She lived in St. Petersburg."])
        XCTAssertEqual(joined("In St. ", "Petersburg it snowed."), ["In St. Petersburg it snowed."])
        XCTAssertEqual(joined("It was cell No. ", "7."), ["It was cell No. 7."])
        XCTAssertEqual(joined("Chapter II. ", "The Pool of Tears"), ["Chapter II. The Pool of Tears"])
        XCTAssertEqual(joined("IV. ", "The Rabbit"), ["IV. The Rabbit"])
    }

    func testSentencesThatEndThereStayApart() {
        XCTAssertEqual(joined("He asked. ", "No. ", "She left.").count, 3)
        XCTAssertEqual(joined("The answer was No. ", "He left.").count, 2)
        XCTAssertEqual(joined("It was I. ", "He left.").count, 2)
        XCTAssertEqual(joined("That was Henry VIII. ", "He had six wives.").count, 2)
        XCTAssertEqual(joined("It is told in Chapter II. ", "Read it.").count, 2)
        XCTAssertEqual(joined("They met on Main St. ", "It rained.").count, 2)
    }

    func testARealParagraph() {
        XCTAssertEqual(sentences("Mr. Bennet was among the earliest of those who waited on Mr. Bingley. He had always intended to visit him."),
                       ["Mr. Bennet was among the earliest of those who waited on Mr. Bingley.", "He had always intended to visit him."])
    }

    func testAHeadingIsOneSentence() {
        let heading = "Down the Rabbit-Hole. Or: How It Began."
        let read = ReadAloudText.sentences(in: [heading, "One. Two."], headings: [0]) { $0.split(separator: " ").map(String.init) }
        XCTAssertEqual(read.sentences.map(\.text), [heading, "One.", "Two."])
        var words: [Range<String.Index>] = []
        heading.enumerateSubstrings(in: heading.startIndex..., options: .byWords) { _, range, _, _ in words.append(range) }
        XCTAssertEqual(WordByWord.cards(in: heading, words: words, isHeading: true).filter { $0.pause >= .sentence }.count, 1)
        XCTAssertEqual(WordByWord.cards(in: heading, words: words).filter { $0.pause >= .sentence }.count, 2)
    }

    func testOneSentenceKeepsShortFormsTogether() {
        let text = "Mr. Darcy left, e.g., at noon. It was I. No one knew."
        var words: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { _, range, _, _ in words.append(range) }
        XCTAssertEqual(WordByWord.cards(in: text, words: words).filter { $0.pause >= .sentence }.map(\.text), ["noon.", "I.", "knew."])
    }
}
