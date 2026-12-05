import XCTest
@testable import MangaCore

final class PageSwipeTests: XCTestCase {
    private let width = 400.0
    private var pitch: Double { PageSwipe.pitch(width: width) }

    // MARK: Gap

    func testNeighborSitsAGapAway() {
        XCTAssertEqual(PageSwipe.pitch(width: 400), 420)
        // Dragged 30 left: the right neighbor's left edge is 20 past the
        // current spread's right edge (370 + 20).
        XCTAssertEqual(PageSwipe.neighborX(offset: -30, width: 400), 390)
        XCTAssertEqual(PageSwipe.neighborX(offset: 30, width: 400), -390)
        // The gap is the same on every width (nitpick: one gap app-wide).
        for w in [402.0, 874, 744, 1133, 1032, 1376] {
            let neighbor = PageSwipe.neighborX(offset: -1, width: w)
            XCTAssertEqual(neighbor - (-1 + w), PageSwipe.gap, accuracy: 1e-9)
        }
    }

    func testShowingAndTarget() {
        XCTAssertEqual(PageSwipe.showing(offset: -1), .right)
        XCTAssertEqual(PageSwipe.showing(offset: 1), .left)
        XCTAssertNil(PageSwipe.showing(offset: 0))
        XCTAssertEqual(PageSwipe.target(.right, width: width), -pitch)
        XCTAssertEqual(PageSwipe.target(.left, width: width), pitch)
    }

    // MARK: Release

    func testSlowDragTurnsPastTheDistance() {
        XCTAssertEqual(PageSwipe.release(offset: -80, dx: -80, velocity: -50, width: width), .right)
        XCTAssertEqual(PageSwipe.release(offset: 80, dx: 80, velocity: 50, width: width), .left)
        XCTAssertNil(PageSwipe.release(offset: -60, dx: -60, velocity: -50, width: width))
    }

    func testFlickTurnsTheWayItWasFlung() {
        XCTAssertEqual(PageSwipe.release(offset: -30, dx: -30, velocity: -900, width: width), .right)
        // Too short to be a flick: a tap that jittered.
        XCTAssertNil(PageSwipe.release(offset: -10, dx: -10, velocity: -900, width: width))
    }

    func testFlickBackCancels() {
        // Pulled far left, then flung back right: slide back, don't turn.
        XCTAssertNil(PageSwipe.release(offset: -200, dx: -200 + 30, velocity: 900, width: width))
    }

    func testNextFlickOfAQuickRunGoesOn() {
        // The previous turn was caught past halfway: the new spread is
        // drawn 100 right of its place (the old one peeks in on the left).
        // A flick left goes on to the next spread, not back to this one.
        XCTAssertEqual(PageSwipe.release(offset: 100 - 40, dx: -40, velocity: -1200, width: width), .right)
    }

    func testReleaseIgnoresBadInput() {
        XCTAssertNil(PageSwipe.release(offset: -200, dx: -200, velocity: -900, width: 0))
        XCTAssertNil(PageSwipe.release(offset: .nan, dx: -200, velocity: -900, width: width))
    }

    // MARK: Interrupt

    func testCatchPastHalfwayTurnsNow() {
        // Sliding toward the right neighbor (target -420), caught at -300:
        // the turn happens and the new spread is held 120 right of its place.
        let caught = PageSwipe.interrupt(offset: -300, pending: .right, width: width)
        XCTAssertEqual(caught.turn, .right)
        XCTAssertEqual(caught.offset, 120)
        // Nothing moves: the old spread, now the left neighbor, is drawn
        // where it was.
        XCTAssertEqual(PageSwipe.neighborX(offset: caught.offset, width: width), -300)
    }

    func testCatchEarlyKeepsTheOldSpread() {
        let caught = PageSwipe.interrupt(offset: -100, pending: .right, width: width)
        XCTAssertNil(caught.turn)
        XCTAssertEqual(caught.offset, -100)
    }

    func testCatchSlidingBackKeepsTheSpread() {
        let caught = PageSwipe.interrupt(offset: 50, pending: nil, width: width)
        XCTAssertNil(caught.turn)
        XCTAssertEqual(caught.offset, 50)
    }

    func testCatchTowardLeft() {
        let caught = PageSwipe.interrupt(offset: 400, pending: .left, width: width)
        XCTAssertEqual(caught.turn, .left)
        XCTAssertEqual(caught.offset, -20)
    }

    // MARK: Drag release

    func testDragReleaseIsNotATap() {
        let points = [(x: 160.0, y: 400.0), (x: 200.0, y: 400.0)]
        // Where it ended, late (held back by the double-tap zones).
        XCTAssertTrue(PageSwipe.isDragRelease(tapX: 200, tapY: 402, dragPoints: points, secondsSinceDrag: 0.35))
        // Where it started (a tap gesture that reports the touch-down point).
        XCTAssertTrue(PageSwipe.isDragRelease(tapX: 162, tapY: 398, dragPoints: points, secondsSinceDrag: 0.1))
        // A new tap elsewhere right after a swipe still counts.
        XCTAssertFalse(PageSwipe.isDragRelease(tapX: 370, tapY: 400, dragPoints: points, secondsSinceDrag: 0.1))
        // The same spot, later, counts.
        XCTAssertFalse(PageSwipe.isDragRelease(tapX: 200, tapY: 400, dragPoints: points, secondsSinceDrag: 0.7))
        XCTAssertFalse(PageSwipe.isDragRelease(tapX: 200, tapY: 400, dragPoints: [], secondsSinceDrag: 0.1))
        XCTAssertFalse(PageSwipe.isDragRelease(tapX: 200, tapY: 400, dragPoints: points, secondsSinceDrag: .nan))
    }

    // MARK: Spring

    private func run(_ spring: inout SwipeSpring, seconds: Double, fps: Double = 120) -> [Double] {
        var positions: [Double] = []
        var t = 0.0
        while t < seconds {
            spring.advance(1 / fps)
            positions.append(spring.position)
            t += 1 / fps
        }
        return positions
    }

    func testSpringArrivesWithoutPassingItsPlace() {
        var spring = SwipeSpring(position: -100, velocity: 0, target: -420)
        let positions = run(&spring, seconds: 1)
        XCTAssertTrue(spring.isAtRest)
        XCTAssertEqual(spring.position, -420)
        XCTAssertTrue(positions.allSatisfy { $0 >= -420 }, "overshot")
        // Steadily on its way: never moves backward.
        XCTAssertTrue(zip(positions, positions.dropFirst()).allSatisfy { $0 >= $1 })
    }

    func testSpringSettlesInAboutTheResponse() {
        var spring = SwipeSpring(position: 0, velocity: 0, target: -420)
        _ = run(&spring, seconds: 0.25)
        // Most of the way there in under a response...
        XCTAssertLessThan(spring.position, -400)
        _ = run(&spring, seconds: 0.5)
        XCTAssertTrue(spring.isAtRest)
    }

    func testFastFlickCarriesButNeverOvershoots() {
        var spring = SwipeSpring(position: -50, velocity: -20_000, target: -420)
        // Capped to the speed that just reaches the target.
        XCTAssertEqual(spring.velocity, -SwipeSpring.omega * 370, accuracy: 1e-6)
        let positions = run(&spring, seconds: 1)
        XCTAssertTrue(positions.allSatisfy { $0 >= -420 })
        XCTAssertTrue(spring.isAtRest)
    }

    func testSlowFingerSpeedIsKept() {
        let spring = SwipeSpring(position: -50, velocity: -300, target: -420)
        XCTAssertEqual(spring.velocity, -300)
    }

    func testFlingAwayComesBackWithoutOvershoot() {
        // Released moving right while sliding back to rest at 0 from -80:
        // it carries on a little, then comes back, never past 0 the other way.
        var spring = SwipeSpring(position: -80, velocity: -400, target: 0)
        let positions = run(&spring, seconds: 1)
        XCTAssertTrue(positions.allSatisfy { $0 <= 0 })
        XCTAssertTrue(spring.isAtRest)
    }

    func testSpringIgnoresBadInput() {
        var spring = SwipeSpring(position: .nan, velocity: .infinity, target: 0)
        XCTAssertTrue(spring.isAtRest)
        XCTAssertTrue(spring.advance(.nan))
        var other = SwipeSpring(position: -10, velocity: 0, target: 0)
        XCTAssertFalse(other.advance(-1))
        XCTAssertEqual(other.position, -10)
    }
}
