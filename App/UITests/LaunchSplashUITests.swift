import XCTest

/// Apple TV: the splash covers Home until every server has loaded or timed
/// out, then plays the logo motion and Home appears whole (John 2026-12-01,
/// 2026-12-07). A server that doesn't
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
        // launch() returns once the app is idle, which can be after the
        // splash is gone, so the splash itself is checked by screenshots
        // (docs/TESTING_GUIDE.md HOM-07). Here: Home appears whole, and
        // the splash goes away.
        if splash(app).exists { attachScreenshot(app, name: "Splash") }
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15), "Home never loaded")
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].exists, "Home showed one row before the rest")
        waitUntilGone(splash(app), timeout: 3)
        attachScreenshot(app, name: "Home after the splash")
    }

    func testServerThatDoesNotAnswerInTimeIsFlaggedInLibrary() {
        let app = XCUIApplication()
        // Every demo call takes 6 s, Home and its quiet recheck wait 1 s
        // for each server, and failures count from launch: the server is
        // flagged once the recheck fails too (`ServerHealth`).
        app.launchArguments = ["-uiTesting", "-demoServers", "-splash", "-demoLatency", "6000",
                               "-homeServerTimeout", "1", "-serverSettleSeconds", "0"]
        app.launch()
        waitUntilGone(splash(app), timeout: 8)
        // The splash still plays and enters Home, then names the server.
        let notice = app.descendants(matching: .any)["launchSplash.serverNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 3), "No notice naming the server that didn't answer")
        XCTAssertTrue(notice.label.contains("Demo Kavita"), "The notice doesn't name the server: \(notice.label)")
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
        let flagged = NSPredicate(format: "value BEGINSWITH %@", "Can't connect")
        let wait = XCTNSPredicateExpectation(predicate: flagged, object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: 15), .completed,
                       "the row doesn't flag the server: \(row.value ?? "nil")")
        attachScreenshot(app, name: "Library with the servers flagged")
    }
}
