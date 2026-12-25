import XCTest
@testable import MangaCore

final class WordByWordTests: XCTestCase {
    /// Ranges of the given pieces, in order, as a word tokenizer returns them.
    private func ranges(_ pieces: [String], in text: String) -> [Range<String.Index>] {
        var from = text.startIndex
        return pieces.map { piece in
            let r = text.range(of: piece, range: from..<text.endIndex)!
            from = r.upperBound
            return r
        }
    }

    func testWordsKeepTheirPunctuationAndQuotesMoveOn() {
        let text = "He said, \"Stop.\" Then left"
        let cards = WordByWord.cards(in: text, words: ranges(["He", "said", "Stop", "Then", "left"], in: text))
        XCTAssertEqual(cards.map(\.text), ["He", "said,", "\"Stop.\"", "Then", "left"])
        XCTAssertEqual(cards.map(\.pause), [.none, .comma, .sentence, .none, .paragraph])
        XCTAssertEqual(cards.map(\.offset), [0, 2, 8, 14, 18])
    }

    /// Pieces with nothing to read are skipped; the ones after them still
    /// start where they are in the text.
    func testOffsetsCountTheSkippedPieces() {
        let text = "one — two  three"
        let cards = WordByWord.cards(in: text, words: ranges(["one", "—", "two", "three"], in: text))
        XCTAssertEqual(cards.map(\.text), ["one", "two", "three"])
        XCTAssertEqual(cards.map(\.offset), [0, 4, 7])
    }

    func testALongUnbrokenChapterIsQuick() {
        let text = String(repeating: "猫だ", count: 20_000)
        var words: [Range<String.Index>] = []
        var i = text.startIndex
        while i < text.endIndex {
            let next = text.index(after: i)
            words.append(i..<next)
            i = next
        }
        let start = ContinuousClock.now
        let cards = WordByWord.cards(in: text, words: words)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
        XCTAssertEqual(cards.map(\.offset), Array(stride(from: 0, to: 40_000, by: 2)))
    }

    func testJapaneseJoinsIntoChunksWhereHiraganaEnds() {
        let text = "吾輩は猫である。名前はまだ無い。"
        let words = ranges(["吾輩", "は", "猫", "で", "ある", "名前", "は", "まだ", "無い"], in: text)
        let cards = WordByWord.cards(in: text, words: words)
        XCTAssertEqual(cards.map(\.text), ["吾輩は", "猫である。", "名前はまだ", "無い。"])
        XCTAssertEqual(cards[1].pause, .sentence)
        XCTAssertEqual(cards[1].offset, 3)
        // Japanese characters weigh 2.5 letters; the focus is mid-chunk.
        XCTAssertEqual(cards[0].weight, 7.5)
        XCTAssertEqual(cards[0].focus, 1)
    }

    func testOpeningBracketsGoToTheNextChunk() {
        let text = "彼は「はい」と言った。"
        let words = ranges(["彼", "は", "はい", "と", "言っ", "た"], in: text)
        XCTAssertEqual(WordByWord.cards(in: text, words: words).map(\.text), ["彼は", "「はい」と", "言った。"])
    }

    func testASentenceGetsTheQuoteThatOpensItsParagraph() {
        XCTAssertEqual(WordByWord.opened("Oh dear!”", after: "“"), "“Oh dear!”")
        XCTAssertEqual(WordByWord.opened("猫だ。」", after: "「"), "「猫だ。」")
        // A straight quote or a letter closes what came before.
        XCTAssertEqual(WordByWord.opened("Then left.", after: "\""), "Then left.")
        XCTAssertEqual(WordByWord.opened("Then left.", after: "."), "Then left.")
        // Its own quotes are on the card already.
        XCTAssertEqual(WordByWord.opened("“‘Stop’ is what she said,”", after: "‘"), "“‘Stop’ is what she said,”")
    }

    func testCardsReadBackAsTheirSentence() {
        let english = "He said, \"A well-known place.\""
        let words = ranges(["He", "said", "A", "well-", "known", "place"], in: english)
        XCTAssertEqual(WordByWord.text(of: WordByWord.cards(in: english, words: words)), english)
        let japanese = "吾輩は猫である。"
        let pieces = ranges(["吾輩", "は", "猫", "で", "ある"], in: japanese)
        XCTAssertEqual(WordByWord.text(of: WordByWord.cards(in: japanese, words: pieces)), japanese)
    }

    func testFocusLetterSitsAboutAThirdIn() {
        XCTAssertEqual(WordByWord.focusIndex("a"), 0)
        XCTAssertEqual(WordByWord.focusIndex("word"), 1)
        XCTAssertEqual(WordByWord.focusIndex("reading"), 2)
        XCTAssertEqual(WordByWord.focusIndex("\"remarkable"), 4)
    }

    func testLongWordsAndSentenceEndsStayUpLonger() {
        let short = WordCard(text: "cat", focus: 1, weight: 3, pause: .none)
        let long = WordCard(text: "extraordinarily", focus: 4, weight: 15, pause: .none)
        let end = WordCard(text: "cat.", focus: 1, weight: 3, pause: .sentence)
        XCTAssertEqual(WordByWord.duration(of: short, speed: 300, byLength: false), 0.2, accuracy: 0.0001)
        XCTAssertEqual(WordByWord.duration(of: short, speed: 300, byLength: true), 0.168, accuracy: 0.0001)
        XCTAssertEqual(WordByWord.duration(of: long, speed: 300, byLength: true), 0.36, accuracy: 0.0001)
        XCTAssertGreaterThan(WordByWord.duration(of: end, speed: 300, byLength: false), 0.4)
    }

    func testSpeedPerSeriesFallsBackToTheDefault() throws {
        let series = SeriesRef(serverID: UUID(), seriesID: "7")
        var s = BookSettings()
        XCTAssertEqual(s.wordsPerMinute(for: series), 300)
        s = s.withWordsPerMinute(450, for: series)
        XCTAssertEqual(s.wordsPerMinute(for: series), 450)
        XCTAssertEqual(s.withWordsPerMinute(nil, for: series).wordsPerMinute(for: series), 300)
        let old = try JSONDecoder().decode(BookSettings.self, from: Data("{}".utf8))
        XCTAssertTrue(old.timesWordLength)
        XCTAssertEqual(old.wordsPerMinute, 300)
    }
}
