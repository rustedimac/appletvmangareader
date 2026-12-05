import XCTest

/// A page that didn't load on iPhone and iPad has one way to retry: its
/// Try Again button (John 2026-12-05). No "Tap to retry" line, and a tap
/// elsewhere on the page doesn't retry. Uses the demo series with
/// `-readerPageFaults` and the demo's short retry policy (two attempts).
final class PageRetryTouchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(faults: String, webtoon: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerPageFaults", faults]
            + (webtoon ? ["-readerMode", "webtoon"] : [])
        app.launch()
        let reader = element(webtoon ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func wait(_ element: XCUIElement, value: String, timeout: TimeInterval = 15,
                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) missing", file: file, line: line)
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never became \(value); value is \(String(describing: element.value))",
                       file: file, line: line)
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPagedReaderRetriesOnlyFromTheButton() {
        launch(faults: "1.0=fail3")
        let page = element("reader.page.0")
        wait(page, value: "failed")
        XCTAssertFalse(app.staticTexts["Tap to retry"].exists, "no second retry hint")
        let button = element("reader.page.retry").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Try Again is a real button")

        // A tap on the page above the card (below the top bar) doesn't retry.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)).tap()
        sleep(1)
        XCTAssertEqual(page.value as? String, "failed", "a tap off the button keeps its usual job")

        button.tap()
        // The third request fails too, so it shows the failure again; the
        // fourth (another Try Again) loads.
        wait(page, value: "failed")
        element("reader.page.retry").firstMatch.tap()
        wait(page, value: "loaded")
    }

    /// The card in both orientations, for a look at its proportions. A page
    /// that never loads, since a new size loads the page again.
    func testPagedFailureCardInBothOrientations() {
        launch(faults: "1.0=fail999")
        wait(element("reader.page.0"), value: "failed")
        let button = element("reader.page.retry").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        attachScreenshot("paged-failure-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        wait(element("reader.page.0"), value: "failed")
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Tap to retry"].exists)
        attachScreenshot("paged-failure-landscape")
    }

    func testVerticalReaderRetriesFromTheButton() {
        launch(faults: "1.0=fail2", webtoon: true)
        // While it shows the card, VoiceOver (and so XCUITest) sees the
        // card's text and its Try Again button rather than the page.
        let button = app.buttons["reader.webtoon.retry"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "Try Again is a real button:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Page 1 didn't load"].exists)
        XCTAssertFalse(app.staticTexts["Tap to retry"].exists, "no second retry hint")
        attachScreenshot("webtoon-failure-portrait")
        button.tap()
        wait(element("reader.webtoon.page.demo-1.0"), value: "loaded")
    }

    func testVerticalFailureCardInLandscape() {
        launch(faults: "1.0=fail999", webtoon: true)
        let button = app.buttons["reader.webtoon.retry"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        attachScreenshot("webtoon-failure-landscape")
    }
}
