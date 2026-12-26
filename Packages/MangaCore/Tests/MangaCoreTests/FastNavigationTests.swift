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

    func testChapterHoldSpeedsUpThenStopsThenJumpsByTen() {
        var rows = 0, jumps = 0
        var waits: [Double] = []
        var steps: [ChapterHold.Step] = []
        for _ in 0..<33 {
            let (step, wait) = ChapterHold.next(rows: rows, jumps: jumps)
            steps.append(step)
            waits.append(wait)
            switch step {
            case .rows(let n): rows += n
            case .jump: jumps += 1
            }
        }
        // 30 single rows, getting faster, never slower.
        XCTAssertEqual(steps.prefix(30), ArraySlice(Array(repeating: .rows(1), count: 30)))
        XCTAssertEqual(zip(waits.prefix(30), waits.prefix(30).dropFirst()).filter { $1 > $0 }.count, 0)
        XCTAssertLessThan(waits[29], waits[0])
        // Then a one-second stop and jumps of exactly 10 chapters.
        XCTAssertEqual(steps[30], .jump(10))
        XCTAssertEqual(waits[30], 1, accuracy: 1e-9)
        XCTAssertEqual(steps[31], .jump(10))
        XCTAssertLessThan(waits[31], waits[30])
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
