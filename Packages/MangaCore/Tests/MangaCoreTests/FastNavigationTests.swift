import XCTest
@testable import MangaCore

final class FastNavigationTests: XCTestCase {
    // MARK: Page picker

    func testUpDownHoldJumpsTenAndSpeedsUpAfterThreeSeconds() {
        let early = ScrubberHold.step(vertical: true, held: 1)
        let late = ScrubberHold.step(vertical: true, held: 3.5)
        XCTAssertEqual(early.pages, 10)
        XCTAssertEqual(late.pages, 10)
        XCTAssertLessThan(late.interval, early.interval)
    }

    func testLeftRightHoldSkipsTenPages() {
        XCTAssertEqual(ScrubberHold.step(vertical: false, held: 3).pages, 10)
        XCTAssertLessThanOrEqual(ScrubberHold.step(vertical: false, held: 6).interval,
                                 ScrubberHold.step(vertical: false, held: 3).interval)
    }

    func testPickerTargetsStayInTheChapter() {
        XCTAssertEqual(ScrubberHold.target(from: 5, by: 10, forward: true, pageCount: 40), 15)
        XCTAssertEqual(ScrubberHold.target(from: 35, by: 10, forward: true, pageCount: 40), 39)
        XCTAssertEqual(ScrubberHold.target(from: 4, by: 10, forward: false, pageCount: 40), 0)
        XCTAssertEqual(ScrubberHold.target(from: 0, by: 10, forward: true, pageCount: 0), 0)
    }

    // MARK: Chapter list

    func testChapterHoldSpeedsUpThenStopsBeforeTheJumps() {
        let waits = (0..<ChapterHold.rowsBeforeJumps).map { ChapterHold.rowInterval(afterRows: $0) }
        XCTAssertEqual(waits.count, 30)
        XCTAssertEqual(waits, waits.sorted(by: >), "a held row got slower")
        XCTAssertLessThan(waits[29], waits[0])
        XCTAssertEqual(ChapterHold.pauseBeforeJumps, 1)
        XCTAssertLessThan(ChapterHold.jumpInterval, ChapterHold.pauseBeforeJumps)
    }

    func testChapterTargetsStayInTheList() {
        XCTAssertEqual(ChapterHold.target(from: 100, by: 10, down: true, count: 320), 110)
        XCTAssertEqual(ChapterHold.target(from: 315, by: 10, down: true, count: 320), 319)
        XCTAssertEqual(ChapterHold.target(from: 3, by: 10, down: false, count: 320), 0)
    }

    func testJumpsStartAfterAFewSecondsOfHolding() {
        // Long enough to pass 30 rows, short enough not to feel stuck.
        XCTAssertGreaterThan(ChapterHold.secondsUntilJumps, 4)
        XCTAssertLessThan(ChapterHold.secondsUntilJumps, 7)
    }
}
