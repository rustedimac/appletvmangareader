import XCTest
@testable import MangaCore

/// What a Continue Reading card says (`ContinueCard`).
final class ContinueCardTests: XCTestCase {
    let ref = SeriesRef(serverID: UUID(), seriesID: "1")

    func chapter(_ n: Int, read: Bool = false, page: Int = 0, count: Int = 32, format: ContentFormat? = nil) -> Chapter {
        Chapter(id: "\(n)", seriesRef: ref, title: "Chapter \(n)", number: Double(n), pageCount: count,
                lastPageRead: page, isRead: read, format: format)
    }

    func detail(_ chapters: [Chapter], unit: SeriesCountUnit? = nil) -> SeriesDetail {
        SeriesDetail(summary: SeriesSummary(ref: ref, title: "T", coverURL: nil, countUnit: unit), synopsis: nil,
                     authors: [], genres: [], status: nil, chapters: chapters)
    }

    func testPartwayThroughAChapter() throws {
        // Page 14 of 32 (index 13) in chapter 5.
        let chapters = (1...4).map { chapter($0, read: true) } + [chapter(5, page: 13), chapter(6)]
        let card = try XCTUnwrap(ContinueCard(detail: detail(chapters)))
        XCTAssertEqual(card.chapter.id, "5")
        XCTAssertEqual(card.place, "Chapter 5 · Page 14 of 32")
        XCTAssertEqual(card.fraction, 14.0 / 32.0, accuracy: 0.0001)
        XCTAssertEqual(card.remaining, "18 pages left")
        XCTAssertEqual(card.action, "Resume")
    }

    func testOnePageLeftIsSingular() throws {
        let card = try XCTUnwrap(ContinueCard(detail: detail([chapter(1, page: 30)])))
        XCTAssertEqual(card.place, "Chapter 1 · Page 31 of 32")
        XCTAssertEqual(card.remaining, "1 page left")
    }

    func testBetweenChaptersCountsChaptersLeft() throws {
        let chapters = [chapter(1, read: true), chapter(2, read: true), chapter(3), chapter(4), chapter(5)]
        let card = try XCTUnwrap(ContinueCard(detail: detail(chapters)))
        XCTAssertEqual(card.chapter.id, "3")
        XCTAssertEqual(card.place, "Chapter 3 · 32 pages")
        XCTAssertEqual(card.fraction, 0)
        XCTAssertEqual(card.remaining, "3 chapters left")
        XCTAssertEqual(card.action, "Resume")

        let last = try XCTUnwrap(ContinueCard(detail: detail([chapter(1, read: true), chapter(2)], unit: .volume)))
        XCTAssertEqual(last.remaining, "1 volume left")
    }

    func testUnknownChapterLength() throws {
        // Suwayomi before the pages are fetched: no count.
        let started = try XCTUnwrap(ContinueCard(detail: detail([chapter(1, page: 4, count: 0), chapter(2, count: 0)])))
        XCTAssertEqual(started.place, "Chapter 1 · Page 5")
        XCTAssertEqual(started.fraction, 0)
        XCTAssertEqual(started.remaining, "2 chapters left")

        let unread = try XCTUnwrap(ContinueCard(detail: detail([chapter(1, read: true, count: 0), chapter(2, count: 0)])))
        XCTAssertEqual(unread.place, "Chapter 2")
    }

    func testBooksCountParts() throws {
        let card = try XCTUnwrap(ContinueCard(detail: detail([chapter(1, page: 2, count: 10, format: .epub)])))
        XCTAssertEqual(card.place, "Chapter 1 · Part 3 of 10")
        XCTAssertEqual(card.remaining, "7 parts left")
    }

    func testNothingReadEverythingReadAndNoChapters() throws {
        let fresh = try XCTUnwrap(ContinueCard(detail: detail([chapter(1), chapter(2)])))
        XCTAssertEqual(fresh.action, "Read")
        XCTAssertEqual(fresh.remaining, "2 chapters left")

        let done = try XCTUnwrap(ContinueCard(detail: detail([chapter(1, read: true), chapter(2, read: true)])))
        XCTAssertEqual(done.action, "Read Again")
        XCTAssertNil(done.remaining)
        XCTAssertEqual(done.chapter.id, "1")

        XCTAssertNil(ContinueCard(detail: detail([])))
    }
}
