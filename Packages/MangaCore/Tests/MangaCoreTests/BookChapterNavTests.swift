import XCTest
@testable import MangaCore

final class BookChapterNavTests: XCTestCase {
    /// Part One (section 1) > Chapter 1 (section 1, same start) and
    /// Chapter 2 (section 1, anchor "c2"); Chapter 3 (section 3).
    private var toc: [BookTOCEntry] {
        [BookTOCEntry(title: "Cover", section: 0),
         BookTOCEntry(title: "Part One", section: 1, children: [
            BookTOCEntry(title: "Chapter 1", section: 1),
            BookTOCEntry(title: "Chapter 2", section: 1, anchor: "c2"),
         ]),
         BookTOCEntry(title: "Chapter 3", section: 3)]
    }

    /// Section 1 laid out: Chapter 2's anchor is on page 4.
    private var stops: [BookChapterStop] {
        BookChapterNav.stops(toc: toc, sectionCount: 5).map { stop in
            var s = stop
            if s.entry.section == 1 { s.page = s.entry.anchor == "c2" ? 4 : 0 }
            return s
        }
    }

    func testStopsAreTheContentsRows() {
        let all = BookChapterNav.stops(toc: toc, sectionCount: 5)
        XCTAssertEqual(all.map(\.entry.title), ["Cover", "Part One", "Chapter 1", "Chapter 2", "Chapter 3"])
        XCTAssertEqual(all.map(\.index), [0, 1, 2, 3, 4])
        XCTAssertEqual(all.map(\.level), [0, 0, 1, 1, 0])
    }

    func testWithoutTOCSectionsAreChapters() {
        let all = BookChapterNav.stops(toc: [], sectionCount: 3)
        XCTAssertEqual(all.map(\.entry.title), ["Section 1", "Section 2", "Section 3"])
        XCTAssertTrue(BookChapterNav.hasChapters(all))
        XCTAssertFalse(BookChapterNav.hasChapters(BookChapterNav.stops(toc: [], sectionCount: 1)))
        XCTAssertFalse(BookChapterNav.hasChapters(BookChapterNav.stops(toc: [BookTOCEntry(title: "A", section: 0),
                                                                             BookTOCEntry(title: "B", section: 0)],
                                                                       sectionCount: 1)),
                       "two entries at the same place are one stop")
    }

    func testCurrentIsTheDeepestEntryStartingAtOrBefore() {
        XCTAssertEqual(BookChapterNav.current(in: stops, at: BookCursor(section: 1, page: 0))?.entry.title, "Chapter 1")
        XCTAssertEqual(BookChapterNav.current(in: stops, at: BookCursor(section: 1, page: 3))?.entry.title, "Chapter 1")
        XCTAssertEqual(BookChapterNav.current(in: stops, at: BookCursor(section: 1, page: 4))?.entry.title, "Chapter 2")
        XCTAssertEqual(BookChapterNav.current(in: stops, at: BookCursor(section: 2, page: 7))?.entry.title, "Chapter 2")
        XCTAssertEqual(BookChapterNav.current(in: stops, at: BookCursor(section: 4, page: 0))?.entry.title, "Chapter 3")
    }

    func testNextChapterStartsAfterTheCursor() {
        XCTAssertEqual(BookChapterNav.next(in: stops, at: BookCursor(section: 0, page: 2))?.entry.title, "Part One")
        XCTAssertEqual(BookChapterNav.next(in: stops, at: BookCursor(section: 1, page: 0))?.entry.title, "Chapter 2",
                       "skips the entries at the current place")
        XCTAssertEqual(BookChapterNav.next(in: stops, at: BookCursor(section: 1, page: 5))?.entry.title, "Chapter 3")
        XCTAssertNil(BookChapterNav.next(in: stops, at: BookCursor(section: 3, page: 0)))
    }

    func testPreviousChapterIsTheOneBeforeTheCurrent() {
        // Mid Chapter 2: back to Chapter 1 (the last entry at that start).
        XCTAssertEqual(BookChapterNav.previous(in: stops, at: BookCursor(section: 2, page: 1))?.entry.title, "Chapter 1")
        // In Chapter 1, which shares its start with Part One: the cover.
        XCTAssertEqual(BookChapterNav.previous(in: stops, at: BookCursor(section: 1, page: 2))?.entry.title, "Cover")
        XCTAssertNil(BookChapterNav.previous(in: stops, at: BookCursor(section: 0, page: 3)))
    }

    func testUnlaidSectionsCompareBySection() {
        // Nothing laid out: anchors in section 1 aren't placed yet.
        let raw = BookChapterNav.stops(toc: toc, sectionCount: 5)
        XCTAssertEqual(BookChapterNav.next(in: raw, at: BookCursor(section: 0, page: 0))?.entry.title, "Part One")
        XCTAssertEqual(BookChapterNav.previous(in: raw, at: BookCursor(section: 3, page: 2))?.entry.title, "Chapter 2",
                       "the last entry of the section before, opened by its anchor")
    }

    func testPositionCountsDistinctStarts() {
        // Cover, Part One/Chapter 1, Chapter 2, Chapter 3.
        XCTAssertEqual(BookChapterNav.position(in: stops, at: BookCursor(section: 1, page: 5))?.number, 3)
        XCTAssertEqual(BookChapterNav.position(in: stops, at: BookCursor(section: 1, page: 5))?.count, 4)
        XCTAssertNil(BookChapterNav.position(in: BookChapterNav.stops(toc: [], sectionCount: 1), at: BookCursor()))
    }
}
