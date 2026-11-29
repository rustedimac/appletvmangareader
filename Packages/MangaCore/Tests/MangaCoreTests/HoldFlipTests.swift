import XCTest
@testable import MangaCore

final class HoldFlipTests: XCTestCase {
    func testNothingFlipsBeforeTheHoldTime() {
        XCTAssertEqual(HoldFlip.flips(heldFor: 0), 0)
        XCTAssertEqual(HoldFlip.flips(heldFor: HoldFlip.holdDelay - 0.01), 0)
        XCTAssertEqual(HoldFlip.flips(heldFor: HoldFlip.holdDelay), 1)
    }

    func testFlippingSpeedsUpInSteps() {
        XCTAssertEqual(HoldFlip.interval(afterFlips: 1), 0.32)
        XCTAssertEqual(HoldFlip.interval(afterFlips: 3), 0.32)
        XCTAssertEqual(HoldFlip.interval(afterFlips: 4), 0.2)
        XCTAssertEqual(HoldFlip.interval(afterFlips: 11), 0.2)
        XCTAssertEqual(HoldFlip.interval(afterFlips: 12), 0.1)
        XCTAssertEqual(HoldFlip.interval(afterFlips: 500), 0.1)
        for n in 1..<40 {
            XCTAssertLessThanOrEqual(HoldFlip.interval(afterFlips: n + 1), HoldFlip.interval(afterFlips: n))
        }
    }

    func testAShortHoldMovesAFewPagesAndALongOneCoversAChapter() {
        // Two seconds: a handful of pages, easy to stop on one.
        XCTAssertTrue((4...8).contains(HoldFlip.flips(heldFor: 2)), "\(HoldFlip.flips(heldFor: 2))")
        // Ten seconds: most of a volume chapter.
        XCTAssertGreaterThanOrEqual(HoldFlip.flips(heldFor: 10), 60)
    }
}
