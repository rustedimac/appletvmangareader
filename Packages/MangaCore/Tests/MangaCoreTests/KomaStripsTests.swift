import XCTest
@testable import MangaCore

final class KomaStripsTests: XCTestCase {
    /// A code-drawn 4-koma page: `strips` columns of four bordered panels
    /// with "art" lines inside, white gutters between. Returns the pixels
    /// and the true gutter rows of each strip, left strip first.
    private func page(strips: Int = 2, w: Int = 360, h: Int = 512, title: Bool = true,
                      heights: [Double] = [1, 1, 1, 1], paper: UInt8 = 255) -> ([UInt8], [[Int]]) {
        var px = [UInt8](repeating: paper, count: w * h)
        func fill(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ v: UInt8) {
            for y in max(0, y0)..<min(h, y1) { for x in max(0, x0)..<min(w, x1) { px[y * w + x] = v } }
        }
        func box(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
            fill(x0, y0, x1, y0 + 2, 0); fill(x0, y1 - 2, x1, y1, 0)
            fill(x0, y0, x0 + 2, y1, 0); fill(x1 - 2, y0, x1, y1, 0)
            // Diagonal-ish art so rows inside a panel carry ink.
            for y in (y0 + 4)..<max(y0 + 4, y1 - 4) { fill(x0 + 4 + (y * 7) % max(1, x1 - x0 - 12), y, x0 + 10 + (y * 7) % max(1, x1 - x0 - 12), y + 1, 60) }
        }
        let margin = 24, gap = 16, gutter = 8
        let sw = (w - 2 * margin - (strips - 1) * gap) / strips
        var truth: [[Int]] = []
        for s in 0..<strips {
            let x0 = margin + s * (sw + gap)
            var y = margin
            if title { box(x0, y, x0 + sw, y + 20); y += 20 + gutter }
            let avail = Double(h - margin - y - 3 * gutter)
            let total = heights.reduce(0, +)
            var cuts: [Int] = []
            for (i, f) in heights.enumerated() {
                let ph = Int(avail * f / total)
                box(x0, y, x0 + sw, y + ph)
                y += ph
                if i < 3 { cuts.append(y + gutter / 2); y += gutter }
            }
            truth.append(cuts)
        }
        return (px, truth)
    }

    private func assertCuts(_ strip: KomaStrip, _ truth: [Int], h: Int = 512, file: StaticString = #filePath, line: UInt = #line) {
        for (found, want) in zip(strip.edges[1...3], truth) {
            XCTAssertEqual(found * Double(h), Double(want), accuracy: 3, file: file, line: line)
        }
    }

    func testTwoStripsReadRightStripFirstForRightToLeft() throws {
        let (px, truth) = page()
        let rtl = try XCTUnwrap(KomaStripDetector.detect(luma: px, width: 360, height: 512, direction: .rightToLeft)?.strips)
        XCTAssertEqual(rtl.count, 2)
        XCTAssertGreaterThan(rtl[0].left, rtl[1].left)
        assertCuts(rtl[0], truth[1])
        assertCuts(rtl[1], truth[0])
        // Each strip ends at its own art (panels 148 wide, 24 in), not in the
        // gap between them, so its panels are centred when zoomed.
        for (strip, x) in zip(rtl, [188.0, 24]) {
            XCTAssertEqual(strip.left * 360, x, accuracy: 1)
            XCTAssertEqual(strip.right * 360, x + 148, accuracy: 1)
        }
        let ltr = try XCTUnwrap(KomaStripDetector.detect(luma: px, width: 360, height: 512, direction: .leftToRight)?.strips)
        XCTAssertLessThan(ltr[0].left, ltr[1].left)
    }

    func testOneStripUnevenPanelsNoTitleOffWhitePaper() throws {
        let (px, truth) = page(strips: 1, w: 200, title: false, heights: [1, 1.15, 0.9, 1.05], paper: 236)
        let strips = try XCTUnwrap(KomaStripDetector.detect(luma: px, width: 200, height: 512, direction: .rightToLeft)?.strips)
        XCTAssertEqual(strips.count, 1)
        assertCuts(strips[0], truth[0])
    }

    func testPagesThatArentFourKomaShowWhole() {
        // A blank page, a dark page and a full-bleed picture.
        let blank = [UInt8](repeating: 255, count: 200 * 300)
        XCTAssertNil(KomaStripDetector.detect(luma: blank, width: 200, height: 300, direction: .rightToLeft))
        let dark = [UInt8](repeating: 20, count: 200 * 300)
        XCTAssertNil(KomaStripDetector.detect(luma: dark, width: 200, height: 300, direction: .rightToLeft))
        let art = (0..<(200 * 300)).map { UInt8(($0 * 37) % 200) }
        XCTAssertNil(KomaStripDetector.detect(luma: art, width: 200, height: 300, direction: .rightToLeft))
        // Two big panels (a regular manga page) don't fit four.
        let (twoPanels, _) = page(strips: 1, w: 200, title: false, heights: [1, 0.2, 1, 0.2])
        XCTAssertNil(KomaStripDetector.detect(luma: twoPanels, width: 200, height: 512, direction: .rightToLeft))
    }

    func testPairsAreTopThenBottomOfEachStrip() {
        let strip = KomaStrip(left: 0.5, right: 0.9, edges: [0.1, 0.3, 0.5, 0.7, 0.9])
        let pairs = KomaStripDetector.pairs(KomaPage(strips: [strip], partial: false))
        XCTAssertEqual(pairs.count, 2)
        XCTAssertEqual(pairs[0].top, 0.1, accuracy: 1e-9)
        XCTAssertEqual(pairs[0].bottom, 0.5, accuracy: 1e-9)
        XCTAssertEqual(pairs[1].top, 0.5, accuracy: 1e-9)
        XCTAssertEqual(pairs[1].bottom, 0.1, accuracy: 1e-9)
        XCTAssertEqual(pairs[0].left, 0.5, accuracy: 1e-9)
        XCTAssertEqual(pairs[0].right, 0.1, accuracy: 1e-9)
        // A chapter opener shows the whole page first.
        XCTAssertEqual(KomaStripDetector.pairs(KomaPage(strips: [strip], partial: true)).first, .zero)
    }

    func testFlippedSwapsStripsKeepsWholePageFirst() {
        let a = KomaStrip(left: 0.5, right: 0.9, edges: [0.1, 0.3, 0.5, 0.7, 0.9])
        let b = KomaStrip(left: 0.1, right: 0.45, edges: [0.5, 0.7, 0.9])
        let rtl = KomaStripDetector.pairs(KomaPage(strips: [a, b], partial: true))
        let ltr = KomaStripDetector.pairs(KomaPage(strips: [b, a], partial: true))
        XCTAssertEqual(KomaStripDetector.flipped(rtl), ltr)
        XCTAssertEqual(KomaStripDetector.flipped(ltr), rtl)
    }

    func testZoomSettlesOnANearbyPairOnly() {
        // A 400 × 800 page on a 400 × 800 screen, two strips: right strip's
        // top pair, its bottom pair, then the left strip's.
        let views = [CropInsets(bottom: 0.5, right: 0), CropInsets(top: 0.5, right: 0)].map {
            CropInsets(top: $0.top, left: 0.5, bottom: $0.bottom, right: 0)
        }
        let frame = PageFrame(x: 0, y: 0, width: 400, height: 800)
        let regions = KomaZoom.regions(views, frame: frame, origin: (0, 0))
        XCTAssertEqual(regions[1], ZoomRegion(x: 200, y: 400, width: 200, height: 400))
        let canvas = Extent(width: 400, height: 800), screen = Extent(width: 400, height: 800)
        let onBottom = HalfPageZoom.viewport(for: regions[1], canvas: canvas, screen: screen, range: KomaZoom.zoomRange)
        XCTAssertEqual(onBottom.zoom, 2)
        // Nudged a little: settles on it. Zoomed back out to the page: stays.
        var nudged = onBottom
        nudged.y -= 0.1
        XCTAssertEqual(KomaZoom.snapIndex(nudged, regions: regions, canvas: canvas, screen: screen), 1)
        XCTAssertNil(KomaZoom.snapIndex(PagedViewport(), regions: regions, canvas: canvas, screen: screen))
        // A big screen joins each strip's pairs into one view.
        XCTAssertEqual(KomaZoom.wholeStrips([.zero] + views), [.zero, CropInsets(left: 0.5)])
    }

    func testColumnsGroupEachStripsPairs() {
        let a1 = CropInsets(bottom: 0.5, right: 0.5), a2 = CropInsets(top: 0.5, right: 0.5)
        let b1 = CropInsets(left: 0.5, bottom: 0.5), b2 = CropInsets(top: 0.5, left: 0.5)
        XCTAssertEqual(KomaZoom.columns([.zero, a1, a2, b1, b2]), [[a1, a2], [b1, b2]])
        XCTAssertEqual(KomaZoom.columns([b1]), [[b1]])
    }

    func testMapCellsFillWhatTheViewShows() {
        let pairs = [CropInsets.zero, CropInsets(bottom: 0.5, right: 0.5), CropInsets(top: 0.5, right: 0.5),
                     CropInsets(left: 0.5, bottom: 0.5), CropInsets(top: 0.5, left: 0.5)]
        XCTAssertEqual(KomaZoom.mapCells(pairs: pairs, view: pairs[2]),
                       [[false, false, true, true], [false, false, false, false]])
        XCTAssertEqual(KomaZoom.mapCells(pairs: pairs, view: CropInsets(left: 0.5)),
                       [[false, false, false, false], [true, true, true, true]])
        XCTAssertEqual(KomaZoom.mapCells(pairs: pairs, view: .zero), [[true, true, true, true], [true, true, true, true]])
    }

    /// Automatic or Off; what older versions saved ("tagged", "on") is Automatic.
    func testPanelByPanelIsAutomaticOrOff() throws {
        XCTAssertTrue(FourKoma.isTag(["Comedy", "4-Koma"]))
        XCTAssertTrue(FourKoma.isTag(["Yonkoma"]))
        XCTAssertFalse(FourKoma.isTag(["Comedy", "Slice of Life"]))
        for (saved, loaded) in [("tagged", FourKoma.automatic), ("on", .automatic), ("automatic", .automatic), ("off", .off)] {
            let settings = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"fourKoma":"\#(saved)"}"#.utf8))
            XCTAssertEqual(settings.fourKoma, loaded, saved)
        }
    }

    /// The switch leads the options in a series with 4-koma pages, on every
    /// layout, with Panel View under it only while it's on.
    func testPanelByPanelComesFirstOnlyWithKomaPages() {
        for touch in [false, true] {
            for layout in PageLayout.allCases {
                let on = ReaderSettings(layout: layout), off = ReaderSettings(layout: layout, fourKoma: .off)
                XCTAssertEqual(ReaderMenuOptions.plan(for: on, touch: touch, koma: true).everyday.prefix(3), [.fourKoma, .komaView, .mode])
                XCTAssertEqual(ReaderMenuOptions.plan(for: off, touch: touch, koma: true).everyday.prefix(2), [.fourKoma, .mode])
                XCTAssertFalse(ReaderMenuOptions.items(for: on, touch: touch).contains(.fourKoma))
            }
        }
        XCTAssertFalse(ReaderMenuOptions.items(for: .webtoonDefault, koma: true).contains(.fourKoma))
    }

    /// Two Pages: a 4-koma page found mid-chapter shows alone, as a wide one
    /// does, and turning Panel by Panel off pairs it again.
    func testKomaPagesShowAloneInTwoPages() {
        var nav = ReaderNavigator(pageCount: 6, settings: ReaderSettings(layout: .double, firstPageAlone: false), startPage: 2)
        XCTAssertEqual(nav.currentSpread, .double(2, 3))
        nav.setAlonePages([2])
        XCTAssertEqual(nav.layout.spreads, [.double(0, 1), .single(2), .double(3, 4), .single(5)])
        XCTAssertEqual(nav.currentSpread, .single(2))
        nav.setAlonePages([])
        XCTAssertEqual(nav.currentSpread, .double(2, 3))
        // Found behind you: nothing on screen changes until you read back to it.
        nav.setAlonePages([0])
        XCTAssertEqual(nav.currentSpread, .double(2, 3))
        nav.go(toPage: 0)
        nav.setAlonePages([0])
        XCTAssertEqual(nav.currentSpread, .single(0))
    }

    func testChapterOpenerStripBesideASplashIsPartial() throws {
        // One strip on the left third, a big solid picture on the right.
        var (px, truth) = page(strips: 1, w: 200, title: false)
        let w = 600, h = 512
        var wide = [UInt8](repeating: 255, count: w * h)
        for y in 0..<h { for x in 0..<200 { wide[y * w + x] = px[y * 200 + x] } }
        for y in 30..<480 { for x in 260..<570 { wide[y * w + x] = UInt8(40 + (x * y) % 150) } }
        px = wide
        let page = try XCTUnwrap(KomaStripDetector.detect(luma: px, width: w, height: h, direction: .leftToRight))
        XCTAssertTrue(page.partial)
        XCTAssertEqual(page.strips.count, 1)
        assertCuts(page.strips[0], truth[0])
    }

    /// A code-drawn chapter opener, 360 × 512: art over the top (one solid
    /// splash, or a picture per column when `splash` is false), then two columns
    /// of two bordered panels under an empty band.
    private func opener(splash: Bool = true) -> [UInt8] {
        let w = 360, h = 512
        var px = [UInt8](repeating: 255, count: w * h)
        func fill(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ v: UInt8) {
            for y in y0..<y1 { for x in x0..<x1 { px[y * w + x] = v } }
        }
        func box(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
            fill(x0, y0, x1, y0 + 2, 0); fill(x0, y1 - 2, x1, y1, 0)
            fill(x0, y0, x0 + 2, y1, 0); fill(x1 - 2, y0, x1, y1, 0)
            for y in (y0 + 4)..<(y1 - 4) { fill(x0 + 4 + (y * 7) % (x1 - x0 - 12), y, x0 + 10 + (y * 7) % (x1 - x0 - 12), y + 1, 60) }
        }
        let sw = 148, columns = [24, 188]
        if splash { fill(24, 24, 336, 260, 90) } else { for x in columns { fill(x, 24, x + sw, 260, 90) } }
        for x in columns { box(x, 276, x + sw, 382); box(x, 390, x + sw, 496) }
        return px
    }

    func testTwoPanelStripsUnderASplashArePartial() throws {
        let page = try XCTUnwrap(KomaStripDetector.detect(luma: opener(), width: 360, height: 512, direction: .rightToLeft))
        XCTAssertTrue(page.partial)
        XCTAssertEqual(page.strips.map(\.edges.count), [3, 3])
        XCTAssertGreaterThan(page.strips[0].left, page.strips[1].left)
        XCTAssertEqual(page.strips[0].edges[1] * 512, 386, accuracy: 3)
        // The whole page, then one view per strip.
        XCTAssertEqual(KomaStripDetector.pairs(page).count, 3)
        let ltr = try XCTUnwrap(KomaStripDetector.detect(luma: opener(), width: 360, height: 512, direction: .leftToRight))
        XCTAssertLessThan(ltr.strips[0].left, ltr.strips[1].left)
    }

    func testRowsOfPanelsSideBySideAreNotAStrip() {
        // A Channel's layout: two rows of two panels, then a wide picture.
        // No gutter runs the full height, so it looks like one strip, but
        // its top "panels" each have an empty column down the middle.
        let w = 360, h = 512
        var px = [UInt8](repeating: 255, count: w * h)
        func box(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
            for y in y0..<y1 { for x in x0..<x1 where y < y0 + 2 || y >= y1 - 2 || x < x0 + 2 || x >= x1 - 2 || (x + y) % 9 == 0 {
                px[y * w + x] = 0
            } }
        }
        for (y0, y1) in [(24, 130), (138, 244)] { box(24, y0, 176, y1); box(184, y0, 336, y1) }
        box(24, 252, 336, 370); box(24, 378, 336, 488)
        XCTAssertNil(KomaStripDetector.detect(luma: px, width: w, height: h, direction: .rightToLeft))
    }

    func testRowOfPanelsIsNotASplash() {
        // Art above that stops at the gutter is a row of panels, not a splash.
        XCTAssertNil(KomaStripDetector.detect(luma: opener(splash: false), width: 360, height: 512, direction: .rightToLeft))
    }
}
