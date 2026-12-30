import XCTest
@testable import MangaCore

final class BookSearchTests: XCTestCase {
    func testFindsEveryPlaceIgnoringCaseWithoutOverlap() {
        let text = "The Rabbit ran. A rabbit! rabbitrabbit"
        XCTAssertEqual(BookSearch.occurrences(of: "RABBIT", in: text), 4)
        XCTAssertEqual(BookSearch.occurrences(of: "aa", in: "aaaa"), 2)
        let hits = BookSearch.hits(section: 3, text: text, query: "rabbit", limit: 2)
        XCTAssertEqual(hits.map(\.id), ["3.0", "3.1"])
    }

    func testSnippetStaysInItsParagraphAndMarksCuts() {
        let text = "Chapter II\nA white rabbit ran by\nThen"
        let range = text.range(of: "rabbit")!
        XCTAssertTrue(BookSearch.snippet(text, around: range) == ("A white ", " ran by"))
        XCTAssertTrue(BookSearch.snippet(text, around: range, radius: 4) == ("…ite ", " ran…"))
    }

    func testSnippetBeginsAtAWholeWord() {
        func before(_ text: String, _ match: String) -> String { BookSearch.snippet(text, around: text.range(of: match)!).before }
        XCTAssertEqual(before("She was considering picking the daisies, when suddenly a White Rabbit ran", "Rabbit"),
                       "…the daisies, when suddenly a White ")
        XCTAssertEqual(before("One two three four five six seven eight nine ten Rabbit", "Rabbit"), "…four five six seven eight nine ten ")
        let japanese = String(repeating: "吾輩は猫である。", count: 8)
        XCTAssertEqual(before(japanese + "名前", "名前"), "…" + japanese.suffix(40), "no spaces: as long as before")
        XCTAssertEqual(before(japanese + "\u{3000}吾輩は猫である。名前", "名前").count, 41, "one space near the match cuts nothing")
    }

    /// Two matches in one sentence: each hit marks its own, and names the
    /// chapter it's in when a section holds several.
    func testEachHitHasItsOwnMatchAndChapter() {
        let section = HTMLBookParser().parse("""
        <h1 id="a">Pool</h1><p>Curiouser and curiouser!</p><img src="p.png" alt="curiouser"/><h2 id="b">Hall</h2><p>curiouser</p>
        """, section: 1)
        let hits = BookSearch.hits(section: 1, text: BookSearch.text(of: section), query: "curiouser")
        XCTAssertEqual(hits.map(\.before), ["", "Curiouser and ", ""])
        XCTAssertEqual(hits.map(\.match), ["Curiouser", "curiouser", "curiouser"])
        let anchors = BookSearch.anchorOffsets(in: section)
        let stops = [BookTOCEntry(title: "Pool", section: 1, anchor: "a"), BookTOCEntry(title: "Hall", section: 1, anchor: "b")]
            .enumerated().map { BookChapterStop(entry: $1, level: 0, index: $0, page: $1.anchor.flatMap { anchors[$0] }) }
        XCTAssertEqual(hits.map { BookChapterNav.current(in: stops, at: BookCursor(section: 1, page: $0.offset))?.entry.title },
                       ["Pool", "Pool", "Hall"])
    }

    /// A word split by styling (curious<em>er</em>) is one match: the
    /// runs are joined before searching.
    func testStyledSplitWordIsOneMatch() {
        let section = BookSection(index: 0, blocks: [
            .paragraph(runs: [TextRun("Curious"), TextRun("er", style: .italic), TextRun(" and curiouser")],
                       alignment: .natural, anchor: nil),
        ])
        XCTAssertEqual(BookSearch.occurrences(of: "curiouser", in: BookSearch.text(of: section)), 2)
    }

    func testQueriesWorthSearching() {
        XCTAssertNil(BookSearch.normalized(" a "))
        XCTAssertEqual(BookSearch.normalized(" al "), "al")
        XCTAssertEqual(BookSearch.normalized("猫"), "猫")
        XCTAssertNil(BookSearch.normalized("   "))
    }

    /// A page's own text keeps the file's line breaks and soft hyphens; the
    /// list's doesn't. The page finds as many places as the list names.
    func testThePagePatternFindsTheListedPlaces() throws {
        let file = "The White\n      Rabbit ran. A white\u{A0}rabbit, a White Rab\u{AD}bit (yes) and a white rabbit."
        let listed = BookSearch.text(of: HTMLBookParser().parse("<p>\(file)</p>"))
        for (query, places) in [("white rabbit", 3), ("rabbit", 4), ("(yes)", 1), ("white\u{A0}rabbit", 1)] {
            XCTAssertEqual(BookSearch.occurrences(of: query, in: listed), places, query)
            let regex = try NSRegularExpression(pattern: BookSearch.pagePattern(for: query), options: .caseInsensitive)
            XCTAssertEqual(regex.numberOfMatches(in: file, range: NSRange(file.startIndex..., in: file)), places, query)
        }
    }

    func testNextAndPreviousGoRoundTheBook() {
        let hits = [2, 2, 8].flatMap { BookSearch.hits(section: $0, text: "rabbit", query: "rabbit", limit: 9) }
        var places = hits
        places[1].ordinal = 1
        func next(_ step: Int, _ opened: String?, section: Int = 5) -> String? {
            BookSearch.next(step, from: opened, in: places, section: section)?.id
        }
        XCTAssertEqual(next(1, "2.0"), "2.1")
        XCTAssertEqual(next(1, "8.0"), "2.0")
        XCTAssertEqual(next(-1, "2.0"), "8.0")
        XCTAssertEqual(next(1, nil), "8.0")
        XCTAssertEqual(next(-1, nil), "2.1")
        XCTAssertEqual(next(1, nil, section: 9), "2.0")
        XCTAssertEqual(next(-1, nil, section: 0), "8.0")
        XCTAssertNil(BookSearch.next(1, from: nil, in: [], section: 0))
    }

    func testPictureDescriptionsAreNotSearched() {
        let section = BookSection(index: 0, blocks: [.image(url: URL(string: "https://e.invalid/a.png")!, alt: "rabbit"),
                                                     .paragraph(runs: [TextRun("A rabbit")], alignment: .natural, anchor: nil)])
        XCTAssertEqual(BookSearch.occurrences(of: "rabbit", in: BookSearch.text(of: section)), 1)
    }
}
