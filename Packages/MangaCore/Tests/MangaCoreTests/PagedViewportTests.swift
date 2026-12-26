import XCTest
@testable import MangaCore

final class PagedViewportTests: XCTestCase {
    private let screen = Extent(width: 1920, height: 1080)
    private let tall = PageSize(width: 400, height: 600)

    // MARK: Fit modes

    func testFitScreenMatchesSpreadFrames() {
        let sizes: [PageSize?] = [PageSize(width: 777, height: 1111), PageSize(width: 701, height: 1093)]
        let canvas = SpreadGeometry.canvas(for: sizes, in: 1920, 1080, fit: .screen, scale: 2)
        XCTAssertEqual(canvas.frames, SpreadGeometry.frames(for: sizes, in: 1920, 1080, scale: 2))
        XCTAssertEqual(canvas.size, screen)
    }

    func testFitWidthMakesATallCanvas() {
        let canvas = SpreadGeometry.canvas(for: [tall], in: 1920, 1080, fit: .width)
        XCTAssertEqual(canvas.size, Extent(width: 1920, height: 2880))
        XCTAssertEqual(canvas.frames, [PageFrame(x: 0, y: 0, width: 1920, height: 2880)])
    }

    func testFitWidthOnAWideSpreadIsCentered() {
        let canvas = SpreadGeometry.canvas(for: [PageSize(width: 3000, height: 1000)], in: 1920, 1080, fit: .width)
        XCTAssertEqual(canvas.size, screen)
        XCTAssertEqual(canvas.frames, [PageFrame(x: 0, y: 220, width: 1920, height: 640)])
    }

    func testFitHeightMakesAWideCanvasForSpreads() {
        let wide = PageSize(width: 900, height: 600)
        let canvas = SpreadGeometry.canvas(for: [wide, wide], in: 1920, 1080, fit: .height, scale: 2)
        XCTAssertEqual(canvas.size, Extent(width: 3240, height: 1080))
        XCTAssertEqual(canvas.frames[0], PageFrame(x: 0, y: 0, width: 1620, height: 1080))
        XCTAssertEqual(canvas.frames[1].x, 1620)   // still touching
    }

    func testFitHeightOnATallPageIsLikeFitScreen() {
        let canvas = SpreadGeometry.canvas(for: [tall], in: 1920, 1080, fit: .height)
        XCTAssertEqual(canvas.size, screen)
        XCTAssertEqual(canvas.frames, [PageFrame(x: 600, y: 0, width: 720, height: 1080)])
    }

    func testFitWidthTwoPagesStaySeamless() {
        let sizes: [PageSize?] = [PageSize(width: 777, height: 1111), PageSize(width: 701, height: 1093)]
        let frames = SpreadGeometry.canvas(for: sizes, in: 1920, 1080, fit: .width, scale: 2).frames
        XCTAssertLessThanOrEqual(frames[0].x, 1)
        XCTAssertEqual(frames[0].x + frames[0].width, frames[1].x, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(frames[1].x + frames[1].width, 1920)
        XCTAssertEqual(frames[0].height, frames[1].height)
    }

    // MARK: Fold (iPhone Duo held open wide: 951 x 669 pt at 3x)

    func testSpreadMeetsAtTheFoldWhateverThePageShapes() {
        let narrow = PageSize(width: 690, height: 1000), broad = PageSize(width: 740, height: 1000)
        for fit in PageFit.allCases {
            let canvas = SpreadGeometry.canvas(for: [narrow, broad], in: 951, 669, fit: fit, scale: 3,
                                               fold: SpreadFold(loneSide: .right))
            let (l, r) = (canvas.frames[0], canvas.frames[1])
            XCTAssertEqual(l.x + l.width, r.x, accuracy: 1e-9, "touching, \(fit)")
            XCTAssertEqual(r.x, canvas.size.width / 2, accuracy: 0.34, "on the fold, \(fit)")
            XCTAssertEqual(l.height, r.height)
            // Zoom and pan center this extent, so the fold stays put.
            XCTAssertEqual(canvas.contentOrigin.x + canvas.content.width / 2, canvas.size.width / 2, accuracy: 1e-9)
        }
    }

    func testBentScreenOpensAGapAndKeepsPagesOnTheirHalves() {
        let page = PageSize(width: 703, height: 1000)
        let frames = SpreadGeometry.canvas(for: [page, page], in: 951, 669, fit: .screen, scale: 3,
                                           fold: SpreadFold(gap: 24, loneSide: .right)).frames
        XCTAssertEqual(frames[1].x - (frames[0].x + frames[0].width), 24, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(frames[0].x, 0)
        XCTAssertLessThanOrEqual(frames[1].x + frames[1].width, 951)
    }

    func testAPageAloneSitsOnItsOwnHalf() {
        XCTAssertEqual(SpreadFold.loneSide(page: 0, direction: .leftToRight), .right)
        XCTAssertEqual(SpreadFold.loneSide(page: 0, direction: .rightToLeft), .left)
        XCTAssertEqual(SpreadFold.loneSide(page: 9, direction: .leftToRight), .left)
        XCTAssertEqual(SpreadFold.loneSide(page: 9, direction: .rightToLeft), .right)
        let left = SpreadGeometry.canvas(for: [tall], in: 951, 669, fit: .screen, scale: 3,
                                         fold: SpreadFold(loneSide: .left)).frames[0]
        XCTAssertEqual(left.x + left.width, 475.5, accuracy: 0.34)
    }

    func testEmptyCanvas() {
        XCTAssertEqual(SpreadGeometry.canvas(for: [], in: 100, 50, fit: .width).frames, [])
    }

    // MARK: Viewport

    func testTravelAndOffset() {
        let canvas = Extent(width: 1920, height: 2880)
        let v = PagedViewport(zoom: 1, x: 0.5, y: 0.5)
        XCTAssertEqual(v.travel(canvas: canvas, screen: screen), Extent(width: 0, height: 1800))
        let o = v.offset(canvas: canvas, screen: screen)
        XCTAssertEqual(o.x, 0)
        XCTAssertEqual(o.y, 900)
    }

    func testPanningClampsAtEdges() {
        let canvas = Extent(width: 1920, height: 2880)
        var v = PagedViewport.start(.rightToLeft)
        XCTAssertFalse(v.canPan(.up, canvas: canvas, screen: screen))
        XCTAssertTrue(v.canPan(.down, canvas: canvas, screen: screen))
        XCTAssertFalse(v.canPan(.left, canvas: canvas, screen: screen))
        v = v.panned(.down, step: 0.8, canvas: canvas, screen: screen)
        XCTAssertEqual(v.y, 864.0 / 1800, accuracy: 1e-9)
        v = v.panned(.down, step: 0.8, canvas: canvas, screen: screen)
        v = v.panned(.down, step: 0.8, canvas: canvas, screen: screen)
        XCTAssertEqual(v.y, 1)
        XCTAssertFalse(v.canPan(.down, canvas: canvas, screen: screen))
    }

    func testZoomKeepsTheCenter() {
        let v = PagedViewport(zoom: 1, x: 0.5, y: 0.5).zoomed(to: 2, canvas: screen, screen: screen)
        XCTAssertEqual(v.zoom, 2)
        XCTAssertEqual(v.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(v.y, 0.5, accuracy: 1e-9)
        XCTAssertEqual(v.travel(canvas: screen, screen: screen), Extent(width: 1920, height: 1080))
        // Zooming back out returns to an unpannable view.
        let out = v.zoomed(to: 1, canvas: screen, screen: screen)
        XCTAssertFalse(out.isZoomed)
        XCTAssertEqual(out.travel(canvas: screen, screen: screen), .zero)
    }

    func testZoomFromAPannedViewKeepsWhatWasCentered() {
        // Fit width, scrolled to the bottom: the bottom stays in view at 2×.
        let canvas = Extent(width: 1920, height: 2880)
        let v = PagedViewport(zoom: 1, x: 0.5, y: 1).zoomed(to: 2, canvas: canvas, screen: screen)
        // Center was at canvas y 2340 of 2880; at 2× that's 4680 of 5760.
        let o = v.offset(canvas: canvas, screen: screen)
        XCTAssertEqual(o.y + 540, 4680, accuracy: 1)
        XCTAssertEqual(o.x + 960, 1920, accuracy: 1)
    }

    func testStartAndEndFollowReadingDirection() {
        XCTAssertEqual(PagedViewport.start(.rightToLeft), PagedViewport(zoom: 1, x: 1, y: 0))
        XCTAssertEqual(PagedViewport.start(.leftToRight), PagedViewport(zoom: 1, x: 0, y: 0))
        XCTAssertEqual(PagedViewport.end(.rightToLeft), PagedViewport(zoom: 1, x: 0, y: 1))
        XCTAssertEqual(PagedViewport.end(.leftToRight), PagedViewport(zoom: 1, x: 1, y: 1))
    }

    // MARK: Remote

    private func action(_ press: PanDirection, _ v: PagedViewport, canvas: Extent? = nil,
                        _ direction: ReadingDirection = .rightToLeft) -> PagedRemoteAction {
        PagedRemote.action(for: press, viewport: v, canvas: canvas ?? screen, screen: screen, direction: direction)
    }

    func testFitScreenTurnsAndOpensMenu() {
        let v = PagedViewport.start(.rightToLeft)
        XCTAssertEqual(action(.left, v), .turn(.left))
        XCTAssertEqual(action(.right, v), .turn(.right))
        XCTAssertEqual(action(.down, v), .openMenu)
        XCTAssertEqual(action(.up, v), PagedRemoteAction.none)
    }

    func testFitWidthScrollsDownBeforeTurning() {
        let canvas = Extent(width: 1920, height: 2880)
        let top = PagedViewport.start(.rightToLeft)
        // Forward (left in right-to-left) scrolls down first.
        guard case .pan(let next) = action(.left, top, canvas: canvas) else { return XCTFail() }
        XCTAssertGreaterThan(next.y, 0)
        // Backward at the top turns back.
        XCTAssertEqual(action(.right, top, canvas: canvas), .turn(.right))
        // At the bottom forward turns, backward scrolls up, down does nothing.
        let bottom = PagedViewport(zoom: 1, x: 0.5, y: 1)
        XCTAssertEqual(action(.left, bottom, canvas: canvas), .turn(.left))
        guard case .pan(let up) = action(.right, bottom, canvas: canvas) else { return XCTFail() }
        XCTAssertLessThan(up.y, 1)
        XCTAssertEqual(action(.down, bottom, canvas: canvas), PagedRemoteAction.none)
        guard case .pan = action(.down, top, canvas: canvas) else { return XCTFail() }
    }

    func testZoomedPagePansSidewaysThenTurnsAtTheEdge() {
        // 2× on a screen-sized canvas, right to left, starting top right.
        var v = PagedViewport.start(.rightToLeft).zoomed(to: 2, canvas: screen, screen: screen)
        v.x = 1; v.y = 0
        guard case .pan(let a) = action(.left, v) else { return XCTFail() }
        XCTAssertLessThan(a.x, 1)
        XCTAssertEqual(a.y, 0)
        // At the left edge of the top half, forward turns the page; it
        // doesn't drop down a row.
        XCTAssertEqual(action(.left, PagedViewport(zoom: 2, x: 0, y: 0)), .turn(.left))
        XCTAssertEqual(action(.left, PagedViewport(zoom: 2, x: 0, y: 0.4)), .turn(.left))
        // Backward at the right edge turns back, wherever it is vertically.
        XCTAssertEqual(action(.right, PagedViewport(zoom: 2, x: 1, y: 0.6)), .turn(.right))
        // Away from the edge it still pans.
        guard case .pan(let back) = action(.right, PagedViewport(zoom: 2, x: 0, y: 0)) else { return XCTFail() }
        XCTAssertGreaterThan(back.x, 0)
        XCTAssertEqual(back.y, 0)
        // Up and down pan; zoomed, down at the bottom never opens the menu.
        guard case .pan(let down) = action(.down, PagedViewport(zoom: 2, x: 0, y: 0)) else { return XCTFail() }
        XCTAssertGreaterThan(down.y, 0)
        XCTAssertEqual(action(.down, PagedViewport(zoom: 2, x: 0, y: 1)), PagedRemoteAction.none)
    }

    func testFitHeightTurnsAtTheSideEdge() {
        // A spread wider than the screen at Fit Height: no vertical travel.
        let canvas = Extent(width: 3000, height: screen.height)
        XCTAssertEqual(action(.left, PagedViewport(zoom: 1, x: 0, y: 0), canvas: canvas), .turn(.left))
        guard case .pan = action(.left, PagedViewport(zoom: 1, x: 1, y: 0), canvas: canvas) else { return XCTFail() }
    }

    func testLeftToRightZoomPansRightFirst() {
        let v = PagedViewport(zoom: 2, x: 0, y: 0)
        guard case .pan(let a) = action(.right, v, .leftToRight) else { return XCTFail() }
        XCTAssertGreaterThan(a.x, 0)
        XCTAssertEqual(action(.right, PagedViewport(zoom: 2, x: 1, y: 1), .leftToRight), .turn(.right))
    }

    // MARK: Keep Zoom

    func testAPageTurnResetsTheZoomByDefault() {
        let zoomed = PagedViewport(zoom: 2, x: 0.3, y: 0.7)
        XCTAssertEqual(PagedViewport.arriving(forward: true, direction: .rightToLeft, from: zoomed, keepZoom: false),
                       .start(.rightToLeft))
        XCTAssertEqual(PagedViewport.arriving(forward: false, direction: .rightToLeft, from: zoomed, keepZoom: false),
                       .end(.rightToLeft))
    }

    func testKeepZoomOpensTheNextPageZoomedAtItsStart() {
        let zoomed = PagedViewport(zoom: 2, x: 0, y: 1)
        // Manga: reading starts top right, and ends bottom left.
        XCTAssertEqual(PagedViewport.arriving(forward: true, direction: .rightToLeft, from: zoomed, keepZoom: true),
                       PagedViewport(zoom: 2, x: 1, y: 0))
        XCTAssertEqual(PagedViewport.arriving(forward: false, direction: .rightToLeft, from: zoomed, keepZoom: true),
                       PagedViewport(zoom: 2, x: 0, y: 1))
        XCTAssertEqual(PagedViewport.arriving(forward: true, direction: .leftToRight, from: zoomed, keepZoom: true),
                       PagedViewport(zoom: 2, x: 0, y: 0))
    }

    func testKeepZoomDoesNothingWhenThePageWasNotZoomed() {
        let fit = PagedViewport(zoom: 1, x: 0.5, y: 0.5)
        XCTAssertEqual(PagedViewport.arriving(forward: true, direction: .rightToLeft, from: fit, keepZoom: true),
                       .start(.rightToLeft))
    }

    // MARK: Touch-surface drag

    func testDragFollowsTheFingerAndClamps() {
        let screen = Extent(width: 1000, height: 500)
        let canvas = Extent(width: 1000, height: 500)
        let v = PagedViewport(zoom: 2, x: 0.5, y: 0.5)   // travel 1000 x 500
        // Finger right 250 pt: the view moves left by a quarter of the travel.
        let right = v.dragged(dx: 250, dy: 0, canvas: canvas, screen: screen)
        XCTAssertEqual(right.x, 0.25, accuracy: 1e-9)
        XCTAssertEqual(right.y, 0.5, accuracy: 1e-9)
        // Finger up 100 pt: the view moves down.
        let up = v.dragged(dx: 0, dy: -100, canvas: canvas, screen: screen)
        XCTAssertEqual(up.y, 0.7, accuracy: 1e-9)
        // Gain scales the move; edges clamp.
        XCTAssertEqual(v.dragged(dx: 250, dy: 0, gain: 2, canvas: canvas, screen: screen).x, 0, accuracy: 1e-9)
        XCTAssertEqual(v.dragged(dx: -5000, dy: 5000, canvas: canvas, screen: screen).x, 1)
        XCTAssertEqual(v.dragged(dx: -5000, dy: 5000, canvas: canvas, screen: screen).y, 0)
        XCTAssertEqual(v.dragged(dx: 0, dy: 0, canvas: canvas, screen: screen).zoom, 2)
    }

    /// Apple TV default (Natural Scrolling off): the view goes the way the
    /// finger goes, the reverse of `testDragFollowsTheFingerAndClamps`.
    func testDragMovesTheViewWithTheFingerWhenNotNatural() {
        let screen = Extent(width: 1000, height: 500)
        let canvas = Extent(width: 1000, height: 500)
        let v = PagedViewport(zoom: 2, x: 0.5, y: 0.5)   // travel 1000 x 500
        // Finger right 250 pt: the view moves right, showing more of the right.
        let right = v.dragged(dx: 250, dy: 0, natural: false, canvas: canvas, screen: screen)
        XCTAssertEqual(right.x, 0.75, accuracy: 1e-9)
        XCTAssertEqual(right.y, 0.5, accuracy: 1e-9)
        // Finger down 100 pt: the view moves down the page.
        let down = v.dragged(dx: 0, dy: 100, natural: false, canvas: canvas, screen: screen)
        XCTAssertEqual(down.y, 0.7, accuracy: 1e-9)
        // Exactly the mirror of the natural drag.
        let natural = v.dragged(dx: 120, dy: -80, gain: 1.5, canvas: canvas, screen: screen)
        let view = v.dragged(dx: 120, dy: -80, gain: 1.5, natural: false, canvas: canvas, screen: screen)
        XCTAssertEqual(natural.x - v.x, -(view.x - v.x), accuracy: 1e-9)
        XCTAssertEqual(natural.y - v.y, -(view.y - v.y), accuracy: 1e-9)
        // Edges still clamp.
        XCTAssertEqual(v.dragged(dx: 5000, dy: -5000, natural: false, canvas: canvas, screen: screen).x, 1)
        XCTAssertEqual(v.dragged(dx: 5000, dy: -5000, natural: false, canvas: canvas, screen: screen).y, 0)
    }

    func testDragOnlyMovesAxesWithRoom() {
        // Fit Width: taller than the screen, no sideways travel.
        let screen = Extent(width: 1000, height: 500)
        let canvas = Extent(width: 1000, height: 1500)
        let v = PagedViewport(zoom: 1, x: 0.5, y: 0)
        XCTAssertTrue(v.canDrag(canvas: canvas, screen: screen))
        let moved = v.dragged(dx: 300, dy: -500, canvas: canvas, screen: screen)
        XCTAssertEqual(moved.x, 0.5)
        XCTAssertEqual(moved.y, 0.5, accuracy: 1e-9)
        XCTAssertFalse(PagedViewport().canDrag(canvas: screen, screen: screen))
    }

    // MARK: Zoom stays on the pages (no side bars)

    func testContentIsThePagesWithoutTheCenteringBands() {
        // A tall page on a wide screen: centered with bars left and right.
        let c = SpreadGeometry.canvas(for: [PageSize(width: 400, height: 600)], in: 1920, 1080, fit: .screen)
        XCTAssertEqual(c.size, Extent(width: 1920, height: 1080))
        XCTAssertEqual(c.content, Extent(width: 720, height: 1080))
        XCTAssertEqual(c.contentOrigin.x, 600)
        XCTAssertEqual(c.contentOrigin.y, 0)
        XCTAssertEqual(SpreadCanvas(frames: [], size: Extent(width: 5, height: 6)).content,
                       Extent(width: 5, height: 6))
    }

    func testZoomedPageNarrowerThanTheScreenStaysCenteredAndOnlyPansVertically() {
        let screen = Extent(width: 1920, height: 1080)
        let page = Extent(width: 720, height: 1080)
        // At 2x the page is 1440 wide: still narrower than the screen.
        let v = PagedViewport(zoom: 1, x: 0, y: 0).zoomed(to: 2, canvas: page, screen: screen)
        XCTAssertEqual(v.travel(canvas: page, screen: screen).width, 0)
        XCTAssertFalse(v.canPan(.left, canvas: page, screen: screen))
        XCTAssertFalse(v.canPan(.right, canvas: page, screen: screen))
        XCTAssertTrue(v.canPan(.down, canvas: page, screen: screen) || v.canPan(.up, canvas: page, screen: screen))
        // Centered: 240 pt of bar each side, never more.
        XCTAssertEqual(v.offset(canvas: page, screen: screen).x, -240)
        // Zooming kept the middle of the page in the middle of the screen.
        XCTAssertEqual(v.y, 0.5, accuracy: 1e-9)
        // A sideways drag doesn't move it.
        XCTAssertEqual(v.dragged(dx: 500, dy: 0, canvas: page, screen: screen).x, v.x)
    }

    func testZoomedPageWiderThanTheScreenStopsAtItsOwnEdges() {
        let screen = Extent(width: 1920, height: 1080)
        let page = Extent(width: 720, height: 1080)
        // At 3x the page is 2160 wide: 240 pt of travel, all of it page.
        let left = PagedViewport(zoom: 3, x: 0, y: 0)
        XCTAssertEqual(left.travel(canvas: page, screen: screen).width, 240)
        XCTAssertEqual(left.offset(canvas: page, screen: screen).x, 0)
        let right = left.dragged(dx: -5000, dy: 0, canvas: page, screen: screen)
        XCTAssertEqual(right.x, 1)
        XCTAssertEqual(right.offset(canvas: page, screen: screen).x, 240)
    }

    func testUnzoomedFitScreenPageIsCenteredLikeBefore() {
        let screen = Extent(width: 1920, height: 1080)
        let page = Extent(width: 720, height: 1080)
        let v = PagedViewport.start(.rightToLeft)
        let o = v.offset(canvas: page, screen: screen)
        // Drawn from its own origin, -(1920-720)/2 puts it where the full
        // canvas put it (600 pt from the left).
        XCTAssertEqual(o.x, -600)
        XCTAssertEqual(o.y, 0)
        XCTAssertFalse(v.canDrag(canvas: page, screen: screen))
    }
}
