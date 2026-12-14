import XCTest

/// iPhone and iPad in dark mode (John's fix list, 2026-12-14): the reader's
/// On/Off values next to the pop-up values (IOS-75), the Settings Content
/// Filters row on one line (IOS-74), and a chapter card with the bars up
/// (IOS-68). Each test saves a screenshot to look at; the colours
/// themselves are a look, not an assertion.
final class ReaderScreensDarkUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", "dark"] + extra
        app.launch()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The reader options with an On/Off row in view beside the pop-up rows.
    func testOnOffValuesInTheReaderOptions() {
        launch(["-readerDemo"])
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "No reader:\n\(app.debugDescription)")
        let options = element("reader.chrome.options")
        if !options.waitForExistence(slow: 3) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(options.waitForExistence(slow: 5), "No Reader Options button:\n\(app.debugDescription)")
        options.tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        // Scroll to an On/Off row (a drag on the panel, as ReaderTouchUITests does).
        let row = element("reader.menu.brightnessSlide")
        let panel = element("reader.options.panel").firstMatch
        for _ in 0..<10 where !(row.exists && row.isHittable) {
            panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
        }
        XCTAssertTrue(row.exists, "No On/Off row:\n\(app.debugDescription)")
        sleep(1)
        shot("reader-options-on-off-dark")
    }

    /// Settings: "Content Filters" on one line, with no "Everything shown"
    /// beside it while no filter is on.
    func testContentFiltersRowIsOneLine() {
        launch(["-demoServers", "-uiTestingTab", "settings"])
        let name = element("settings.content")
        XCTAssertTrue(name.waitForExistence(slow: 15), "No Content Filters row:\n\(app.debugDescription)")
        for _ in 0..<5 where !name.isHittable {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        XCTAssertFalse(app.descendants(matching: .any)["Everything shown"].exists,
                       "\"Everything shown\" is gone from the row")
        XCTAssertFalse(app.descendants(matching: .any)["Filtered"].exists, "no filter is on")
        // One line at the default text size: a row with a second line is
        // over 60 pt tall.
        XCTAssertLessThan(name.frame.height, 60, "Content Filters wraps: \(name.frame)")
        XCTAssertTrue(name.label.hasPrefix("Content Filters"), "got \"\(name.label)\"")
        shot("settings-content-filters-dark")
    }

    /// A right-to-left chapter's end card with the bars up: Close and the
    /// series and chapter only, the next chapter to the left.
    func testChapterCardWithTheBars() {
        launch(["-readerDemo", "-completionSeed", "7", "-readerLayout", "single",
                "-readerDirection", "rightToLeft", "-readerStartChapter", "1", "-readerStartPage", "99"])
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "No reader:\n\(app.debugDescription)")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(element("reader.transition").waitForExistence(slow: 5), "No card:\n\(app.debugDescription)")
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 2) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No top bar:\n\(app.debugDescription)")
        sleep(2)
        shot("chapter-card-rtl-bars-dark")
    }
}
