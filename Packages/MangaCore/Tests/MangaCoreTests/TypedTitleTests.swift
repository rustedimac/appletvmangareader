import XCTest
@testable import MangaCore

final class TypedTitleTests: XCTestCase {
    func testANumberIsAChapterOrAVolume() {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        var chapters = [1.0, 24, 24.5, 241].map { Chapter(id: "\($0)", seriesRef: ref, title: "", number: $0, pageCount: 20) }
        XCTAssertEqual(["24", "24.5", "241", "3", "x"].map { chapters.numbered($0)?.id }, ["24.0", "24.5", "241.0", nil, nil])
        chapters[0].volume = 3
        XCTAssertEqual(chapters.numbered("3")?.id, "1.0")
    }

    func testLettersWithinASecondAreOneWord() {
        var word = TypedWord()
        XCTAssertEqual(word.type("h", at: 10), true)
        XCTAssertEqual(word.type("a", at: 10.9), false)
        XCTAssertEqual(word.text, "ha")
        XCTAssertEqual(word.type("m", at: 12), true)
        XCTAssertEqual(word.text, "m")
        XCTAssertNil(word.type(" ", at: 14))
        for (i, letter) in ["t", "h", "e", " ", "h"].enumerated() { _ = word.type(letter, at: 15 + Double(i) / 5) }
        XCTAssertEqual(AlphabetIndex.title(startingWith: word.text, in: ["The Garden", "The Hobbit"]), 1)
    }

    func testFindsTheTitleThatStartsWithTheWord() {
        let titles = ["7 Lamps", "Ember", "“Élan”", "Harbor", "Hilltop", "강가의 집", "하버", "カモメ", "夜の港"]
        func find(_ typed: String, from start: Int = 0) -> Int? { AlphabetIndex.title(startingWith: typed, in: titles, from: start) }
        XCTAssertEqual(find("h"), 3)
        XCTAssertEqual(find("HI"), 4)
        XCTAssertEqual(find("el"), 2)
        XCTAssertEqual(find("7"), 0)
        XCTAssertEqual(find("ㅎ"), 6)
        XCTAssertEqual(find("강"), 5)
        XCTAssertEqual(find("か"), 7)
        #if canImport(Darwin)
        XCTAssertEqual(find("よ"), 8)
        #endif
        XCTAssertNil(find("x"))
        // The next one, and round to the top.
        XCTAssertEqual(find("h", from: 4), 4)
        XCTAssertEqual(find("h", from: 5), 3)
    }

    func testStopsLoadingPastTheWordsLetter() {
        XCTAssertTrue(AlphabetIndex.canFollow(["Ember"], "h", descending: false))
        XCTAssertTrue(AlphabetIndex.canFollow(["Harbor"], "hi", descending: false))
        XCTAssertFalse(AlphabetIndex.canFollow(["Meadow"], "h", descending: false))
        XCTAssertTrue(AlphabetIndex.canFollow(["Meadow"], "h", descending: true))
        XCTAssertFalse(AlphabetIndex.canFollow(["Ember"], "h", descending: true))
        XCTAssertTrue(AlphabetIndex.canFollow([], "h", descending: false))
        XCTAssertTrue(AlphabetIndex.canFollow(["Harbor", "The Hobbit"], "m", descending: false))
        // Servers put these where they like.
        XCTAssertTrue(AlphabetIndex.canFollow(["Яблоко"], "h", descending: true))
        XCTAssertTrue(AlphabetIndex.canFollow(["夜の港"], "か", descending: false))
    }
}
