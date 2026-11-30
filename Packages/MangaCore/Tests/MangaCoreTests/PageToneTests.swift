import XCTest
@testable import MangaCore

/// Old-scan clean-up: paper and ink measured on code-drawn test pages
/// (no real scans in tests).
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
        [l.apply(Double(c.0) / 255, channel: 0), l.apply(Double(c.1) / 255, channel: 1),
         l.apply(Double(c.2) / 255, channel: 2)]
    }

    func testOriginalChangesNothing() {
        let px = page(paper: (230, 220, 180), ink: (40, 35, 30))
        XCTAssertEqual(PageToneAnalysis.levels(for: .original, rgba: px, width: 120, height: 160), .identity)
    }

    func testWhitenPaperTurnsYellowedPaperWhite() {
        let px = page(paper: (232, 218, 176), ink: (45, 40, 35))
        let levels = PageToneAnalysis.levels(for: .whitenPaper, rgba: px, width: 120, height: 160)
        XCTAssertFalse(levels.isIdentity)
        let paper = apply(levels, (232, 218, 176))
        XCTAssertTrue(paper.allSatisfy { $0 >= 0.999 }, "paper is white: \(paper)")
        // Grain a little darker than the average paper still clips to
        // (nearly) white rather than staying yellow.
        let grain = apply(levels, (226, 212, 170))
        XCTAssertTrue(grain.allSatisfy { $0 >= 0.97 }, "grain: \(grain)")
        // Ink stays dark; Whiten Paper doesn't move the black point.
        XCTAssertEqual(levels.black, [0, 0, 0])
        XCTAssertTrue(apply(levels, (45, 40, 35)).allSatisfy { $0 < 0.3 })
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
        let px = page(paper: (225, 215, 185), ink: (120, 115, 105))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertTrue(apply(levels, (120, 115, 105)).allSatisfy { $0 < 0.05 }, "ink back to black")
        XCTAssertTrue(apply(levels, (225, 215, 185)).allSatisfy { $0 >= 0.999 }, "paper white")
        XCTAssertGreaterThan(levels.gamma, 1)
        // Something halfway between keeps a mid tone (screentone stays gray).
        let mid = apply(levels, (172, 165, 145))
        XCTAssertTrue(mid.allSatisfy { $0 > 0.2 && $0 < 0.8 }, "mid tone: \(mid)")
    }

    func testRestoreFadedWorksOnStronglyYellowedPaper() {
        // Yellowed paper has little blue (176 here): faded ink still goes
        // black instead of the page being skipped for "no contrast". The
        // ink is a little lighter than drawn, as thin lines are once the
        // page is shrunk for measuring.
        let px = page(paper: (232, 218, 176), ink: (128, 122, 110))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertGreaterThan(levels.black[0], 0.3, "black point moved: \(levels)")
        XCTAssertTrue(apply(levels, (128, 122, 110)).allSatisfy { $0 < 0.05 }, "ink back to black")
        XCTAssertTrue(apply(levels, (232, 218, 176)).allSatisfy { $0 >= 0.999 }, "paper white")
    }

    func testRestoreFadedBlackPointIsNeutralOnColorPages() {
        // A color page whose darkest pixels are a dark red area: the black
        // point stays nearly neutral, so the page doesn't turn green-blue.
        var px = page(paper: (232, 218, 176), ink: (120, 115, 105), inkShare: 0.05)
        for i in stride(from: 0, to: px.count / 8, by: 4) {
            px[i] = 120; px[i + 1] = 20; px[i + 2] = 20
        }
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertGreaterThan(levels.black[0], 0)
        let spread = levels.black.max()! - levels.black.min()!
        XCTAssertLessThanOrEqual(spread, 2 * PageToneAnalysis.maximumInkTint + 1e-9, "black point: \(levels.black)")
    }

    func testRestoreFadedKeepsScreentoneGray() {
        // A tone halfway between faded ink and yellowed paper (how a scan
        // shows screentone) comes out neutral gray, not brown or blue.
        let px = page(paper: (232, 218, 176), ink: (128, 122, 110))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        let mid = apply(levels, (180, 170, 143))
        XCTAssertLessThan(mid.max()! - mid.min()!, 0.04, "screentone stays gray: \(mid)")
        XCTAssertTrue(mid.allSatisfy { $0 > 0.2 && $0 < 0.8 }, "and mid: \(mid)")
    }

    func testRestoreFadedLeavesBlackInkGammaAlone() {
        let px = page(paper: (228, 218, 182), ink: (12, 10, 8))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertEqual(levels.gamma, 1)
        XCTAssertTrue(levels.black.allSatisfy { $0 < 0.06 })
    }

    func testBlankPaleSketchIsNotCrushed() {
        // Very light pencil on paper: never pulled to black.
        let px = page(paper: (240, 238, 232), ink: (205, 203, 198))
        let levels = PageToneAnalysis.levels(for: .restoreFaded, rgba: px, width: 120, height: 160)
        XCTAssertTrue(levels.black.allSatisfy { $0 <= PageToneAnalysis.maximumBlack })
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
        let l = ToneLevels(black: [0.2, 0.2, 0.2], white: [0.8, 0.8, 0.8])
        XCTAssertEqual(l.apply(0.2, channel: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(l.apply(0.5, channel: 1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(l.apply(0.9, channel: 2), 1, accuracy: 1e-9)
        XCTAssertEqual(l.scale[0], 1 / 0.6, accuracy: 1e-9)
        XCTAssertEqual(l.bias[0], -0.2 / 0.6, accuracy: 1e-9)
    }

    func testMenuOffersCleanUpInThePagedReaderOnly() {
        let paged = ReaderMenuOptions.pictureItems(for: ReaderSettings(mode: .paged))
        XCTAssertEqual(paged, [.brightness, .contrast, .color, .tone, .denoise, .sharpen, .upscaling])
        let webtoon = ReaderMenuOptions.pictureItems(for: ReaderSettings(mode: .webtoon))
        XCTAssertFalse(webtoon.contains(.tone))
        XCTAssertFalse(webtoon.contains(.denoise))
    }
}
