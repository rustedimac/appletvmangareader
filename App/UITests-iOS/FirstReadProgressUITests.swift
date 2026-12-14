import XCTest

/// John, 2026-12-08: reading a series never read before left its poster
/// without a progress bar; posters that counted chapters counted finished
/// chapters only. Nothing is read at launch here; after a few pages of
/// chapter 1 the poster says how far along it is. TESTING_GUIDE LIB-03.
final class FirstReadProgressUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    func testFirstReadShowsProgressBar() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-readerDirectionCueOff", "1"]
        app.launch()
        openServer("Demo Kavita")
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(slow: 10), "No poster 1:\n\(app.debugDescription)")
        XCTAssertFalse(posterValue(poster).contains("percent read"), "A series never read has a bar: \(posterValue(poster))")

        poster.tap()
        let start = element("series.continue")
        XCTAssertTrue(start.waitForExistence(slow: 10), "No Start button:\n\(app.debugDescription)")
        start.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "Reader didn't open")
        // Five pages into chapter 1 (right to left: a swipe to the right
        // turns forward).
        for _ in 0..<5 {
            point(0.25, 0.5).press(forDuration: 0.01, thenDragTo: point(0.7, 0.5),
                                   withVelocity: .fast, thenHoldForDuration: 0)
            sleep(1)
        }
        let close = element("reader.chrome.close")
        if !close.waitForExistence(timeout: 3) { point(0.5, 0.5).tap() }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button")
        close.tap()
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 5 * ciSlow), "Reader didn't close")
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(poster.waitForExistence(slow: 10), "Not back on the grid:\n\(app.debugDescription)")
        let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'percent read'"), object: poster)
        XCTAssertEqual(XCTWaiter().wait(for: [shows], timeout: 15 * ciSlow), .completed,
                       "No bar after reading a series for the first time: \(posterValue(poster))")
        XCTAssertFalse(posterValue(poster).contains(" 0 percent read"), posterValue(poster))
    }

    private func posterValue(_ poster: XCUIElement) -> String {
        String(describing: poster.value ?? "")
    }

    private func openServer(_ name: String) {
        let library = tab("Library")
        XCTAssertTrue(library.waitForExistence(slow: 15), "No Library tab")
        library.tap()
        let server = app.buttons["library.server.\(name)"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No server list:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(slow: 10), "No posters")
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }
}
