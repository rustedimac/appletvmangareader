import XCTest
@testable import MangaCore

final class PausableClockTests: XCTestCase {
    func testPauseFreezesAndResumeCarriesOnWithoutAJump() {
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        var clock = PausableClock(start: t0)
        XCTAssertEqual(clock.seconds(at: t0 + 10), 10)

        clock.run(false, now: t0 + 10)
        XCTAssertEqual(clock.seconds(at: t0 + 70), 10)  // frozen while paused
        clock.run(false, now: t0 + 30)                   // a second pause changes nothing
        XCTAssertEqual(clock.seconds(at: t0 + 70), 10)

        clock.run(true, now: t0 + 70)
        XCTAssertEqual(clock.seconds(at: t0 + 70), 10)  // no jump on resume
        XCTAssertEqual(clock.seconds(at: t0 + 75), 15)
        clock.run(true, now: t0 + 80)                    // running again changes nothing
        XCTAssertEqual(clock.seconds(at: t0 + 80), 20)
    }
}
