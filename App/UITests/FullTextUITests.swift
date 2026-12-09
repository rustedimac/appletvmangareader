import XCTest

/// Cut-off text on Apple TV (docs/DESIGN_GUIDE.md, "Cut-off text"): a row
/// cuts its text to its lines until it has focus, then shows all of it.
/// Demo Suwayomi's series 1 with `-demoLongText` has chapter titles and team
/// names too long for a row.
final class FullTextUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoReleases", "-demoLongText",
                                               "-uiTestingOpenLink", "series:Demo Suwayomi:1"])
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 15), "No series page")
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testFocusedChapterRowShowsWholeText() {
        let first = app.buttons["chapter.1-1L"]
        let second = app.buttons["chapter.1-1H"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        focus(second)
        snapshot("fulltext-focus-second")
        let focusedHeight = second.frame.height
        focus(first, .up)
        snapshot("fulltext-focus-first")
        // The same text, now without focus, is back to one line.
        XCTAssertGreaterThan(focusedHeight, second.frame.height + 10,
                             "The focused row didn't grow to show its whole text")
    }
}
