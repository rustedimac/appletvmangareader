import XCTest
@testable import MangaCore

/// Read Aloud's sentences and how one is found again on the page
/// (docs/READ_ALOUD.md).
final class ReadAloudTextTests: XCTestCase {
    /// Splits after ". " the way a sentence tokenizer would, keeping spaces.
    private func split(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for c in text {
            current.append(c)
            if c == "." || c == "。" { out.append(current); current = "" }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    func testSentencesCountPlacesWithoutSpacesAndFindRepeatsAgain() {
        let (sentences, text) = ReadAloudText.sentences(in: ["Oh dear. I shall be\n late. Oh dear.", "—", "吾輩は猫である。名前はまだ無い。"],
                                                         split: split)
        XCTAssertEqual(sentences.map(\.text), ["Oh dear.", "I shall be\n late.", "Oh dear.", "吾輩は猫である。", "名前はまだ無い。"],
                       "the lone dash has nothing to say")
        XCTAssertEqual(text, "Ohdear.Ishallbelate.Ohdear.—吾輩は猫である。名前はまだ無い。")
        XCTAssertEqual(sentences.map(\.start), [0, 7, 20, 28, 36])
        // The second "Oh dear." is the page's second one.
        XCTAssertEqual(ReadAloudText.ordinal(of: sentences[0], in: text), 0)
        XCTAssertEqual(ReadAloudText.ordinal(of: sentences[2], in: text), 1)
        // The page names its first words and which time they appear.
        XCTAssertEqual(ReadAloudText.offset(of: "Ohdear", ordinal: 1, in: text), 20)
        XCTAssertNil(ReadAloudText.offset(of: "Ohdear", ordinal: 2, in: text))
        // A place inside a sentence starts at that sentence.
        XCTAssertEqual(ReadAloudText.index(at: 25, in: sentences), 2)
        XCTAssertEqual(ReadAloudText.index(atFraction: 0, in: sentences, text: text), 0)
        XCTAssertEqual(ReadAloudText.index(atFraction: 1, in: sentences, text: text), 4)
        XCTAssertEqual(ReadAloudText.fraction(of: sentences[4], in: text), 36.0 / Double(text.utf16.count))
    }

    /// The next section with something to read: ones without any are passed.
    func testNextSectionSkipsSectionsWithNothingToRead() async {
        var asked: [Int] = []
        let next = await NextBookSection.find(from: 1, count: 4) { asked.append($0); return $0 == 2 }
        XCTAssertEqual(next, .found)
        XCTAssertEqual(asked, [1, 2])
    }

    func testPastTheLastSectionIsTheEnd() async {
        let blankLast = await NextBookSection.find(from: 1, count: 2) { _ in false }
        XCTAssertEqual(blankLast, .ended, "a last section with no text still ends the chapter")
        let past = await NextBookSection.find(from: 2, count: 2) { _ in true }
        XCTAssertEqual(past, .ended)
    }

    /// A section that didn't load isn't the end, and isn't passed over.
    func testASectionThatDoesNotLoadIsNotTheEnd() async {
        var asked: [Int] = []
        let next = await NextBookSection.find(from: 0, count: 3) { asked.append($0); throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(next, .failed)
        XCTAssertEqual(asked, [0])
    }

    func testACancelledSearchIsNotTheEnd() async {
        let search = Task {
            await NextBookSection.find(from: 0, count: 1) { _ in withUnsafeCurrentTask { $0?.cancel() }; return false }
        }
        let next = await search.value
        XCTAssertEqual(next, .failed)
    }

    /// Outside the app a Blurred book gives neither its titles nor its cover.
    func testABlurredBookIsNotNamedOutsideTheApp() {
        func card(_ level: ContentLevel) -> ReadAloudCard {
            ReadAloudCard(title: "Down the Rabbit-Hole", series: "Alice", level: level)
        }
        for level in [ContentLevel.visible, .offHome] {
            XCTAssertEqual(card(level).title, "Down the Rabbit-Hole")
            XCTAssertEqual(card(level).series, "Alice")
            XCTAssertTrue(card(level).showsCover)
        }
        for level in [ContentLevel.coverBlurred, .blurred, .hidden] {
            XCTAssertEqual(card(level).title, "Read Aloud")
            XCTAssertNil(card(level).series)
            XCTAssertFalse(card(level).showsCover)
        }
    }
}
