import XCTest

/// The splash covers Home until every server has loaded or timed out, then
/// Home appears whole (John 2026-12-01). A server that doesn't answer in
/// time is left out and flagged in Library. Other UI tests run without the
/// splash; `-splash` turns it on.
final class LaunchSplashUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func splash(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["launchSplash"]
    }

    private func tabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval,
                               file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: timeout), .completed,
                       "The splash stayed up", file: file, line: line)
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSplashCoversHomeUntilEveryServerHasLoaded() {
        let app = XCUIApplication()
        // Every demo call takes 2 s: slow, but within the timeout.
        app.launchArguments = ["-uiTesting", "-demoServers", "-splash", "-demoLatency", "2000"]
        app.launch()
        XCTAssertTrue(splash(app).waitForExistence(timeout: 5), "No splash while Home loads:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Manga Reader"].waitForExistence(timeout: 3), "The splash never showed its name")
        attachScreenshot(app, name: "Splash")
        let row = app.staticTexts["shelf.recentlyUpdated"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "Home never loaded")
        // Whole: the other server feed is in at the same time.
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].exists, "Home showed one row before the rest")
        waitUntilGone(splash(app), timeout: 3)
        attachScreenshot(app, name: "Home after the splash")
    }

    func testServerThatDoesNotAnswerInTimeIsFlaggedInLibrary() {
        let app = XCUIApplication()
        // Every demo call takes 6 s, Home waits 1 s for each server.
        app.launchArguments = ["-uiTesting", "-demoServers", "-splash", "-demoLatency", "6000",
                               "-homeServerTimeout", "1"]
        app.launch()
        XCTAssertTrue(splash(app).waitForExistence(timeout: 5))
        // Up to 2 s of preparation, 1 s of waiting, then Home.
        let library = tabButton("Library", in: app)
        waitUntilGone(splash(app), timeout: 8)
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Home with no server in time")
        library.tap()
        let row = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No Demo Kavita row in Library:\n\(app.debugDescription)")
        XCTAssertTrue((row.value as? String ?? "").hasPrefix("Can't connect"),
                      "the row doesn't flag the server: \(row.value ?? "nil")")
        attachScreenshot(app, name: "Library with the servers flagged")
    }
}
