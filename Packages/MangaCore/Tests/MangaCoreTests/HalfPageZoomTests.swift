import XCTest
@testable import MangaCore

final class HalfPageZoomTests: XCTestCase {
    private let screen = Extent(width: 1920, height: 1080)
    private let page = PageSize(width: 700, height: 1000)

    private func halves(_ sizes: [PageSize?], _ direction: ReadingDirection) -> (SpreadCanvas, [ZoomRegion]) {
        let canvas = SpreadGeometry.canvas(for: sizes, in: 1920, 1080, fit: .screen)
        return (canvas, HalfPageZoom.regions(frames: canvas.frames, origin: canvas.contentOrigin, direction: direction))
    }

    // MARK: Regions

    func testSinglePageIsTopThenBottom() {
        let (canvas, r) = halves([page], .rightToLeft)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].y, 0)
        // The halves overlap by an eighth of the page around the middle.
        let h = canvas.content.height
        XCTAssertEqual(r[0].height, h * 9 / 16, accuracy: 1e-9)
        XCTAssertEqual(r[1].y, h * 7 / 16, accuracy: 1e-9)
        XCTAssertEqual(r[1].y + r[1].height, h, accuracy: 1e-9)
        XCTAssertEqual(r[0].y + r[0].height - r[1].y, h * HalfPageZoom.overlap, accuracy: 1e-9)
        XCTAssertEqual(r[0].x, r[1].x)
        XCTAssertEqual(r[0].width, canvas.content.width, accuracy: 1e-9)
    }

    func testRightToLeftSpreadIsTopRightBottomRightTopLeftBottomLeft() {
        let (canvas, r) = halves([page, page], .rightToLeft)
        XCTAssertEqual(r.count, 4)
        let mid = canvas.content.width / 2
        let half = canvas.content.height * 7 / 16 // bottom halves start above the middle
        XCTAssertGreaterThanOrEqual(r[0].x, mid - 1); XCTAssertEqual(r[0].y, 0)        // top right
        XCTAssertGreaterThanOrEqual(r[1].x, mid - 1); XCTAssertEqual(r[1].y, half, accuracy: 1e-9) // bottom right
        XCTAssertEqual(r[2].x, 0); XCTAssertEqual(r[2].y, 0)                           // top left
        XCTAssertEqual(r[3].x, 0); XCTAssertEqual(r[3].y, half, accuracy: 1e-9)       // bottom left
    }

    func testLeftToRightSpreadIsTheMirror() {
        let (canvas, r) = halves([page, page], .leftToRight)
        let mid = canvas.content.width / 2
        XCTAssertEqual(r[0].x, 0); XCTAssertEqual(r[0].y, 0)
        XCTAssertEqual(r[1].x, 0); XCTAssertGreaterThan(r[1].y, 0)
        XCTAssertGreaterThanOrEqual(r[2].x, mid - 1); XCTAssertEqual(r[2].y, 0)
        XCTAssertGreaterThanOrEqual(r[3].x, mid - 1); XCTAssertGreaterThan(r[3].y, 0)
    }

    func testAWidePageReadsAsTwoColumns() {
        let (canvas, r) = halves([PageSize(width: 1400, height: 1000)], .rightToLeft)
        XCTAssertEqual(r.count, 4)
        XCTAssertEqual(r[0].x, canvas.content.width / 2, accuracy: 1e-9)  // right column first
        XCTAssertEqual(r[2].x, 0)
    }

    func testRegionsAreInContentCoordinates() {
        // A single page is centered on the screen: regions start at 0, not
        // at the black bar's width.
        let (canvas, r) = halves([page], .leftToRight)
        XCTAssertGreaterThan(canvas.contentOrigin.x, 0)
        XCTAssertEqual(r[0].x, 0)
    }

    // MARK: Viewport

    func testSinglePageHalfZoomsToFillTheHeight() {
        let (canvas, r) = halves([page], .rightToLeft)
        let content = canvas.content
        let top = HalfPageZoom.viewport(for: r[0], canvas: content, screen: screen)
        XCTAssertEqual(top.zoom, 16.0 / 9, accuracy: 0.01) // 9/16 of a 1080-tall page fills 1080
        XCTAssertEqual(top.y, 0, accuracy: 1e-9)
        let bottom = HalfPageZoom.viewport(for: r[1], canvas: content, screen: screen)
        XCTAssertEqual(bottom.y, 1, accuracy: 1e-9)
    }

    func testSpreadHalvesLandOnTheirCorners() {
        let (canvas, r) = halves([page, page], .rightToLeft)
        let content = canvas.content
        let topRight = HalfPageZoom.viewport(for: r[0], canvas: content, screen: screen)
        XCTAssertEqual(topRight.zoom, 16.0 / 9, accuracy: 0.01)
        XCTAssertGreaterThan(topRight.x, 0.5)
        XCTAssertEqual(topRight.y, 0, accuracy: 1e-9)
        let bottomLeft = HalfPageZoom.viewport(for: r[3], canvas: content, screen: screen)
        XCTAssertLessThan(bottomLeft.x, 0.5)
        XCTAssertEqual(bottomLeft.y, 1, accuracy: 1e-9)
    }

    func testZoomStaysInRange() {
        let tiny = ZoomRegion(x: 0, y: 0, width: 10, height: 10)
        XCTAssertEqual(HalfPageZoom.viewport(for: tiny, canvas: screen, screen: screen).zoom, 4)
        let huge = ZoomRegion(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(HalfPageZoom.viewport(for: huge, canvas: screen, screen: screen).zoom, 1.25)
    }

    func testNearestIndexFindsTheHalfOnScreen() {
        let (canvas, r) = halves([page, page], .rightToLeft)
        let content = canvas.content
        for i in r.indices {
            let v = HalfPageZoom.viewport(for: r[i], canvas: content, screen: screen)
            XCTAssertEqual(HalfPageZoom.nearestIndex(to: v, regions: r, canvas: content, screen: screen), i)
        }
    }

    // MARK: Steps

    func testDownStepsThenTurns() {
        XCTAssertEqual(HalfPageZoom.step(down: true, from: 0, count: 4), .region(1))
        XCTAssertEqual(HalfPageZoom.step(down: true, from: 2, count: 4), .region(3))
        XCTAssertEqual(HalfPageZoom.step(down: true, from: 3, count: 4), .nextPage)
        XCTAssertEqual(HalfPageZoom.step(down: true, from: 1, count: 2), .nextPage)
    }

    func testUpStepsBackThenTurnsBack() {
        XCTAssertEqual(HalfPageZoom.step(down: false, from: 3, count: 4), .region(2))
        XCTAssertEqual(HalfPageZoom.step(down: false, from: 0, count: 4), .previousPage)
    }

    // MARK: Setting

    func testZoomChoiceRoundTrip() {
        var s = ReaderSettings()
        XCTAssertEqual(s.zoomChoice(halfPageAvailable: true), .scale(2))
        s = s.with(zoomChoice: .halfPage)
        XCTAssertTrue(s.halfPageZoom)
        XCTAssertEqual(s.zoomScale, 2)   // touch screens still zoom to it
        XCTAssertEqual(s.zoomChoice(halfPageAvailable: true), .halfPage)
        XCTAssertEqual(s.zoomChoice(halfPageAvailable: false), .scale(2))
        s = s.with(zoomChoice: .scale(3))
        XCTAssertFalse(s.halfPageZoom)
        XCTAssertEqual(s.zoomScale, 3)
    }

    func testHalfPageIsSavedAndOlderSavesLoadOff() throws {
        var s = ReaderSettings()
        s.halfPageZoom = true
        let data = try JSONEncoder().encode(s)
        XCTAssertTrue(try JSONDecoder().decode(ReaderSettings.self, from: data).halfPageZoom)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data("{\"zoomScale\": 3}".utf8))
        XCTAssertFalse(old.halfPageZoom)
    }

    func testSeriesWithHalfPageDiffersFromDefault() {
        var series = ReaderSettings()
        series.halfPageZoom = true
        XCTAssertTrue(ReaderMenuItem.zoom.differs(series, from: ReaderSettings()))
    }

    func testChoicesOnlyOfferHalfPageOnTV() {
        XCTAssertEqual(ReaderMenuOptions.zoomChoices(tv: true).last, .halfPage)
        XCTAssertFalse(ReaderMenuOptions.zoomChoices(tv: false).contains(.halfPage))
    }
}
