import XCTest
@testable import MangaCore

final class BookTextIndexTests: XCTestCase {
    /// Spaces, pictures and readings don't count, so a place reads the
    /// same however the page wraps; and the two directions agree.
    func testCountsAsTheWebReaderDoes() {
        // "日本(にほん) は\n￼ok": the reading "にほん" is skipped.
        let text = "日本にほん は\n\u{FFFC}ok"
        let index = BookTextIndex(utf16: text.utf16, skipped: [2..<5])
        XCTAssertEqual(index.count, 5) // 日 本 は o k
        XCTAssertEqual(index.offset(atCharacter: 0), 0)
        XCTAssertEqual(index.offset(atCharacter: 6), 2) // は
        XCTAssertEqual(index.offset(atCharacter: 3), 2) // inside the reading: next counted is は
        XCTAssertEqual(index.character(atOffset: 2), 6)
        XCTAssertEqual(index.character(atOffset: 3), 9) // o, past the newline and picture
        XCTAssertEqual(index.character(atOffset: 99), 10) // past the end: the last one
        for offset in 0..<index.count {
            XCTAssertEqual(index.offset(atCharacter: index.character(atOffset: offset)), offset)
        }
        XCTAssertEqual(BookTextIndex(utf16: "  ".utf16).character(atOffset: 3), 0)
    }
}
