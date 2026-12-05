import XCTest
@testable import MangaCore

/// Pinch zoom anchored on the fingers, like Photos (John, 2026-12-02:
/// "it should zoom to the area that are pinched instead of still zooming
/// in to the middle").
final class PinchZoomTests: XCTestCase {
    /// An upright iPhone and a page that fills its width (Fit Screen).
    private let screen = Extent(width: 400, height: 800)
    private let canvas = Extent(width: 400, height: 600)

    private func pinch(at x: Double, _ y: Double, from viewport: PagedViewport = PagedViewport(zoom: 1, x: 0.5, y: 0.5)) -> PinchZoom {
        PinchZoom(start: viewport.transform(canvas: canvas, screen: screen), anchorX: x, anchorY: y)
    }

    private func assertClose(_ a: Double, _ b: Double, _ accuracy: Double = 0.001,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a, b, accuracy: accuracy, file: file, line: line)
    }

    // MARK: Anchoring

    func testThePinchedPointStaysBetweenTheFingers() {
        // Pinch near the top-left corner of the page, not the middle.
        let p = pinch(at: 60, 180)
        let before = p.start.picturePoint(atScreen: 60, 180)
        let raw = p.raw(scale: 2.5, x: 60, y: 180)
        let after = raw.picturePoint(atScreen: 60, 180)
        assertClose(raw.zoom, 2.5)
        assertClose(before.x, after.x)
        assertClose(before.y, after.y)
    }

    func testPinchingACornerDoesNotZoomToTheMiddle() {
        let p = pinch(at: 60, 180)
        let drawn = p.banded(p.raw(scale: 2, x: 60, y: 180), x: 60, y: 180, canvas: canvas, screen: screen)
        let settled = p.settled(drawn, x: 60, y: 180, canvas: canvas, screen: screen)
        // The view moved toward the top-left, not the center (0.5, 0.5).
        XCTAssertLessThan(settled.x, 0.2)
        XCTAssertLessThan(settled.y, 0.2)
        assertClose(settled.zoom, 2)
    }

    func testMovingBothFingersPansWhileZooming() {
        let p = pinch(at: 200, 400)
        let still = p.raw(scale: 2, x: 200, y: 400)
        let moved = p.raw(scale: 2, x: 150, y: 350)
        // The picture follows the fingers: moved 50 points right and down on screen.
        assertClose(moved.x - still.x, 50)
        assertClose(moved.y - still.y, 50)
        let point = p.start.picturePoint(atScreen: 200, 400)
        let under = moved.picturePoint(atScreen: 150, 350)
        assertClose(point.x, under.x)
        assertClose(point.y, under.y)
    }

    func testZoomingOutAnchorsOnTheFingersToo() {
        let zoomed = PagedViewport(zoom: 3, x: 0.2, y: 0.7)
        let p = pinch(at: 300, 100, from: zoomed)
        let before = p.start.picturePoint(atScreen: 300, 100)
        let raw = p.raw(scale: 0.8, x: 300, y: 100)
        let drawn = p.banded(raw, x: 300, y: 100, canvas: canvas, screen: screen)
        // Well inside the edges, so nothing is banded and the point stays put.
        let after = drawn.picturePoint(atScreen: 300, 100)
        assertClose(drawn.zoom, 2.4)
        assertClose(before.x, after.x)
        assertClose(before.y, after.y)
    }

    func testARebaseWhenAFingerChangesDoesNotJump() {
        let p = pinch(at: 200, 400)
        let current = p.raw(scale: 1.8, x: 220, y: 380)
        // A third finger lands: the midpoint jumps to (260, 420).
        // UIKit's scale jumps too when the finger count changes.
        let r = p.rebased(oldScale: 1.8, oldX: 220, oldY: 380, newScale: 1.5, newX: 260, newY: 420)
        let after = r.raw(scale: 1.5, x: 260, y: 420)
        assertClose(after.zoom, current.zoom)
        assertClose(after.x, current.x)
        assertClose(after.y, current.y)
        // ...and spreading further keeps working from there.
        XCTAssertGreaterThan(r.raw(scale: 2, x: 260, y: 420).zoom, current.zoom)
    }

    func testTheRecognizerScaleIsRelativeToTheStart() {
        let p = PinchZoom(start: PagedViewport().transform(canvas: canvas, screen: screen),
                          anchorX: 200, anchorY: 400, baseScale: 1.5)
        assertClose(p.raw(scale: 3, x: 200, y: 400).zoom, 2)
    }

    // MARK: Rubber band

    func testZoomIsUntouchedInsideTheLimits() {
        assertClose(PinchZoom.bandedZoom(1, max: 4), 1)
        assertClose(PinchZoom.bandedZoom(2.7, max: 4), 2.7)
        assertClose(PinchZoom.bandedZoom(4, max: 4), 4)
    }

    func testZoomStretchesPastTheMostButSlows() {
        let a = PinchZoom.bandedZoom(5, max: 4)
        let b = PinchZoom.bandedZoom(8, max: 4)
        let c = PinchZoom.bandedZoom(1000, max: 4)
        XCTAssertGreaterThan(a, 4)
        XCTAssertLessThan(a, 5)
        XCTAssertGreaterThan(b, a)
        XCTAssertLessThan(b - a, a - 4 + 1)
        XCTAssertLessThan(c, 4 * exp(PinchZoom.zoomStretchIn))
    }

    func testZoomStretchesBelowFitButNeverFar() {
        let a = PinchZoom.bandedZoom(0.8, max: 4)
        let b = PinchZoom.bandedZoom(0.01, max: 4)
        XCTAssertLessThan(a, 1)
        XCTAssertGreaterThan(a, 0.8)
        XCTAssertGreaterThan(b, exp(-PinchZoom.zoomStretchOut))
        XCTAssertLessThan(b, a)
    }

    func testPanStretchesPastAnEdgeWithResistance() {
        // Zoomed 2x on a 400-wide screen: 400 points of travel.
        assertClose(PinchZoom.bandedOffset(150, canvasLen: 400, screenLen: 400, zoom: 2), 150)
        let past = PinchZoom.bandedOffset(-100, canvasLen: 400, screenLen: 400, zoom: 2)
        XCTAssertLessThan(past, 0)
        XCTAssertGreaterThan(past, -100)
        let farPast = PinchZoom.bandedOffset(500, canvasLen: 400, screenLen: 400, zoom: 2)
        XCTAssertGreaterThan(farPast, 400)
        XCTAssertLessThan(farPast, 500)
        // Never more than a screen, however far the fingers go.
        XCTAssertLessThan(PinchZoom.bandedOffset(-1e6, canvasLen: 400, screenLen: 400, zoom: 2), 0)
        XCTAssertGreaterThan(PinchZoom.bandedOffset(-1e6, canvasLen: 400, screenLen: 400, zoom: 2), -400)
    }

    func testAPictureNarrowerThanTheScreenIsPulledTowardTheCenter() {
        // 600 tall at 1x on an 800-tall screen: centered at -100.
        assertClose(PinchZoom.bandedOffset(-100, canvasLen: 600, screenLen: 800, zoom: 1), -100)
        let up = PinchZoom.bandedOffset(-200, canvasLen: 600, screenLen: 800, zoom: 1)
        XCTAssertLessThan(up, -100)
        XCTAssertGreaterThan(up, -200)
    }

    // MARK: Settling

    func testLettingGoPastTheMostSettlesAtTheMostAroundTheFingers() {
        let p = pinch(at: 100, 250)
        let raw = p.raw(scale: 6, x: 100, y: 250)
        let drawn = p.banded(raw, x: 100, y: 250, canvas: canvas, screen: screen)
        XCTAssertGreaterThan(drawn.zoom, ReaderTouch.maxZoom)
        let settled = p.settled(drawn, x: 100, y: 250, canvas: canvas, screen: screen)
        assertClose(settled.zoom, ReaderTouch.maxZoom)
        // Still around the pinched point (left of and above the middle).
        XCTAssertLessThan(settled.x, 0.5)
        XCTAssertLessThan(settled.y, 0.5)
    }

    func testLettingGoJustPastFitGoesBackToFit() {
        let p = pinch(at: 300, 600)
        let drawn = p.banded(p.raw(scale: 1.15, x: 300, y: 600), x: 300, y: 600, canvas: canvas, screen: screen)
        assertClose(p.settled(drawn, x: 300, y: 600, canvas: canvas, screen: screen).zoom, 1)
    }

    func testLettingGoBelowFitGoesBackToFit() {
        let p = pinch(at: 200, 400)
        let drawn = p.banded(p.raw(scale: 0.5, x: 200, y: 400), x: 200, y: 400, canvas: canvas, screen: screen)
        XCTAssertLessThan(drawn.zoom, 1)
        let settled = p.settled(drawn, x: 200, y: 400, canvas: canvas, screen: screen)
        XCTAssertEqual(settled.isZoomed, false)
    }

    func testLettingGoPastAnEdgeSettlesOnTheEdge() {
        let p = pinch(at: 200, 400, from: PagedViewport(zoom: 2, x: 0, y: 0.5))
        // Drag both fingers right: past the left edge.
        let raw = p.raw(scale: 1, x: 350, y: 400)
        let drawn = p.banded(raw, x: 350, y: 400, canvas: canvas, screen: screen)
        XCTAssertLessThan(drawn.x, 0)
        let settled = p.settled(drawn, x: 350, y: 400, canvas: canvas, screen: screen)
        assertClose(settled.x, 0)
        assertClose(settled.zoom, 2)
    }

    // MARK: Transform and viewport

    func testViewportRoundTripsThroughATransform() {
        let tall = Extent(width: 400, height: 1200)
        for v in [PagedViewport(zoom: 1, x: 0.5, y: 0.3), PagedViewport(zoom: 2.5, x: 0.1, y: 0.9),
                  PagedViewport(zoom: 4, x: 1, y: 0)] {
            let back = PagedViewport(v.transform(canvas: tall, screen: screen), canvas: tall, screen: screen)
            assertClose(back.zoom, v.zoom)
            assertClose(back.x, v.x)
            assertClose(back.y, v.y)
        }
    }

    func testTransformMatchesTheDrawnOffset() {
        let v = PagedViewport(zoom: 2, x: 0.25, y: 0.75)
        let t = v.transform(canvas: canvas, screen: screen)
        let o = v.offset(canvas: canvas, screen: screen, scale: 1)
        assertClose(t.x, o.x, 0.5)
        assertClose(t.y, o.y, 0.5)
    }
}
