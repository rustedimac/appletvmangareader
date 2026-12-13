import XCTest

/// A short pass for a real iPhone or iPad (tools/ios_device_uitest.sh,
/// docs/IOS_DEVICE_TESTING.md): the app opens, the demo reader shows a page
/// and turns it. Screenshots are kept in the result bundle so a person can
/// look at the run afterwards. Runs on the simulator too.
final class DeviceSmokeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testHomeOpens() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        let home = app.tabBars.buttons["Home"].exists ? app.tabBars.buttons["Home"]
            : app.buttons.matching(NSPredicate(format: "label == 'Home'")).firstMatch
        XCTAssertTrue(home.waitForExistence(slow: 20), "No Home tab:\n\(app.debugDescription)")
        sleep(2) // let the splash finish
        keep("1-home")
    }

    func testDemoReaderTurnsAPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"]
        app.launch()
        let reader = app.descendants(matching: .any)["reader.paged"]
        XCTAssertTrue(reader.waitForExistence(slow: 20), "Reader did not appear:\n\(app.debugDescription)")
        sleep(2)
        keep("2-reader-page-1")
        // The demo series reads right to left: a left tap goes forward.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        sleep(1)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let label = app.descendants(matching: .any)["reader.chrome.pageNumber"]
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '2 / 6'"), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 10), .completed,
                       "Expected 2 / 6, got \(label.exists ? label.label : "<no page number>")")
        keep("3-reader-page-2-with-controls")
    }
}
