import XCTest
@testable import MangaCore

final class PageTurnCountdownTests: XCTestCase {
    func testFillsFromEmptyToFullOverTheInterval() {
        let c = PageTurnCountdown(duration: 20, now: 100)
        XCTAssertEqual(c.progress(at: 100), 0)
        XCTAssertEqual(c.progress(at: 105), 0.25, accuracy: 1e-9)
        XCTAssertEqual(c.remaining(at: 105), 15, accuracy: 1e-9)
        XCTAssertFalse(c.isDue(at: 119.9))
        XCTAssertTrue(c.isDue(at: 120))
        XCTAssertEqual(c.progress(at: 500), 1, "never past full")
        XCTAssertEqual(c.progress(at: 50), 0, "never below empty")
    }

    func testRestartGivesTheNewPageTheWholeInterval() {
        var c = PageTurnCountdown(duration: 20, now: 0)
        c.restart(at: 15)
        XCTAssertEqual(c.progress(at: 15), 0)
        XCTAssertEqual(c.remaining(at: 15), 20)
    }

    func testRestartAtANewSpeed() {
        var c = PageTurnCountdown(duration: 20, now: 0)
        c.restart(at: 10, duration: WebtoonAutoScroll.secondsPerPage(5))
        XCTAssertEqual(c.duration, WebtoonAutoScroll.secondsPerPage(5))
        XCTAssertEqual(c.remaining(at: 10), c.duration)
    }

    func testPauseFreezesTheRingAndResumeContinuesFromThere() {
        var c = PageTurnCountdown(duration: 20, now: 0)
        c.pause(at: 5)
        XCTAssertTrue(c.isPaused)
        XCTAssertEqual(c.progress(at: 60), 0.25, accuracy: 1e-9, "zoomed in: the ring holds still")
        XCTAssertFalse(c.isDue(at: 1_000))
        XCTAssertEqual(c.remaining(at: 60), .infinity)
        c.pause(at: 70)
        XCTAssertEqual(c.progress(at: 70), 0.25, accuracy: 1e-9, "a second pause changes nothing")
        c.resume(at: 60)
        XCTAssertFalse(c.isPaused)
        XCTAssertEqual(c.progress(at: 60), 0.25, accuracy: 1e-9)
        XCTAssertEqual(c.remaining(at: 60), 15, accuracy: 1e-9)
        XCTAssertTrue(c.isDue(at: 75))
    }

    func testRestartClearsAPause() {
        var c = PageTurnCountdown(duration: 20, now: 0)
        c.pause(at: 5)
        c.restart(at: 30)
        XCTAssertFalse(c.isPaused)
        XCTAssertEqual(c.progress(at: 40), 0.5, accuracy: 1e-9)
    }

    func testZeroDurationIsClamped() {
        let c = PageTurnCountdown(duration: 0, now: 0)
        XCTAssertGreaterThan(c.duration, 0)
        XCTAssertFalse(c.progress(at: 0).isNaN)
    }

    /// Play/Pause: a new speed while paused keeps the ring where it was, so
    /// the next Play carries on from the same place at the new speed.
    func testSpeedChangeWhilePausedKeepsTheRingsPlace() {
        var c = PageTurnCountdown(duration: 20, now: 0)
        c.pause(at: 5)
        c.changeDuration(10)
        XCTAssertTrue(c.isPaused)
        XCTAssertEqual(c.progress(at: 100), 0.25, accuracy: 1e-9)
        c.resume(at: 100)
        XCTAssertEqual(c.remaining(at: 100), 7.5, accuracy: 1e-9)
    }

    func testSpeedChangeWhileRunningOnlySetsTheDuration() {
        var c = PageTurnCountdown(duration: 20, now: 0)
        c.changeDuration(10)
        XCTAssertFalse(c.isPaused)
        XCTAssertEqual(c.remaining(at: 4), 6, accuracy: 1e-9)
    }
}
