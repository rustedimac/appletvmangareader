import XCTest
@testable import MangaCore

/// The reader top bar's second line: chapter number and chapter title.
final class ReaderTitleTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(), seriesID: "1")

    private func chapter(_ title: String, _ chapterNumber: Double? = nil) -> Chapter {
        Chapter(id: title, seriesRef: ref, title: title, number: 1, pageCount: 20, chapterNumber: chapterNumber)
    }

    func testTitleThatAlreadyCarriesTheNumberStays() {
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Chapter 45", 45)), "Chapter 45")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Ch. 12 - The Pier", 12)), "Ch. 12 - The Pier")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Ch.12", 12)), "Ch.12")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Chapter 12: The Pier", 12)), "Chapter 12: The Pier")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("第41話", 41)), "第41話")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("第４１話", 41)), "第４１話")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Vol. 2 Ch. 14", 14)), "Vol. 2 Ch. 14")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Episode 007", 7)), "Episode 007")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Chapter 10.5", 10.5)), "Chapter 10.5")
    }

    func testTitleWithoutTheNumberGetsItInFront() {
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("The Pier", 12)), "Chapter 12: The Pier")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Chapter 120", 12)), "Chapter 12: Chapter 120")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Vol. 12", 3)), "Chapter 3: Vol. 12")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Chapter 12", 12.5)), "Chapter 12.5: Chapter 12")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Prologue", 0)), "Chapter 0: Prologue")
    }

    func testNoTitleOrNoNumber() {
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("  ", 3)), "Chapter 3")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Special")), "Special")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Extra", .infinity)), "Extra")
        XCTAssertEqual(ReaderTitle.chapterLine(chapter("Extra", -1)), "Extra")
    }
}
