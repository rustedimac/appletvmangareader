import XCTest
@testable import MangaCore

/// Settings > Diagnostics > Grid Focus: each focus move in a poster grid,
/// with the rows built at that moment, and each stall of the screen
/// (John 2026-12-09: Down in an Apple TV grid waits for the slide).
final class GridFocusLogTests: XCTestCase {
    /// A clock the test moves by hand.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Date(timeIntervalSince1970: 1_000)
        var now: Date { lock.withLock { value } }
        func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
    }

    func testPositionInAGrid() {
        XCTAssertEqual(GridFocusLog.position(of: 0, columns: 6).row, 0)
        XCTAssertEqual(GridFocusLog.position(of: 13, columns: 6).row, 2)
        XCTAssertEqual(GridFocusLog.position(of: 13, columns: 6).column, 1)
        XCTAssertEqual(GridFocusLog.position(of: 5, columns: 0).row, 5, "no columns yet counts as one")
    }

    func testFocusMovesKeepRowsBuiltTimingAndDirection() {
        let clock = Clock()
        let log = GridFocusLog(now: { clock.now })
        clock.advance(1)
        log.recordFocus(index: 6, columns: 6, firstBuilt: 0, lastBuilt: 17)
        clock.advance(0.45)
        log.recordFocus(index: 12, columns: 6, firstBuilt: 0, lastBuilt: 17)
        clock.advance(0.2)
        log.recordFocus(index: 6, columns: 6, firstBuilt: 0, lastBuilt: 23)
        clock.advance(0.1)
        log.recordFocus(index: 7, columns: 6, firstBuilt: 0, lastBuilt: 23)

        let events = log.events
        XCTAssertEqual(events.count, 4)
        XCTAssertEqual(events[0].at, 1, accuracy: 0.001)
        XCTAssertNil(events[0].direction)
        guard case .focus(let row, let column, let columns, let first, let last, let since) = events[1].kind else {
            return XCTFail("not a focus move")
        }
        XCTAssertEqual([row, column, columns, first, last], [2, 0, 6, 0, 2])
        XCTAssertEqual(since ?? 0, 0.45, accuracy: 0.001)
        XCTAssertEqual(events[1].direction, "Down")
        XCTAssertEqual(events[1].rowsBuiltBelow, 0, "the row under the focused one wasn't built yet")
        XCTAssertEqual(events[2].direction, "Up")
        XCTAssertEqual(events[2].rowsBuiltBelow, 2)
        XCTAssertEqual(events[3].direction, "Across")
    }

    func testStallsBelowTheThresholdAreLeftOut() {
        let log = GridFocusLog()
        log.recordStall(seconds: 0.02)
        log.recordStall(seconds: 0.12)
        XCTAssertEqual(log.events.map(\.kind), [.stall(seconds: 0.12)])
        XCTAssertNil(log.events[0].direction)
        XCTAssertNil(log.events[0].rowsBuiltBelow)
    }

    func testLeavingThePostersIsLoggedAndTheReturnCountsFromTheLastPoster() {
        let log = GridFocusLog()
        log.recordFocus(index: 200, columns: 6, firstBuilt: 180, lastBuilt: 230) // row 33
        log.recordLeft()
        log.recordFocus(index: 2, columns: 6, firstBuilt: 0, lastBuilt: 40) // row 0
        let events = log.events
        XCTAssertEqual(events.map(\.kind)[1], .left)
        XCTAssertNil(events[1].direction)
        XCTAssertNil(events[1].rowsBuiltBelow)
        XCTAssertEqual(events[2].previousRow, 33, "the return is measured from the poster focus left")
        XCTAssertEqual(events[2].direction, "Up")
    }

    func testKeepsOnlyTheNewestEntriesAndClears() {
        let log = GridFocusLog(capacity: 3)
        for i in 0..<5 { log.recordFocus(index: i, columns: 1, firstBuilt: 0, lastBuilt: 10) }
        XCTAssertEqual(log.events.map(\.id), [2, 3, 4])
        log.clear()
        XCTAssertTrue(log.events.isEmpty)
        log.recordFocus(index: 4, columns: 1, firstBuilt: 0, lastBuilt: 10)
        XCTAssertNil(log.events[0].direction, "a cleared log starts over")
    }

    func testFormat() {
        XCTAssertEqual(GridFocusLog.format(0.085), "85 ms")
        XCTAssertEqual(GridFocusLog.format(1.5), "1.50 s")
    }
}
