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
