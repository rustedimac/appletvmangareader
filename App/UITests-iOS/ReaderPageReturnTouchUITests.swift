import XCTest

/// iPhone and iPad: jumping far with the page slider leaves a ↩ button with
/// the page you were on above the page bar; tapping it goes back. It shows
/// for about 8 seconds and comes back with the bars.
final class ReaderPageReturnTouchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        let shown = label.exists ? label.label : "<no page number>"
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "Expected \(text), got \(shown)", file: file, line: line)
    }

    private func launch(pinned: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoLongChapter", "30",
                               "-readerLayout", "single", "-readerDirection", "leftToRight"]
            + (pinned ? ["-readerReturnPinned"] : [])
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        XCTAssertTrue(element("reader.chrome").waitForExistence(timeout: 5))
        expectPage("1 / 30")
    }

    /// Drags the slider's thumb from the start to about the middle.
    private func jumpWithTheSlider() {
        let slider = element("reader.chrome.slider")
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        let from = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let to = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: to)
    }

    func testSliderJumpLeavesAWayBack() {
        launch(pinned: true)
        let back = element("reader.chrome.pageReturn")
        XCTAssertFalse(back.exists, "nothing to go back to yet")
        jumpWithTheSlider()

        XCTAssertTrue(back.waitForExistence(timeout: 5), "No way back after the jump:\n\(app.debugDescription)")
        XCTAssertEqual(back.label, "Back to page 1")
        let landed = element("reader.chrome.pageNumber").label
        XCTAssertNotEqual(landed, "1 / 30", "the slider moved")

        // 44 pt tall, leading edge on the page bar's, just above it.
        let bar = element("reader.chrome.play").frame
        let frame = back.frame
        XCTAssertGreaterThanOrEqual(frame.height, 44)
        XCTAssertGreaterThanOrEqual(frame.width, 44)
        XCTAssertLessThan(frame.maxY, bar.minY, "above the page bar")
        // 10 pt above the bar's glass, which reaches 2 pt above Play.
        XCTAssertEqual(bar.minY - 2 - frame.maxY, 10, accuracy: 1.5, "10 pt above the page bar")
        XCTAssertLessThan(abs(frame.minX - bar.minX), 8, "leading edges line up")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "return-to-page"
        shot.lifetime = .keepAlways
        add(shot)

        back.tap()
        expectPage("1 / 30")
        XCTAssertTrue(back.waitForExistence(timeout: 3))
        XCTAssertTrue(back.label.hasPrefix("Back to page "), "the way forward again")
        XCTAssertNotEqual(back.label, "Back to page 1")
    }

    /// The button goes after about 8 seconds and comes back with the bars.
    func testTheWayBackHidesAfterAFewSecondsAndReturnsWithTheBars() {
        launch(pinned: false)
        jumpWithTheSlider()
        let back = element("reader.chrome.pageReturn")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "No way back after the jump")
        XCTAssertTrue(back.waitForNonExistence(timeout: 12), "The way back stayed past its few seconds")
        // Hide the bars and show them again: the way back is still there.
        let centre = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        centre.tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3))
        centre.tap()
        XCTAssertTrue(element("reader.chrome").waitForExistence(timeout: 3))
        XCTAssertTrue(back.waitForExistence(timeout: 3), "The bars came back without the way back")
    }
}
