import XCTest
@testable import MangaCore

final class RemoteMoveSourceTests: XCTestCase {
    func testAMoveRightAfterATouchWithNoPressIsASwipe() {
        var s = RemoteMoveSource()
        s.noteTouch(at: 10)
        XCTAssertTrue(s.isSwipe(at: 10.2))
    }

    func testAnArrowPressIsNeverASwipeEvenWithAFingerOnTheSurface() {
        // Clicking the top edge: the finger touches and the arrow is pressed.
        var s = RemoteMoveSource()
        s.noteTouch(at: 10)
        s.noteArrowPress(at: 10.05)
        XCTAssertFalse(s.isSwipe(at: 10.1))
    }

    func testAMoveWithNoRecentTouchIsAPress() {
        var s = RemoteMoveSource()
        XCTAssertFalse(s.isSwipe(at: 5), "a d-pad or a UI test press has no touch")
        s.noteTouch(at: 1)
        XCTAssertFalse(s.isSwipe(at: 5))
    }

    func testAnOldPressDoesntHideANewSwipe() {
        var s = RemoteMoveSource()
        s.noteArrowPress(at: 1)
        s.noteTouch(at: 3)
        XCTAssertTrue(s.isSwipe(at: 3.1))
    }
}
