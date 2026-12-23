import XCTest
@testable import MangaCore

/// What Read Aloud speaks for a PDF page (docs/READ_ALOUD.md).
final class PDFReadAloudTextTests: XCTestCase {
    private func read(_ pages: [String]) -> [PDFReadAloudPage] {
        pages.indices.map { PDFReadAloudText.page($0) { pages.indices.contains($0) ? pages[$0] : nil } }
    }

    func testLinesJoinAndCutWordsAreMadeWhole() {
        XCTAssertEqual(read(["The light-\nhouse was\ndark. It was a well-\nKnown one.\n"])[0].text,
                       "The lighthouse was dark. It was a well- Known one.")
        XCTAssertEqual(read(["吾輩は猫で\nある。名前は\nまだ無い。"])[0].text, "吾輩は猫である。名前はまだ無い。")
        XCTAssertEqual(read(["배가 바다로\n나갔다."])[0].text, "배가 바다로 나갔다.")
        XCTAssertEqual(read([" \n "])[0], PDFReadAloudPage(text: "", places: [], nextPlaces: []))
    }

    func testRepeatedHeadersAndPageNumbersAreSkipped() {
        let pages = read(["The Voyage 10\nWe left at dawn.\nThe sea was calm.\n- 10 -",
                          "Part One\nBy noon it rained.\nIn 1999.\n11",
                          "The Voyage 12\nNight fell.\nWe slept.\nxii",
                          "Part One\nWe woke.\nAll was well.\n13"])
        XCTAssertEqual(pages.map(\.text), ["We left at dawn. The sea was calm.", "By noon it rained. In 1999.",
                                           "Night fell. We slept.", "We woke. All was well."])
        // Whole sentences that repeat are the page's own words.
        XCTAssertEqual(read(["Page 1. The ship sails on.", "Page 2. The ship sails on."]).map(\.text),
                       ["Page 1. The ship sails on.", "Page 2. The ship sails on."])
    }

    func testSentenceOverAPageBreakIsReadWithItsFirstPage() {
        let pages = read(["It rained. The ship\n1", "sailed 3.5 miles on.” Then it stopped.\n2", "New page.\n3"])
        XCTAssertEqual(pages.map(\.text), ["It rained. The ship sailed 3.5 miles on.”", "Then it stopped.", "New page."])
        // "The ship sailed" is on both pages.
        XCTAssertEqual(pages[0].characters(9..<22), 11..<19)
        XCTAssertEqual(pages[0].characters(9..<22, next: true), 0..<6)
        XCTAssertNil(pages[0].characters(0..<9, next: true))
        // A title page doesn't run into the first chapter.
        XCTAssertEqual(read(["The Voyage", "it began at sea."]).map(\.text), ["The Voyage", "it began at sea."])
    }

    /// Each spoken character points at the same character on the page.
    func testPlacesPointAtThePagesOwnCharacters() {
        let strings = ["Header\nOne 😀 light-\nhouse. The", "Header\nship sailed. The\u{AD}n it stop-\nped."]
        for (page, string) in zip(read(strings), strings) {
            let units = Array(string.utf16)
            let compact = Array(ReadAloudText.compact(page.text).utf16)
            XCTAssertFalse(page.places.isEmpty)
            XCTAssertEqual(page.places.map { units[$0] }, Array(compact.prefix(page.places.count)))
        }
    }
}
