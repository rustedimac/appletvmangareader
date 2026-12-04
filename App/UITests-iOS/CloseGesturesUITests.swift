import XCTest

/// Every screen and overlay closes the way the platform leads people to
/// expect (docs/CONTROLS.md, "Closing and going back"; John, 2026-11-30).
/// Pushed pages swipe back from the left edge; overlays that aren't sheets
/// swipe down; a Top Shelf link's full-screen page has a ✕. Drag down and
/// tap outside for slide-up sheets are in ReaderTouchUITests and
/// BrowseBarUITests; the cover's tap outside is in SeriesLookupUITests.
final class CloseGesturesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"] + extra
        app.launch()
    }

    private var window: XCUIElement { app.windows.firstMatch }

    /// The system back swipe: from the very left edge to most of the way
    /// across, quickly.
    /// Holds at the end before lifting: on a slow simulator (GitHub's
    /// runners) the interactive pop lagged a third of the way behind the
    /// finger, so a lift right at the end let go well short of halfway and
    /// the page snapped back (both tries, PR 288's run). Holding lets the
    /// pop catch up to the finger, so the lift is past halfway.
    private func swipeBackFromEdge() {
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 2, dy: 0))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.4)
    }

    /// Swipes back once the push has settled (a swipe during the push
    /// animation isn't taken), and once more if the first didn't take: on a
    /// busy simulator XCUITest sometimes lands its first edge drag a few
    /// points in, where it's an ordinary drag. `done` says it went back.
    private func swipeBack(until done: () -> Bool) {
        sleep(1)
        swipeBackFromEdge()
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline, !done() { usleep(200_000) }
        if !done() { swipeBackFromEdge() }
    }

    /// A swipe straight down from `element`'s middle, most of the screen.
    private func swipeDown(from element: XCUIElement) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: window.frame.height * 0.45))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func openFirstSeries() {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(timeout: 10), "No series page")
    }

    // MARK: Pushed pages: swipe back from the left edge

    func testSeriesPageSwipesBack() {
        launch()
        openFirstSeries()
        swipeBack { !app.buttons["series.title"].exists }
        XCTAssertTrue(app.buttons["series.title"].waitForNonExistence(timeout: 5),
                      "Swiping from the left edge didn't go back from the series page")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch.exists)
    }

    func testServerLibrarySwipesBack() {
        launch(["-uiTestingTab", "library"])
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 15), "No Demo Kavita row:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(server.waitForNonExistence(timeout: 10), "The server's library didn't open")
        swipeBack { server.exists }
        XCTAssertTrue(server.waitForExistence(timeout: 5), "Swiping from the left edge didn't go back from the library")
    }

    func testSettingsPageSwipesBack() {
        launch(["-uiTestingTab", "settings"])
        let row = app.buttons["settings.readerDefaults"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No Default Reader Settings row:\n\(app.debugDescription)")
        row.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 10), "Default Reader Settings didn't open")
        swipeBack { row.exists }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Swiping from the left edge didn't go back to Settings")
    }

    // MARK: Overlays: swipe down

    /// The enlarged cover follows a swipe down and closes.
    func testCoverClosesOnSwipeDown() {
        launch()
        openFirstSeries()
        app.buttons["series.cover"].tap()
        let enlarged = app.descendants(matching: .any)["series.coverViewer.image"]
        XCTAssertTrue(enlarged.waitForExistence(timeout: 5), "Cover didn't enlarge")
        swipeDown(from: enlarged)
        XCTAssertTrue(enlarged.waitForNonExistence(timeout: 5), "Swipe down didn't close the cover")
        XCTAssertTrue(app.buttons["series.title"].exists, "The series page should still be there")
    }

    // MARK: Full-screen covers: a ✕

    /// A `mangareader://series` link opens the series full screen; its ✕
    /// goes back to the app (on Apple TV, Menu: TopShelfLinkUITests).
    func testLinkedSeriesClosesWithX() {
        launch(["-uiTestingOpenLink", "series:Demo Kavita:3"])
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(timeout: 15), "The link didn't open the series")
        let close = app.buttons["deepLink.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No ✕ on the linked series:\n\(app.debugDescription)")
        close.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForNonExistence(timeout: 5), "✕ didn't close the linked series")
    }

    /// The same link into a profile that asks for the parental PIN: the
    /// PIN screen has a ✕ too, so it's never a dead end.
    func testLinkPINScreenClosesWithX() {
        launch(["-uiTestingOpenLink", "series:Demo Kavita:3", "-uiTestingSeed", "pins"])
        XCTAssertTrue(app.descendants(matching: .any)["pin.title"].waitForExistence(timeout: 15), "The link didn't ask for the PIN")
        let close = app.buttons["deepLink.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No ✕ on the PIN screen:\n\(app.debugDescription)")
        close.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pin.title"].waitForNonExistence(timeout: 5), "✕ didn't close the PIN screen")
    }
}
