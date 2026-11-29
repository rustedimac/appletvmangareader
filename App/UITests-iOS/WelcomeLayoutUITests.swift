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

    /// Add Server from the welcome: text fields and the server type picker
    /// sit inside the form inset like the headers and footers, not at the
    /// screen edge (John, 2026-11-28).
    func testServerEditorRowsKeepTheFormInset() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-welcome"]
        app.launch()
        // Start Reading is below the fold on iPhone (lazy list): wait for
        // the title, which is at the top.
        XCTAssertTrue(app.staticTexts["welcome.title"].waitForExistence(timeout: 15), "No welcome:\n\(app.debugDescription)")
        // Below the fold on iPhone; the list is lazy, so scroll to it.
        let add = app.buttons["welcome.addServer"]
        for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeUp() }
        XCTAssertTrue(add.isHittable, "No Add Server:\n\(app.debugDescription)")
        add.tap()
        let address = app.textFields["serverEditor.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 5), "No address field:\n\(app.debugDescription)")
        let window: CGRect = app.windows.firstMatch.frame
        // A field in a normal row starts at the form inset plus the row's
        // own padding (iPhone ~36 pt, iPad more); the bug put it at ~13 pt.
        for id in ["serverEditor.name", "serverEditor.address"] {
            let f: CGRect = app.textFields[id].frame
            XCTAssertGreaterThanOrEqual(f.minX - window.minX, 28, "\(id) at the screen edge: \(f)")
            XCTAssertGreaterThanOrEqual(window.maxX - f.maxX, 16, "\(id) runs to the trailing edge: \(f)")
        }
        let kind: CGRect = app.segmentedControls["serverEditor.kind"].frame
        XCTAssertGreaterThanOrEqual(kind.minX - window.minX, 28, "Server type picker at the screen edge: \(kind)")
        XCTAssertGreaterThanOrEqual(window.maxX - kind.maxX, 28, "Server type picker at the screen edge: \(kind)")
    }
}
