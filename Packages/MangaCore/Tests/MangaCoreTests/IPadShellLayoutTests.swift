import XCTest
@testable import MangaCore

final class IPadShellLayoutTests: XCTestCase {
    /// Window widths of the iPads the shell runs on, both orientations.
    private let windows: [(String, Double)] = [
        ("mini portrait", 744), ("mini landscape", 1133),
        ("11-inch portrait", 834), ("11-inch landscape", 1194),
        ("13-inch portrait", 1032), ("13-inch landscape", 1376),
    ]

    func testReadingColumnIs700OrTheWindowLess80() {
        XCTAssertEqual(IPadShellLayout.columnWidth(available: 744), 664)
        XCTAssertEqual(IPadShellLayout.columnInset(available: 744), 40)
        XCTAssertEqual(IPadShellLayout.columnWidth(available: 834), 700)
        XCTAssertEqual(IPadShellLayout.columnInset(available: 834), 67)
        XCTAssertEqual(IPadShellLayout.columnWidth(available: 1194), 700)
        XCTAssertEqual(IPadShellLayout.columnInset(available: 1194), 247)
        XCTAssertEqual(IPadShellLayout.columnWidth(available: 0), 0)
        // The Mac's wide series page.
        XCTAssertEqual(IPadShellLayout.columnInset(available: 1280, columnMax: 1040), 120)
    }

    func testColumnIsCenteredWithAtLeast40OnEachSide() {
        for (name, width) in windows {
            let column = IPadShellLayout.columnWidth(available: width)
            let inset = IPadShellLayout.columnInset(available: width)
            XCTAssertGreaterThanOrEqual(inset, IPadShellLayout.columnSide, name)
            XCTAssertLessThanOrEqual(abs(width - column - 2 * inset), 1, name)
        }
    }

    func testShelvesEndInHalfAPosterOnEveryIPad() {
        for (name, width) in windows {
            let fit = IPadShellLayout.shelfFit(available: width, spacing: 12, preferred: 148)
            XCTAssertGreaterThanOrEqual(fit.peek, IPadShellLayout.minPeek, name)
            // Half a poster, plus under a point per poster from rounding
            // the width down to whole points.
            XCTAssertEqual(fit.peek, fit.posterWidth / 2, accuracy: Double(fit.visible + 1), name)
            XCTAssertEqual(fit.posterWidth, 148, accuracy: 15, name)
        }
    }

    func testShelfCountsMatchTheMockup() {
        // iPad 11-inch landscape: seven across with the next one peeking.
        XCTAssertEqual(IPadShellLayout.shelfFit(available: 1194, spacing: 12, preferred: 148).visible, 7)
        // iPad mini portrait: four posters visible.
        XCTAssertEqual(IPadShellLayout.shelfFit(available: 744, spacing: 12, preferred: 148).visible, 4)
    }

    /// A large canvas keeps posters at least 175 pt (TESTING_GUIDE IOS-31):
    /// on a 13-inch iPad the half-poster width (173 pt) steps up to it and
    /// the next poster still peeks more than 40 pt.
    func testLargeCanvasKeepsItsMinimumPoster() {
        for width in [1032.0, 1376.0, 1133.0] {
            let fit = IPadShellLayout.shelfFit(available: width, spacing: 12, preferred: 180, minimum: 175)
            XCTAssertGreaterThanOrEqual(fit.posterWidth, 175, "\(width)")
            XCTAssertGreaterThanOrEqual(fit.peek, IPadShellLayout.minPeek, "\(width)")
            XCTAssertLessThan(fit.peek, fit.posterWidth, "\(width)")
        }
    }

    func testShelfWithNoRoomKeepsThePreferredWidth() {
        let fit = IPadShellLayout.shelfFit(available: 0, spacing: 12, preferred: 148)
        XCTAssertEqual(fit, .init(visible: 1, posterWidth: 148, peek: 0))
    }
}
