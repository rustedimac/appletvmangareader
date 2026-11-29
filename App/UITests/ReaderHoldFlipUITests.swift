import XCTest

/// Holding left or right flips through pages in the page reader
/// (`ArrowHoldCatcher`, MangaCore `HoldFlip`). `-readerDemoLongChapter 30`
/// gives chapter 1 thirty pages.
final class ReaderHoldFlipUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerLayout", "single",
                               "-readerDirection", "leftToRight"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var indicator: XCUIElement { app.staticTexts["reader.pageIndicator"] }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: indicator)
        let shown = indicator.exists ? indicator.label : "<missing>"
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 10), .completed,
                       "Expected \"\(text)\", got \"\(shown)\"", file: file, line: line)
    }

    /// "12 / 30" -> 12.
    private func currentPage() -> Int {
        let label = indicator.label
        let first = label.split(separator: " ").first.map(String.init) ?? ""
        return Int(first) ?? -1
    }

    func testAPressStillTurnsOnePage() {
        launch(["-readerDemoLongChapter", "30"])
        expectPage("1 / 30")
        remote.press(.right)
        expectPage("2 / 30")
        Thread.sleep(forTimeInterval: 1)
        expectPage("2 / 30")
    }

    func testHoldingFlipsSeveralPagesAndStopsOnRelease() {
        launch(["-readerDemoLongChapter", "30"])
        expectPage("1 / 30")
        remote.press(.right, forDuration: 2.5)
        Thread.sleep(forTimeInterval: 0.5)
        let landed = currentPage()
        XCTAssertGreaterThanOrEqual(landed, 5, "a 2.5 s hold flips several pages, got page \(landed)")
        XCTAssertLessThan(landed, 30, "but not the whole chapter")
        // Let go means stop.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(currentPage(), landed, "pages kept flipping after the arrow came up")
        // And back the other way.
        remote.press(.left, forDuration: 2.5)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertLessThan(currentPage(), landed - 3)
    }

    func testFlippingStopsOnTheLastPageWithoutTheChapterCard() {
        launch()
        expectPage("1 / 6")
        remote.press(.right, forDuration: 4)
        expectPage("6 / 6")
        XCTAssertFalse(element("reader.transition").exists, "holding never opens the chapter card")
        remote.press(.right)
        XCTAssertTrue(element("reader.transition").waitForExistence(timeout: 5), "a press of its own does")
    }

    func testFlippingStopsOnTheFirstPage() {
        launch(["-readerDemoLongChapter", "30"])
        expectPage("1 / 30")
        for _ in 0..<3 { remote.press(.right) }
        expectPage("4 / 30")
        remote.press(.left, forDuration: 3)
        expectPage("1 / 30")
        XCTAssertFalse(element("reader.transition").exists)
    }

    /// The page number, hidden until a tap, shows for the flipping and
    /// goes away again afterwards.
    func testPageNumberHidesAgainAfterFlipping() {
        launch(["-readerDemoLongChapter", "30", "-readerHUDOnTap"])
        XCTAssertFalse(indicator.exists, "the page number hides until a tap")
        remote.press(.right, forDuration: 2)
        XCTAssertTrue(indicator.waitForNonExistence(timeout: 8), "the page number stayed after flipping")
    }

    func testNothingFlipsWithTheThumbnailsOpen() {
        launch(["-readerDemoLongChapter", "30"])
        expectPage("1 / 30")
        remote.press(.down)
        XCTAssertTrue(element("reader.scrubber").waitForExistence(timeout: 5))
        remote.press(.right, forDuration: 2)
        remote.press(.menu)
        XCTAssertTrue(element("reader.scrubber").waitForNonExistence(timeout: 5))
        expectPage("1 / 30")
    }
}
