import XCTest

/// The first-run welcome on iPhone and iPad (John, 2026-11-28): the title
/// was a large navigation title cut off as "Welcome to Manga Re…" that then
/// turned into a separate bar when scrolled. Now it's part of the page,
/// wrapping instead of truncating, with no navigation bar.
final class WelcomeLayoutUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testTitleIsOnThePageNotInABar() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-welcome"]
        app.launch()
        let title = app.staticTexts["welcome.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "No welcome title:\n\(app.debugDescription)")
        XCTAssertEqual(title.label, "Welcome to Manga Reader")

        // Whole title inside the screen with the form margin on both sides.
        let window: CGRect = app.windows.firstMatch.frame
        let frame: CGRect = title.frame
        XCTAssertGreaterThanOrEqual(frame.minX - window.minX, 16, "Title too close to the leading edge: \(frame)")
        XCTAssertGreaterThanOrEqual(window.maxX - frame.maxX, 16, "Title too close to the trailing edge: \(frame)")

        // No navigation bar, before or after scrolling.
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "Welcome shows a navigation bar")
        app.swipeUp()
        sleep(1)
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "Scrolling turned the title into a bar")
        XCTAssertTrue(app.buttons["welcome.start"].exists)
    }
}
