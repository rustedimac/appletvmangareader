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

    private func launch(faults: String, webtoon: Bool = false, _ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerPageFaults", faults]
            + (webtoon ? ["-readerMode", "webtoon"] : []) + extra
        app.launch()
        let reader = element(webtoon ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func wait(_ element: XCUIElement, value: String, timeout: TimeInterval = 15,
                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(slow: 10), "\(element) missing", file: file, line: line)
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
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
        // Both automatic attempts fail; any third request loads, so a retry
        // shows at once.
        launch(faults: "1.0=fail2")
        let page = element("reader.page.0")
        wait(page, value: "failed")
        XCTAssertFalse(app.staticTexts["Tap to retry"].exists, "no second retry hint")
        let button = element("reader.page.retry").firstMatch
        XCTAssertTrue(button.waitForExistence(slow: 5), "Try Again is a real button")

        // A tap on the page above the card (below the top bar) doesn't retry.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)).tap()
        sleep(3)
        XCTAssertEqual(page.value as? String, "failed", "a tap off the button keeps its usual job")

        button.tap()
        wait(page, value: "loaded")
    }

    /// The card in both orientations, for a look at its proportions. A page
    /// that never loads, since a new size loads the page again.
    func testPagedFailureCardInBothOrientations() {
        launch(faults: "1.0=fail999")
        wait(element("reader.page.0"), value: "failed")
        let button = element("reader.page.retry").firstMatch
        XCTAssertTrue(button.waitForExistence(slow: 5))
        attachScreenshot("paged-failure-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2) // the rotation settles before the picture
        wait(element("reader.page.0"), value: "failed")
        XCTAssertTrue(button.waitForExistence(slow: 5))
        XCTAssertFalse(app.staticTexts["Tap to retry"].exists)
        attachScreenshot("paged-failure-landscape")
    }

    /// The next chapter's page list doesn't load. Try Again opens that
    /// chapter where turning into it does: at its first page, not at the
    /// page the reader was opened at.
    func testTryAgainOpensTheNextChapterAtItsFirstPage() {
        // Opens on chapter 1's last page; both automatic attempts for
        // chapter 2's page list fail, and any third request loads.
        launch(faults: "2.list=fail2", ["-readerLayout", "single", "-readerDirection", "leftToRight",
                                        "-readerStartPage", "5"])
        wait(element("reader.page.5"), value: "loaded")
        let right = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        right.tap()
        XCTAssertTrue(element("reader.transition").waitForExistence(slow: 5),
                      "No chapter-finished card:\n\(app.debugDescription)")
        right.tap()
        let button = app.buttons["Try Again"].firstMatch
        XCTAssertTrue(button.waitForExistence(slow: 15), "No error card:\n\(app.debugDescription)")
        button.tap()
        wait(element("reader.page.0"), value: "loaded")
    }

    /// A chapter the server lists no pages for says so, and Try Again asks
    /// for the list again.
    func testAChapterWithNoPagesSaysSo() {
        launch(faults: "2.list=empty1", ["-readerLayout", "single", "-readerDirection", "leftToRight",
                                         "-readerStartPage", "5"])
        wait(element("reader.page.5"), value: "loaded")
        let right = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        right.tap()
        XCTAssertTrue(element("reader.transition").waitForExistence(slow: 5),
                      "No chapter-finished card:\n\(app.debugDescription)")
        right.tap()
        XCTAssertTrue(app.staticTexts["The server listed no pages for this chapter."].waitForExistence(slow: 15),
                      "Nothing says why the chapter is empty:\n\(app.debugDescription)")
        app.buttons["Try Again"].firstMatch.tap()
        wait(element("reader.page.0"), value: "loaded")
    }

    func testVerticalReaderRetriesFromTheButton() {
        launch(faults: "1.0=fail2", webtoon: true)
        // While it shows the card, VoiceOver (and so XCUITest) sees the
        // card's text and its Try Again button rather than the page.
        let button = app.buttons["reader.webtoon.retry"].firstMatch
        XCTAssertTrue(button.waitForExistence(slow: 15), "Try Again is a real button:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Page 1 didn't load"].exists)
        XCTAssertFalse(app.staticTexts["Tap to retry"].exists, "no second retry hint")
        attachScreenshot("webtoon-failure-portrait")
        button.tap()
        wait(element("reader.webtoon.page.demo-1.0"), value: "loaded")
    }

    func testVerticalFailureCardInLandscape() {
        launch(faults: "1.0=fail999", webtoon: true)
        let button = app.buttons["reader.webtoon.retry"].firstMatch
        XCTAssertTrue(button.waitForExistence(slow: 15))
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2) // the rotation settles before the picture
        XCTAssertTrue(button.waitForExistence(slow: 15))
        attachScreenshot("webtoon-failure-landscape")
    }
}
