import XCTest
@testable import MangaCore

final class PageReturnTests: XCTestCase {
    func testAFarJumpRemembersWhereYouWere() {
        var back = PageReturn()
        back.jumped(from: 11, to: 29)
        XCTAssertEqual(back.origin, 11)
        XCTAssertEqual(PageReturn.label(page: 11), "Back to page 12")
        XCTAssertEqual(PageReturn.remotePrompt(page: 11), "Click to go back to page 12")
    }

    func testAJumpNextDoorIsNotRemembered() {
        var back = PageReturn()
        back.jumped(from: 11, to: 11 + PageReturn.minJump - 1)
        XCTAssertNil(back.origin)
        back.jumped(from: 11, to: 11 - PageReturn.minJump)
        XCTAssertEqual(back.origin, 11)
    }

    func testSkimmingOnKeepsThePlaceYouWereReading() {
        var back = PageReturn()
        back.jumped(from: 11, to: 29)
        back.jumped(from: 29, to: 3)
        XCTAssertEqual(back.origin, 11, "the first page, not the last place looked at")
        // Jumping back beside it leaves nothing to go back to.
        back.jumped(from: 3, to: 12)
        XCTAssertNil(back.origin)
    }

    func testGoingBackSwapsSoASecondPressReturns() {
        var back = PageReturn()
        back.jumped(from: 11, to: 29)
        XCTAssertEqual(back.goBack(from: 29), 11)
        XCTAssertEqual(back.origin, 29)
        XCTAssertEqual(back.goBack(from: 11), 29)
        XCTAssertEqual(back.origin, 11)
    }

    func testAJumpAfterGoingBackRemembersThePageYouLeave() {
        // Page 1 -> 25, back to 1 (button says 25), then 1 -> 20: the
        // button says 1 again, not 25.
        var back = PageReturn()
        back.jumped(from: 0, to: 24)
        XCTAssertEqual(back.origin, 0)
        XCTAssertEqual(back.goBack(from: 24), 0)
        XCTAssertEqual(back.origin, 24)
        back.jumped(from: 0, to: 19)
        XCTAssertEqual(back.origin, 0)
        XCTAssertEqual(back.goBack(from: 19), 0)
        XCTAssertEqual(back.origin, 19)
    }

    func testAJumpAfterGoingBackAndReadingOnUsesThePageYouLeave() {
        var back = PageReturn()
        back.jumped(from: 0, to: 24)
        _ = back.goBack(from: 24)
        back.turned()
        back.turned()
        back.jumped(from: 2, to: 19)
        XCTAssertEqual(back.origin, 2)
    }

    func testSkimmingAfterReturningToALookedAtPageKeepsTheReadingPlace() {
        var back = PageReturn()
        back.jumped(from: 0, to: 24)
        _ = back.goBack(from: 24)
        // A second press returns to page 25; skimming on from there still
        // remembers page 1.
        XCTAssertEqual(back.goBack(from: 0), 24)
        XCTAssertEqual(back.origin, 0)
        back.jumped(from: 24, to: 29)
        XCTAssertEqual(back.origin, 0)
    }

    func testGoingBackFromNearbyLeavesNoWayForward() {
        var back = PageReturn()
        back.jumped(from: 11, to: 29)
        for _ in 0..<2 { back.turned() }
        // Read back to page 13 by hand, then went back the last step.
        XCTAssertEqual(back.goBack(from: 12), 11)
        XCTAssertNil(back.origin)
        XCTAssertNil(back.goBack(from: 11))
    }

    func testReadingOnForgetsTheWayBack() {
        var back = PageReturn()
        back.jumped(from: 11, to: 29)
        for _ in 0..<(PageReturn.settledAfter - 1) { back.turned() }
        XCTAssertEqual(back.origin, 11)
        back.turned()
        XCTAssertNil(back.origin)
    }

    func testAJumpRestartsTheCount() {
        var back = PageReturn()
        back.jumped(from: 11, to: 29)
        for _ in 0..<(PageReturn.settledAfter - 1) { back.turned() }
        back.jumped(from: 33, to: 40)
        for _ in 0..<(PageReturn.settledAfter - 1) { back.turned() }
        XCTAssertEqual(back.origin, 11)
    }

    func testClearAndTurnsWithNothingRemembered() {
        var back = PageReturn()
        back.turned()
        XCTAssertNil(back.origin)
        back.jumped(from: 0, to: 20)
        back.clear()
        XCTAssertNil(back.origin)
        XCTAssertEqual(back, PageReturn())
    }
}
