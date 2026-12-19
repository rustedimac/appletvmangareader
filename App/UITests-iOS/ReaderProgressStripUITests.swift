import XCTest

/// The always-on chapter progress bar (`ReaderProgressStrip`): a bare line
/// on the screen's bottom edge, under the page, shown only while the
/// controls are hidden. A centre tap swaps it for the bars and back. The demo series
/// reads right to left, so a left tap turns forward.
final class ReaderProgressStripUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        let reader = element(extra.contains("webtoon") ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func expectValue(_ element: XCUIElement, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text), got \(element.exists ? String(describing: element.value) : "<no bar>")",
                       file: file, line: line)
    }

    func testBarAndControlsTakeTurns() {
        launch()
        let strip = element("reader.progressStrip")
        // The controls are up when a book opens: no bar under them.
        XCTAssertTrue(element("reader.chrome").waitForExistence(slow: 5))
        XCTAssertFalse(strip.exists, "The bar showed with the controls")
        // A centre tap hides the controls and brings the bar.
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3))
        XCTAssertTrue(strip.waitForExistence(slow: 3), "No progress bar:\n\(app.debugDescription)")
        XCTAssertEqual(strip.label, "Chapter 1")
        expectValue(strip, "17 percent")
        // On the bottom edge, and the page ends above it.
        let window = app.windows.firstMatch.frame
        XCTAssertEqual(strip.frame.maxY, window.maxY, accuracy: 0.5, "The bar isn't on the bottom edge")
        XCTAssertLessThanOrEqual(element("reader.paged").frame.maxY, strip.frame.minY + 0.5,
                                 "The page runs under the bar")
        // A turn moves it on and leaves it up.
        point(0.1, 0.5).tap()
        expectValue(strip, "33 percent")
        XCTAssertFalse(element("reader.chrome").exists, "A turn showed the controls")
        // It takes no touches: a tap on it reaches the page (the centre third
        // at the bottom shows the controls) and the bar goes.
        strip.tap()
        XCTAssertTrue(element("reader.chrome").waitForExistence(slow: 3))
        XCTAssertTrue(strip.waitForNonExistence(timeout: 3), "The bar stayed under the controls")
    }

    func testVerticalReaderShowsItToo() {
        launch(["-readerMode", "webtoon"])
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.progressStrip").waitForExistence(slow: 5),
                      "No progress bar in the vertical reader:\n\(app.debugDescription)")
    }

    func testOffInSettingsMeansNoBar() {
        launch(["-readerProgressStripOff", "1"])
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3))
        sleep(1)
        XCTAssertFalse(element("reader.progressStrip").exists, "Turned off, the bar still showed")
    }

    /// Pictures for a look on each device (docs/TESTING_GUIDE.md IOS-73):
    /// over dark and white pages, upright and sideways, the vertical
    /// reader, the last chapter, and the bars that replace it, in Light
    /// and in Dark.
    func testScreenshots() {
        for appearance in ["light", "dark"] {
            for (name, extra) in [("paged", [String]()),
                                  ("whitePage", ["-readerDemoMargins", "1"]),
                                  ("lastChapter", ["-readerStartChapter", "99"]),
                                  ("vertical", ["-readerMode", "webtoon"])] {
                XCUIDevice.shared.orientation = .portrait
                launch(["-uiTestingAppearance", appearance] + extra)
                shoot("\(appearance)-\(name)-bars")
                point(0.5, 0.5).tap()
                XCTAssertTrue(element("reader.progressStrip").waitForExistence(slow: 5), name)
                point(0.1, 0.5).tap()
                sleep(1)
                shoot("\(appearance)-\(name)-portrait")
                XCUIDevice.shared.orientation = .landscapeLeft
                sleep(2)
                shoot("\(appearance)-\(name)-landscape")
                app.terminate()
            }
        }
        XCUIDevice.shared.orientation = .portrait
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
