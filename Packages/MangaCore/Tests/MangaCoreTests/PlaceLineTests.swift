import XCTest
@testable import MangaCore

final class PlaceLineTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(), seriesID: "2")

    private func line(_ title: String, page: Int = 0, of count: Int = 20, isRead: Bool = false, format: ContentFormat? = nil, server: String? = nil) -> String? {
        var chapter = Chapter(id: "3", seriesRef: ref, title: title, number: 3, pageCount: count)
        chapter.lastPageRead = page
        chapter.isRead = isRead
        chapter.format = format
        return SeriesDetail(summary: SeriesSummary(ref: ref, title: "Harbor Chronicles 2", coverURL: nil),
                            synopsis: nil, authors: [], genres: [], status: nil, chapters: [chapter]).placeLine(server: server)
    }

    func testWhereHeIs() {
        XCTAssertEqual(line("Chapter 3", page: 13), "Chapter 3, page 14 of 20")
        XCTAssertEqual(line("Chapter 3", page: 13, of: 0), "Chapter 3, page 14")
        XCTAssertEqual(line("Chapter 3"), "Chapter 3", "not begun")
        XCTAssertEqual(line("The Pool of Tears", page: 10, format: .epub), "The Pool of Tears, 50%")
        XCTAssertEqual(line("Harbor Chronicles 2", page: 10, format: .epub), "50%", "a book named as its series")
        XCTAssertEqual(line("Chapter 3", page: 13, server: "Kavita"), "Chapter 3 · Kavita")
        XCTAssertNil(SeriesDetail(summary: SeriesSummary(ref: ref, title: "Empty", coverURL: nil),
                            synopsis: nil, authors: [], genres: [], status: nil, chapters: []).placeLine())
    }

    func testTheServerOnlyForTwins() {
        let one = SeriesSummary(ref: ref, title: "Harbor Chronicles 2", coverURL: nil)
        let same = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "9"), title: "Harbor Chronicles 2", coverURL: nil)
        let other = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "3"), title: "Lantern Chronicles 3", coverURL: nil)
        XCTAssertTrue([one, same].hasTwin(of: one))
        XCTAssertFalse([one, other].hasTwin(of: one))
    }
}
