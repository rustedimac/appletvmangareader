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
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: timeout * ciSlow), .completed,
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
        let row = app.staticTexts["shelf.recentlyUpdated"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "Home never loaded")
        // Whole: the other server feed is in at the same time.
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].exists, "Home showed one row before the rest")
        // Gone soon after Home is whole. 10 s, not 3, for GitHub's xcode-27
        // runners, where each query takes seconds: this test ran 73 s there
        // vs 8.5 s on the Mac, and its recording shows Home without the
        // splash when the 3 s wait ran out (PR #269, 2026-12-04).
        waitUntilGone(splash(app), timeout: 10)
        attachScreenshot(app, name: "Home after the splash")
    }

    func testReduceMotionShowsTheLastFrameThenHome() {
        let app = XCUIApplication()
        // The Reduce Motion path without changing the simulator's setting.
        app.launchArguments = ["-uiTesting", "-demoServers", "-splash", "-splashReduceMotion", "-demoLatency", "2000"]
        app.launch()
        if splash(app).exists { attachScreenshot(app, name: "Splash, Reduce Motion") }
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(slow: 15), "Home never loaded")
        waitUntilGone(splash(app), timeout: 10)
        attachScreenshot(app, name: "Home after the Reduce Motion splash")
    }

    func testWaitsUntilSavedDataCanBeRead() {
        let app = XCUIApplication()
        // As when iOS starts the app before the first unlock after a restart.
        // 15 s, since the app takes up to 9 s to come in without a wait.
        app.launchArguments = ["-uiTesting", "-sharedDevice", "-uiTestingSeed", "pins", "-uiTestingSavedDataLocked", "15"]
        let started = Date()
        app.launch()
        if splash(app).exists { attachScreenshot(app, name: "Waiting for saved data") }
        XCTAssertTrue(app.descendants(matching: .any)["profilePicker.Me"].waitForExistence(slow: 20),
                      "The app never came in after saved data could be read")
        XCTAssertGreaterThan(Date().timeIntervalSince(started), 15, "The app came in before saved data could be read")
        attachScreenshot(app, name: "Who's reading after the wait")
    }

    func testServerThatDoesNotAnswerInTimeIsFlaggedInLibrary() {
        let app = XCUIApplication()
        // Every demo call takes 6 s, Home and its quiet recheck wait 1 s
        // for each server, and failures count from launch: the server is
        // flagged once the recheck fails too (`ServerHealth`).
        app.launchArguments = ["-uiTesting", "-demoServers", "-splash", "-demoLatency", "6000",
                               "-homeServerTimeout", "1", "-serverSettleSeconds", "0"]
        app.launch()
                let library = tabButton("Library", in: app)
        // The splash still plays when Home stops waiting, and the app
        // comes in with a note naming the server (John 2026-12-07).
        waitUntilGone(splash(app), timeout: 10)
        let banner = app.descendants(matching: .any)["slowServersBanner"]
        XCTAssertTrue(banner.waitForExistence(slow: 3), "No note about the server that didn't answer")
        XCTAssertTrue(banner.label.contains("Demo Kavita"), "The note doesn't name the server: \(banner.label)")
        attachScreenshot(app, name: "Home with no server in time")
        XCTAssertTrue(library.waitForExistence(slow: 5))
        library.tap()
        let row = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(row.waitForExistence(slow: 10), "No Demo Kavita row in Library:\n\(app.debugDescription)")
        let flagged = NSPredicate(format: "value BEGINSWITH %@", "Can't connect")
        let wait = XCTNSPredicateExpectation(predicate: flagged, object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: 15 * ciSlow), .completed,
                       "the row doesn't flag the server: \(row.value ?? "nil")")
        attachScreenshot(app, name: "Library with the servers flagged")
    }
}
