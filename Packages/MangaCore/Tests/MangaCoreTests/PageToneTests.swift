import XCTest
@testable import MangaCore

/// Old-scan clean-up: paper and ink measured on code-drawn test pages
/// (no real scans in tests).
private func XCTAssertEqual(_ a: [Double], _ b: [Double], accuracy: Double,
                            file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, "\(a) vs \(b)", file: file, line: line) }
}

final class PageToneTests: XCTestCase {
    typealias RGB = (UInt8, UInt8, UInt8)

    /// A page of `paper` with horizontal ink lines covering about
    /// `inkShare` of it, plus a little grain on the paper.
    func page(paper: RGB, ink: RGB, inkShare: Double = 0.15, width: Int = 120, height: Int = 160,
              grain: Int = 6) -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(width * height * 4)
        let period = 20
        let inkRows = max(1, Int(Double(period) * inkShare))
        for y in 0..<height {
            for x in 0..<width {
                let isInk = y % period < inkRows
                let c = isInk ? ink : paper
                // Deterministic grain: -grain...+grain.
                let n = ((x * 31 + y * 17) % (2 * grain + 1)) - grain
                func px(_ v: UInt8) -> UInt8 { isInk ? v : UInt8(min(255, max(0, Int(v) + n))) }
                out += [px(c.0), px(c.1), px(c.2), 255]
            }
        }
        return out
    }

    func apply(_ l: ToneLevels, _ c: RGB) -> [Double] {
        l.apply([Double(c.0) / 255, Double(c.1) / 255, Double(c.2) / 255])
    }

    func unit(_ c: RGB) -> [Double] { [Double(c.0) / 255, Double(c.1) / 255, Double(c.2) / 255] }

    /// Largest difference between two channels, in 8-bit steps.
    func spread(_ c: [Double]) -> Double { (c.max()! - c.min()!) * 255 }

    let yellowed: RGB = (232, 218, 176)
    let fadedInk: RGB = (120, 115, 105)

    func testOriginalChangesNothing() {
        let px = page(paper: (230, 220, 180), ink: (40, 35, 30))
        XCTAssertEqual(PageToneAnalysis.levels(for: .original, rgba: px, width: 120, height: 160), .identity)
    }

    func testWhitenPaperTurnsYellowedPaperWhite() {
        let px = page(paper: yellowed, ink: (45, 40, 35))
        let levels = PageToneAnalysis.levels(for: .whitenPaper, rgba: px, width: 120, height: 160)
        XCTAssertFalse(levels.isIdentity)
        let paper = apply(levels, yellowed)
        XCTAssertTrue(paper.allSatisfy { $0 >= 0.999 }, "paper is white: \(paper)")
        // Grain a little darker than the average paper still clips to
        // (nearly) white rather than staying yellow.
        let grain = apply(levels, (226, 212, 170))
        XCTAssertTrue(grain.allSatisfy { $0 >= 0.97 }, "grain: \(grain)")
        // Ink stays dark; Whiten Paper doesn't move the black point.
        XCTAssertEqual(levels.black, 0)
        XCTAssertTrue(apply(levels, (45, 40, 35)).allSatisfy { $0 < 0.3 })
    }

    func testWhitenPaperKeepsNeutralGrayAndInkNeutral() {
        let px = page(paper: yellowed, ink: fadedInk)
        let levels = PageToneAnalysis.levels(for: .whitenPaper, rgba: px, width: 120, height: 160)
        let gray = apply(levels, (128, 128, 128))
        XCTAssertLessThanOrEqual(spread(gray), 3, "neutral gray stays gray: \(gray)")
        XCTAssertTrue(gray.allSatisfy { $0 > 0.4 && $0 < 0.8 }, "and mid: \(gray)")
        let ink = apply(levels, fadedInk)
        XCTAssertLessThanOrEqual(spread(ink), 3, "ink stays neutral: \(ink)")
        XCTAssertLessThanOrEqual(spread(apply(levels, (20, 20, 20))), 3, "black stays black")
    }

    func testWhitenPaperTurnsAPaperAndInkToneGray() {
        // A screentone as a scan shows it: half yellowed paper, half ink.
        let px = page(paper: yellowed, ink: fadedInk)
        let levels = PageToneAnalysis.levels(for: .whitenPaper, rgba: px, width: 120, height: 160)
        let tone = apply(levels, (176, 166, 140))
        XCTAssertLessThanOrEqual(spread(tone), 3, "half-paper tone comes out gray: \(tone)")
    }

    func testWhitenPaperLeavesColorsTheirHue() {
        let px = page(paper: yellowed, ink: fadedInk)
        let levels = PageToneAnalysis.levels(for: .whitenPaper, rgba: px, width: 120, height: 160)
        let red = apply(levels, (200, 60, 50)), blue = apply(levels, (50, 80, 190))
        XCTAssertTrue(red[0] > red[1] + 0.3 && red[0] > red[2] + 0.3, "red stays red: \(red)")
        XCTAssertTrue(blue[2] > blue[0] + 0.3 && blue[2] > blue[1] + 0.3, "blue stays blue: \(blue)")
        // Red only partly points the paper's way, so it doesn't turn pink;
        // a skin tone keeps more green than blue.
        XCTAssertLessThan(abs(red[2] - red[1]), 0.05, "red not pink: \(red)")
        let skin = apply(levels, (235, 190, 160))
        XCTAssertGreaterThanOrEqual(skin[1], skin[2], "skin not pink: \(skin)")
    }

    func testWhitePaperIsLeftAlone() {
        let px = page(paper: (252, 252, 252), ink: (10, 10, 10), grain: 2)
        XCTAssertEqual(PageToneAnalysis.levels(for: .whitenPaper, rgba: px, width: 120, height: 160), .identity)
    }

    func testDarkPagesAreLeftAlone() {
        // A night scene: mostly black with a few light lines.
        let px = page(paper: (30, 30, 34), ink: (200, 200, 200), inkShare: 0.1)
        XCTAssertEqual(PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160), .identity)
    }

    func testRestoreFadedDarkensGrayInk() {
        let px = page(paper: (225, 215, 185), ink: fadedInk)
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertTrue(apply(levels, fadedInk).allSatisfy { $0 < 0.05 }, "ink back to black")
        XCTAssertTrue(apply(levels, (225, 215, 185)).allSatisfy { $0 >= 0.999 }, "paper white")
        XCTAssertGreaterThan(levels.gamma, 1)
        // Something halfway between keeps a gray mid tone (screentone).
        let mid = apply(levels, (172, 165, 145))
        XCTAssertTrue(mid.allSatisfy { $0 > 0.2 && $0 < 0.8 }, "mid tone: \(mid)")
        XCTAssertLessThanOrEqual(spread(mid), 3, "and gray: \(mid)")
    }

    func testRestoreFadedWorksOnStronglyYellowedPaper() {
        // Yellowed paper has little blue (176 here): faded ink still goes
        // black instead of the page being skipped for "no contrast". The
        // ink is a little lighter than drawn, as thin lines are once the
        // page is shrunk for measuring.
        let px = page(paper: yellowed, ink: (128, 122, 110))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertGreaterThan(levels.black, 0.3, "black point moved: \(levels)")
        XCTAssertTrue(apply(levels, (128, 122, 110)).allSatisfy { $0 < 0.05 }, "ink back to black")
        XCTAssertTrue(apply(levels, yellowed).allSatisfy { $0 >= 0.999 }, "paper white")
        let light = apply(levels, (200, 200, 200))
        XCTAssertLessThanOrEqual(spread(light), 3, "neutral light gray stays gray: \(light)")
        let tone = apply(levels, (180, 170, 143))
        XCTAssertLessThanOrEqual(spread(tone), 3, "screentone stays gray: \(tone)")
    }

    func testRestoreFadedOnAColorPageDoesNotTintIt() {
        // A page whose darkest pixels are a small dark red area (under
        // the color-page share): the black point is one neutral level,
        // so grays stay gray.
        var px = page(paper: yellowed, ink: fadedInk, inkShare: 0.05)
        for i in stride(from: 0, to: px.count / 16, by: 4) {
            px[i] = 120; px[i + 1] = 20; px[i + 2] = 20
        }
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertGreaterThan(levels.black, 0)
        let gray = apply(levels, (170, 170, 170))
        XCTAssertLessThanOrEqual(spread(gray), 3, "gray: \(gray)")
    }

    /// Color art (here a quarter of the page in reds and blues) is not a
    /// faded scan: Restore Faded Scan leaves its darkest tones where they
    /// are instead of pulling them to black, and only whitens the paper.
    func testRestoreFadedLeavesColorArtInkAlone() {
        var px = page(paper: yellowed, ink: (150, 140, 120), inkShare: 0.05)
        for i in stride(from: 0, to: px.count / 4, by: 4) {
            let red = (i / 4) % 2 == 0
            px[i] = red ? 190 : 60; px[i + 1] = red ? 70 : 90; px[i + 2] = red ? 60 : 170
        }
        XCTAssertGreaterThan(PageToneAnalysis.colorfulShare(rgba: px, width: 120, height: 160, stride: 480,
                                                            paper: unit(yellowed)), PageToneAnalysis.colorfulPageShare)
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertEqual(levels.black, 0)
        XCTAssertEqual(levels.gamma, 1)
        XCTAssertTrue(apply(levels, yellowed).allSatisfy { $0 >= 0.999 }, "paper still whitened")
    }

    /// Paper, gray ink and screentone on yellowed paper count as neutral,
    /// so an old black-and-white scan is never mistaken for color art.
    func testYellowedBlackAndWhiteScanIsNotColorful() {
        let px = page(paper: yellowed, ink: fadedInk, inkShare: 0.3)
        XCTAssertLessThan(PageToneAnalysis.colorfulShare(rgba: px, width: 120, height: 160, stride: 480,
                                                         paper: unit(yellowed)), 0.01)
    }

    func testRestoreFadedLeavesBlackInkGammaAlone() {
        let px = page(paper: (228, 218, 182), ink: (12, 10, 8))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertEqual(levels.gamma, 1)
        XCTAssertLessThan(levels.black, 0.06)
    }

    func testBlankPaleSketchIsNotCrushed() {
        // Very light pencil on paper: never pulled to black.
        let px = page(paper: (240, 238, 232), ink: (205, 203, 198))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertLessThanOrEqual(levels.black, PageToneAnalysis.maximumBlack)
        let pencil = apply(levels, (205, 203, 198))
        XCTAssertTrue(pencil.allSatisfy { $0 > 0.1 }, "pencil stays visible gray: \(pencil)")
    }

    func testPaddedRowsAndBadInput() {
        let w = 40, h = 50, stride = w * 4 + 16
        var px = [UInt8](repeating: 0, count: stride * h)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * stride + x * 4
                let ink = y % 10 == 0
                px[i] = ink ? 30 : 230; px[i + 1] = ink ? 30 : 215; px[i + 2] = ink ? 30 : 170; px[i + 3] = 255
            }
        }
        let padded = PageToneAnalysis.levels(for: .whitenPaper, rgba: px, width: w, height: h, bytesPerRow: stride)
        XCTAssertTrue(apply(padded, (230, 215, 170)).allSatisfy { $0 >= 0.999 })
        XCTAssertEqual(PageToneAnalysis.levels(for: .whitenPaper, rgba: [1, 2, 3], width: w, height: h), .identity)
        XCTAssertEqual(PageToneAnalysis.levels(for: .whitenPaper, rgba: [], width: 0, height: 0), .identity)
    }

    func testLevelsMath() {
        // Neutral paper: only the brightness stretch.
        let l = ToneLevels(black: 0.2, white: 0.8)
        XCTAssertEqual(l.apply([0.2, 0.5, 0.9]), [0, 0.5, 1], accuracy: 1e-9)
        XCTAssertEqual(l.tintShare([0.9, 0.5, 0.1]), 0)
        // Paper's own color has all of its tint; neutral has none.
        let y = ToneLevels(paper: [0.9, 0.85, 0.7], white: 0.8)
        XCTAssertEqual(y.tintShare([0.9, 0.85, 0.7]), 1, accuracy: 1e-9)
        XCTAssertEqual(y.tintShare([0.5, 0.5, 0.5]), 0, accuracy: 1e-9)
        XCTAssertEqual(ToneLevels.identity.apply([0.3, 0.6, 0.9]), [0.3, 0.6, 0.9], accuracy: 1e-9)
        XCTAssertTrue(ToneLevels.identity.isIdentity)
    }

    func testCubeHoldsTheSameMapping() {
        let l = ToneLevels(paper: [0.9, 0.85, 0.7], black: 0.1, white: 0.82, gamma: 1.15)
        let n = 5
        let cube = l.cube(dimension: n)
        XCTAssertEqual(cube.count, n * n * n * 4)
        // Entry (r, g, b) = (4, 1, 2): red changes fastest.
        let i = ((2 * n + 1) * n + 4) * 4
        let want = l.apply([1, 0.25, 0.5])
        XCTAssertEqual(Double(cube[i]), want[0], accuracy: 1e-6)
        XCTAssertEqual(Double(cube[i + 1]), want[1], accuracy: 1e-6)
        XCTAssertEqual(Double(cube[i + 2]), want[2], accuracy: 1e-6)
        XCTAssertEqual(cube[i + 3], 1)
    }

    func testMenuOffersCleanUpInThePagedReaderOnly() {
        let paged = ReaderMenuOptions.pictureItems(for: ReaderSettings(mode: .paged))
        XCTAssertEqual(paged, [.brightness, .contrast, .color, .tint, .tone, .denoise, .sharpen, .upscaling])
        let webtoon = ReaderMenuOptions.pictureItems(for: ReaderSettings(mode: .webtoon))
        XCTAssertFalse(webtoon.contains(.tone))
        XCTAssertFalse(webtoon.contains(.denoise))
        // Page Tone is a live tint, so the vertical reader has it too.
        XCTAssertTrue(webtoon.contains(.tint))
        XCTAssertEqual(PictureMenuItem.tint.title, "Page Tone")
        XCTAssertEqual(PictureMenuItem.tone.title, "Scan Clean-Up")
    }

    // MARK: Page Tone (reading tint)

    /// The tint shows on every page, including clean digital pages with
    /// pure white paper, where Scan Clean-Up has nothing to do.
    func testWarmTintsWhitePaperCreamAndKeepsBlack() {
        XCTAssertEqual(PageToneAnalysis.levels(for: .whitenPaper, rgba: page(paper: (255, 255, 255), ink: (0, 0, 0), grain: 0),
                                               width: 120, height: 160), .identity,
                       "clean-up leaves a white page alone")
        let paper = PageTint.warm.apply([1, 1, 1])
        XCTAssertEqual(paper[0], 1, accuracy: 1e-9)
        XCTAssertLessThan(paper[2], 0.9, "visibly warmer: \(paper)")
        XCTAssertLessThan(paper[2], paper[1])
        XCTAssertEqual(PageTint.warm.apply([0, 0, 0]), [0, 0, 0])
        // Colors keep their hue: a blue sky stays bluer than it is red.
        let sky = PageTint.warm.apply([0.4, 0.6, 0.9])
        XCTAssertGreaterThan(sky[2], sky[0])
    }

    func testSepiaTurnsColorBrownAndCream() {
        let paper = PageTint.sepia.apply([1, 1, 1])
        XCTAssertGreaterThan(paper[0], paper[1])
        XCTAssertGreaterThan(paper[1], paper[2])
        // Red and green of the same brightness come out the same brown.
        let red = PageTint.sepia.apply([0.9, 0.3, 0.3])
        let l = PageToneAnalysis.luma([0.9, 0.3, 0.3])
        let green = PageTint.sepia.apply([l, l, l])
        XCTAssertEqual(red, green)
        XCTAssertTrue(PageTint.sepia.desaturates)
        XCTAssertFalse(PageTint.warm.desaturates)
    }

    func testOriginalTintChangesNothing() {
        XCTAssertEqual(PageTint.original.apply([0.2, 0.5, 0.9]), [0.2, 0.5, 0.9])
        XCTAssertEqual(PageTint.original.multiplier, [1, 1, 1])
    }

    /// A tint is a live view effect: no page is re-rendered for it, and it
    /// counts as a picture change (Reset Picture, "adjusted").
    func testTintIsALiveEffectAndAPictureChange() {
        let warm = PictureSettings(tint: .warm)
        XCTAssertFalse(warm.needsProcessing)
        XCTAssertFalse(warm.isDefault)
        XCTAssertFalse(warm.withoutBrightness.isDefault)
    }

    /// Saved settings from before Page Tone load with no tint; a newer
    /// build's tint this build doesn't know costs only that field; the
    /// series and default settings keep it through a save.
    func testTintDecodesTolerantlyAndRoundTrips() throws {
        let old = try JSONDecoder().decode(PictureSettings.self, from: Data(#"{"tone":"whitenPaper","contrast":1.1}"#.utf8))
        XCTAssertEqual(old.tint, .original)
        XCTAssertEqual(old.tone, .whitenPaper)
        let newer = try JSONDecoder().decode(PictureSettings.self, from: Data(#"{"tint":"neon","denoise":"low"}"#.utf8))
        XCTAssertEqual(newer.tint, .original)
        XCTAssertEqual(newer.denoise, .low)
        var settings = ReaderSettings()
        settings.picture.tint = .sepia
        let back = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(back.picture.tint, .sepia)
    }
}
