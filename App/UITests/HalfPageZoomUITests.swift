import XCTest

/// Half Page zoom on Apple TV (`HalfPageZoom`, docs/CONTROLS.md), on the
/// demo series (`-readerDemo`): chapter 1 reads 1 | 2–3 | 4 | 5–6 in
/// right-to-left two-page layout, pages 400×600 (page 4 is 800×600).
///
/// On a 1920×1080 screen a page is 720×1080, so a half (9/16 of the page,
/// 720×607.5, the halves overlapping by an eighth) fills the screen's
/// height at 1.78×. The page indicator's value reports the
/// viewport as "zoom Z x X y Y" (0–1 across what can be panned); the zoom
/// badge's value is "half N of M".
final class HalfPageZoomUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectIndicator("1 / 6")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var indicator: XCUIElement { app.staticTexts["reader.pageIndicator"] }
    private var badge: XCUIElement { element("reader.zoom") }
    private var menu: MenuRowDriver { MenuRowDriver(app: app, prefix: "reader.menu") }

    private func expectIndicator(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(indicator, "label == '\(text)'", file: file, line: line)
    }

    private func expectViewport(_ fragment: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(indicator, "value CONTAINS '\(fragment)'", timeout: 5, file: file, line: line)
    }

    private func expectHalf(_ n: Int, of m: Int, file: StaticString = #filePath, line: UInt = #line) {
        wait(badge, "value == 'half \(n) of \(m)'", timeout: 5, file: file, line: line)
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func holdToZoom() {
        remote.press(.select, forDuration: 1.0)
    }

    /// Down steps top, bottom on the single cover, then turns to the spread
    /// zoomed on its top right, then bottom right, top left, bottom left.
    /// Up walks back, across the page turn to the cover's bottom half.
    func testDownStepsThroughHalvesAndTurnsZoomed() {
        launch(["-readerHalfPage", "1"])
        holdToZoom()
        expectHalf(1, of: 2)
        expectViewport("zoom 1.78 x 0.50 y 0.00")
        remote.press(.down)
        expectHalf(2, of: 2)
        expectViewport("y 1.00")
        XCTAssertFalse(element("reader.scrubber").exists, "Down while zoomed to a half doesn't open thumbnails")
        // Past the last half: the next page, on its first half (top right).
        remote.press(.down)
        expectIndicator("2–3 / 6")
        expectHalf(1, of: 4)
        expectViewport("zoom 1.78 x 1.00 y 0.00")
        remote.press(.down)
        expectHalf(2, of: 4)
        expectViewport("x 1.00 y 1.00")
        remote.press(.down)
        expectHalf(3, of: 4)
        expectViewport("x 0.00 y 0.00")
        remote.press(.down)
        expectHalf(4, of: 4)
        expectViewport("x 0.00 y 1.00")
        // Up goes back one half at a time, then to the cover's bottom half.
        remote.press(.up)
        expectHalf(3, of: 4)
        remote.press(.up)
        remote.press(.up)
        expectHalf(1, of: 4)
        expectViewport("x 1.00 y 0.00")
        remote.press(.up)
        expectIndicator("1 / 6")
        expectHalf(2, of: 2)
        expectViewport("zoom 1.78 x 0.50 y 1.00")
        // A click zooms out.
        remote.press(.select)
        wait(badge, "exists == false", timeout: 5)
        expectViewport("zoom 1.00")
    }

    /// Left to right: the spread starts top left and ends bottom right.
    func testLeftToRightIsTheMirror() {
        launch(["-readerHalfPage", "1", "-readerDirection", "leftToRight"])
        holdToZoom()
        expectHalf(1, of: 2)
        remote.press(.down)
        remote.press(.down)
        expectIndicator("2–3 / 6")
        expectHalf(1, of: 4)
        expectViewport("x 0.00 y 0.00")
        remote.press(.down)
        expectViewport("x 0.00 y 1.00")
        remote.press(.down)
        expectViewport("x 1.00 y 0.00")
        remote.press(.down)
        expectHalf(4, of: 4)
        expectViewport("x 1.00 y 1.00")
    }

    /// Half Page is the zoom row's last choice in the reader options.
    func testHalfPageFromTheMenu() {
        launch()
        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        menu.pick("zoom.halfPage")
        menu.expectValue("zoom", "Half Page")
        remote.press(.menu)
        wait(element("reader.menu"), "exists == false", timeout: 5)
        holdToZoom()
        expectHalf(1, of: 2)
    }

    /// 4-koma on a drawn page of two strips, with nothing turned on and Two
    /// Pages: the page shows alone, Left and Right (and a held Left) step
    /// its pairs, Down pans, and Right comes back from the chapter card.
    func testLeftAndRightStepKomaPairsAndDownPans() throws {
        let page = FileManager.default.temporaryDirectory.appendingPathComponent("koma.png")
        try UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1200)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 1200))
            UIColor.darkGray.setFill()
            for panel in 0..<8 {
                context.fill(CGRect(x: panel < 4 ? 420 : 60, y: 50 + panel % 4 * 280, width: 320, height: 250))
            }
        }.write(to: page)
        app = XCUIApplication()
        // The pair shows (and reads) in the corner map only without the page number.
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerHUDOnTap", "-readerLayout", "double",
                               "-readerDemoPageFiles", page.path]
        app.launch()
        XCTAssertTrue(badge.waitForExistence(timeout: 15))
        expectHalf(1, of: 4)
        remote.press(.left)
        expectHalf(2, of: 4)
        remote.press(.right)
        expectHalf(1, of: 4)
        // Down moves the view, off the pair; Left goes on from the nearest one.
        remote.press(.down)
        wait(badge, "NOT value BEGINSWITH 'half'", timeout: 5)
        remote.press(.left)
        expectHalf(3, of: 4)
        remote.press(.left, forDuration: 2)
        expectHalf(4, of: 4)
        remote.press(.left)
        let card = element("reader.transition")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // Not slid off with the pair before it.
        XCTAssertEqual(card.frame.midX, app.frame.midX, accuracy: 30)
        XCTAssertEqual(card.frame.midY, app.frame.midY, accuracy: 30)
        remote.press(.right)
        expectHalf(4, of: 4)
    }
}
