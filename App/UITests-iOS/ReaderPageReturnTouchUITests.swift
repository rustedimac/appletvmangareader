import XCTest

/// iPhone and iPad: jumping far with the page slider leaves a ↩ button with
/// the page you were on above the page bar; tapping it goes back.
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

    func testSliderJumpLeavesAWayBack() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoLongChapter", "30",
                               "-readerLayout", "single", "-readerDirection", "leftToRight"]
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        XCTAssertTrue(element("reader.chrome").waitForExistence(timeout: 5))
        expectPage("1 / 30")
        let back = element("reader.chrome.pageReturn")
        XCTAssertFalse(back.exists, "nothing to go back to yet")

        // Drag the slider's thumb from the start to about the middle.
        let slider = element("reader.chrome.slider")
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        let from = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let to = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: to)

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
        XCTAssertLessThan(abs(frame.minX - bar.minX), 8, "leading edges line up")

        back.tap()
        expectPage("1 / 30")
        XCTAssertTrue(back.waitForExistence(timeout: 3))
        XCTAssertTrue(back.label.hasPrefix("Back to page "), "the way forward again")
        XCTAssertNotEqual(back.label, "Back to page 1")
    }
}
