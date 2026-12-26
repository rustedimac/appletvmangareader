import XCTest
@testable import MangaCore

/// Picture zoom in books: pictures only, never text (John, 2026-12-08).
final class BookPictureZoomTests: XCTestCase {
    private typealias Zoom = BookPictureZoom
    private let picture = Zoom.Frame(x: 40, y: 100, width: 300, height: 200)

    // MARK: Which picture a touch is on

    func testTouchOnAPictureFindsIt() {
        XCTAssertEqual(Zoom.picture(atX: 100, y: 150, in: [picture]), 0)
    }

    func testTouchOnTextFindsNothing() {
        XCTAssertNil(Zoom.picture(atX: 100, y: 400, in: [picture]))
        XCTAssertNil(Zoom.picture(atX: 100, y: 150, in: []))
    }

    func testTouchJustOutsideTheEdgeStillCounts() {
        XCTAssertEqual(Zoom.picture(atX: 30, y: 150, in: [picture]), 0)
        XCTAssertNil(Zoom.picture(atX: 20, y: 150, in: [picture]))
    }

    func testNearestPictureWins() {
        let lower = Zoom.Frame(x: 40, y: 310, width: 300, height: 200)
        XCTAssertEqual(Zoom.picture(atX: 100, y: 306, in: [picture, lower]), 1)
        XCTAssertEqual(Zoom.picture(atX: 100, y: 304, in: [picture, lower]), 0)
    }

    func testOrnamentsDoNotLift() {
        let dingbat = Zoom.Frame(x: 100, y: 100, width: 30, height: 30)
        XCTAssertNil(Zoom.picture(atX: 110, y: 110, in: [dingbat]))
        XCTAssertFalse(Zoom.isZoomable(width: 300, height: 20))
        XCTAssertTrue(Zoom.isZoomable(width: 44, height: 44))
    }

    // MARK: Lifting

    func testLiftFollowsTheFingersAboveItsSize() {
        XCTAssertEqual(Zoom.liftZoom(1), 1)
        XCTAssertEqual(Zoom.liftZoom(2.5), 2.5)
    }

    func testLiftGivesALittleBelowItsSizeThenStops() {
        let a = Zoom.liftZoom(0.8), b = Zoom.liftZoom(0.4), c = Zoom.liftZoom(0.01)
        XCTAssertLessThan(a, 1)
        XCTAssertGreaterThan(a, 0.8)
        XCTAssertLessThan(b, a)
        XCTAssertGreaterThan(c, exp(-Zoom.shrinkStretch) - 0.0001)
    }

    func testLetGoNearItsSizeGoesBack() {
        XCTAssertFalse(Zoom.staysOpen(zoom: 1.1, velocity: 0))
        XCTAssertFalse(Zoom.staysOpen(zoom: 0.8, velocity: 0))
    }

    func testLetGoBiggerStaysOpen() {
        XCTAssertTrue(Zoom.staysOpen(zoom: 1.3, velocity: 0))
        XCTAssertTrue(Zoom.staysOpen(zoom: 3, velocity: 0.5))
    }

    func testAQuickSpreadOpensAndAQuickPinchCloses() {
        XCTAssertTrue(Zoom.staysOpen(zoom: 1.05, velocity: 2))
        XCTAssertFalse(Zoom.staysOpen(zoom: 2, velocity: -2))
    }

    func testBackdropFadesInWithTheZoom() {
        XCTAssertEqual(Zoom.backdrop(zoom: 1), 0)
        XCTAssertEqual(Zoom.backdrop(zoom: 0.8), 0)
        XCTAssertEqual(Zoom.backdrop(zoom: 1.25), 0.5, accuracy: 0.0001)
        XCTAssertEqual(Zoom.backdrop(zoom: 3), 1)
    }

    // MARK: Viewer

    func testFitUsesTheSideThatReachesTheEdgeFirst() {
        let wide = Zoom.fit(width: 300, height: 200, inWidth: 400, height: 800)
        XCTAssertEqual(wide.width, 400, accuracy: 0.0001)
        XCTAssertEqual(wide.height, 266.6667, accuracy: 0.001)
        let tall = Zoom.fit(width: 100, height: 400, inWidth: 400, height: 800)
        XCTAssertEqual(tall.height, 800, accuracy: 0.0001)
        XCTAssertEqual(tall.width, 200, accuracy: 0.0001)
    }

    func testDoubleTapZoomsInThenBack() {
        XCTAssertEqual(Zoom.viewerDoubleTap(from: 1), Zoom.viewerDoubleTapZoom)
        XCTAssertEqual(Zoom.viewerDoubleTap(from: 2), 1)
    }

    func testSettledFrameKeepsSizeAndSlidesInside() {
        // Fit width 400 on a 400 x 800 screen; drawn at 2x, hanging off
        // the left edge by more than its travel.
        let drawn = Zoom.Frame(x: 100, y: 200, width: 800, height: 533)
        let settled = Zoom.settledViewerFrame(drawn, fitWidth: 400, screenWidth: 400, screenHeight: 800)
        XCTAssertEqual(settled.width, 800, accuracy: 0.001)
        XCTAssertEqual(settled.x, 0, accuracy: 0.001) // slid back to the edge
        XCTAssertEqual(settled.y, (800 - 533) / 2, accuracy: 0.001) // shorter than the screen: centered
    }

    func testSettledFrameEasesBackToTheMostZoom() {
        let drawn = Zoom.Frame(x: -1000, y: -1000, width: 2400, height: 1600)
        let settled = Zoom.settledViewerFrame(drawn, fitWidth: 400, screenWidth: 400, screenHeight: 800)
        XCTAssertEqual(settled.width, 1600, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(settled.x, 400 - 1600 - 0.001)
        XCTAssertLessThanOrEqual(settled.x, 0.001)
    }

    func testSwipeDownCloses() {
        XCTAssertTrue(Zoom.swipeCloses(dy: 120, velocity: 0))
        XCTAssertTrue(Zoom.swipeCloses(dy: 30, velocity: 1000))
        XCTAssertFalse(Zoom.swipeCloses(dy: 40, velocity: 200))
        XCTAssertFalse(Zoom.swipeCloses(dy: -200, velocity: -1000))
    }

    // MARK: Apple TV

    func testTVFirstViewFitsABigPicture() {
        XCTAssertEqual(Zoom.tvFirstScale(width: 3840, height: 2160, screenWidth: 1920, screenHeight: 1080), 0.5)
        XCTAssertEqual(Zoom.tvFirstScale(width: 1000, height: 2160, screenWidth: 1920, screenHeight: 1080), 0.5)
    }

    func testTVFirstViewNeverBlowsUpASmallPicture() {
        XCTAssertEqual(Zoom.tvFirstScale(width: 400, height: 300, screenWidth: 1920, screenHeight: 1080), 1)
    }

    func testTVClicksStepAndGoRound() {
        XCTAssertEqual(Zoom.tvSteps, [1, 1.5, 2])
        XCTAssertEqual(Zoom.tvNextStep(after: 0), 1)
        XCTAssertEqual(Zoom.tvNextStep(after: 1), 2)
        XCTAssertEqual(Zoom.tvNextStep(after: 2), 0)
    }

    func testTVLeftAndRightPickOtherPictures() {
        XCTAssertEqual(Zoom.tvPicture(after: 0, forward: true, count: 3), 1)
        XCTAssertNil(Zoom.tvPicture(after: 2, forward: true, count: 3))
        XCTAssertNil(Zoom.tvPicture(after: 0, forward: false, count: 3))
        XCTAssertEqual(Zoom.tvPicture(after: 2, forward: false, count: 3), 1)
    }
}
