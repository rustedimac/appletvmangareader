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
        // A text field's accessibility frame is its whole row cell, so it
        // only shows the field sits inside the form's margins. The
        // segmented picker reports its own track, so it shows the row
        // insets: with the old zero-inset rows it sat at the cell edge.
        for id in ["serverEditor.name", "serverEditor.address"] {
            let f: CGRect = app.textFields[id].frame
            XCTAssertGreaterThanOrEqual(f.minX - window.minX, 16, "\(id) at the screen edge: \(f)")
            XCTAssertGreaterThanOrEqual(window.maxX - f.maxX, 16, "\(id) runs to the trailing edge: \(f)")
        }
        // On iOS 18 the picker's own frame is the whole cell too; its
        // segment buttons show where the track is. The track has no card
        // behind it (#211, John: like Apple TV), so it spans the cards'
        // width, its edges on the cards' edges: at the form margin like the
        // fields' cells, never at the screen edge.
        // On an iPhone in portrait the type is a menu row instead. The
        // whole row is the menu's button (a tap on its name opens it too),
        // so the button is as wide as its card: inside the side margins.
        let menu = app.buttons["serverEditor.kind"]
        if menu.exists {
            let f: CGRect = menu.frame
            XCTAssertGreaterThanOrEqual(f.minX - window.minX, 16, "Server type menu row at the screen edge: \(f)")
            XCTAssertLessThanOrEqual(f.maxX, window.maxX - 16, "Server type menu row runs to the trailing edge: \(f)")
            return
        }
        let segments = app.segmentedControls["serverEditor.kind"].buttons
        XCTAssertGreaterThan(segments.count, 1, "No server type segments:\n\(app.debugDescription)")
        let first: CGRect = segments.element(boundBy: 0).frame
        let last: CGRect = segments.element(boundBy: segments.count - 1).frame
        XCTAssertGreaterThanOrEqual(first.minX - window.minX, 16, "Server type picker at the screen edge: \(first)")
        XCTAssertGreaterThanOrEqual(window.maxX - last.maxX, 16, "Server type picker at the screen edge: \(last)")
        let name: CGRect = app.textFields["serverEditor.name"].frame
        if name.minX - window.minX < 24 {
            // The field reports its whole cell (the card): the track starts
            // on the card's edge.
            XCTAssertEqual(first.minX, name.minX, accuracy: 1,
                           "Server type picker isn't on the cards' edge: \(first) vs card \(name)")
        }
    }
}
