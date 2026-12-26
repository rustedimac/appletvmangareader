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

    func testSnippetIsOneLineAndMarksCuts() {
        let text = String(repeating: "x", count: 60) + "\nwhite rabbit\n" + String(repeating: "y", count: 60)
        let range = text.range(of: "rabbit")!
        let s = BookSearch.snippet(text, around: range, radius: 10)
        XCTAssertTrue(s.hasPrefix("…") && s.hasSuffix("…"), s)
        XCTAssertFalse(s.contains("\n"))
        XCTAssertTrue(s.contains("white rabbit"))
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

    func testPictureDescriptionsAreNotSearched() {
        let section = BookSection(index: 0, blocks: [.image(url: URL(string: "https://e.invalid/a.png")!, alt: "rabbit"),
                                                     .paragraph(runs: [TextRun("A rabbit")], alignment: .natural, anchor: nil)])
        XCTAssertEqual(BookSearch.occurrences(of: "rabbit", in: BookSearch.text(of: section)), 1)
    }
}
