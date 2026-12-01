import XCTest

/// Apple TV: the splash covers Home until every server has loaded or timed
/// out, then Home appears whole (John 2026-12-01). A server that doesn't
/// answer in time puts the "!" on the Library tab. Other UI tests run
/// without the splash; `-splash` turns it on.
final class LaunchSplashUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func splash(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["launchSplash"]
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
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15), "Home never loaded")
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
        waitUntilGone(splash(app), timeout: 8)
        attachScreenshot(app, name: "Home with no server in time")
        // The tab's badge (`TVTabBadge`) isn't in the accessibility tree;
        // the server's Library row says the same thing.
        let remote = XCUIRemote.shared
        for _ in 0..<4 where !app.tabBars.buttons["Home"].hasFocus {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.5)
        }
        remote.press(.right)
        Thread.sleep(forTimeInterval: 1)
        let row = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No Demo Kavita row in Library:\n\(app.debugDescription)")
        XCTAssertTrue((row.value as? String ?? "").hasPrefix("Can't connect"),
                      "the row doesn't flag the server: \(row.value ?? "nil")")
        attachScreenshot(app, name: "Library with the servers flagged")
    }
}
