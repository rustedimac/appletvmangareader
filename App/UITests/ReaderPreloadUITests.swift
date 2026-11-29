import XCTest

/// Chapter preloading (docs/PRELOADING.md) on the demo series with
/// `-readerPreload`. Chapter 1 has 6 pages, chapter 2 has 5 (sizes unknown
/// until loaded, page 3 wide), chapter 3 has 4. The hidden
/// `reader.preloadStatus` reads "open <loaded>/<pages> · next <loaded>/<planned>".
final class ReaderPreloadUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerPreload", "-readerDirection", "leftToRight",
                               "-readerLayout", "single"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectLabel(indicator, "1 / 6")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var indicator: XCUIElement { app.staticTexts["reader.pageIndicator"] }
    private var status: XCUIElement { element("reader.preloadStatus") }

    private func expectLabel(_ element: XCUIElement, _ text: String, timeout: TimeInterval = 15,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "Expected \"\(text)\", got \"\(element.exists ? element.label : "<missing>")\"",
                       file: file, line: line)
    }

    private func turnForward(_ times: Int) {
        for _ in 0..<times { remote.press(.right) }
    }

    /// Opening a chapter loads all of its pages; the next chapter waits
    /// until 70% of this one is read, then loads whole, and moving into it
    /// shows it already loaded.
    func testWholeChapterThenNextChapterAtSeventyPercent() {
        launch()
        expectLabel(status, "open 6/6 · next 0/0")
        // 4 of 6 is 67%: not yet.
        turnForward(3)
        expectLabel(indicator, "4 / 6")
        expectLabel(status, "open 6/6 · next 0/0", timeout: 3)
        // 5 of 6: the next chapter preloads, all 5 pages.
        turnForward(1)
        expectLabel(indicator, "5 / 6")
        expectLabel(status, "open 6/6 · next 5/5")
        // Into chapter 2: every page is already there.
        turnForward(3)
        expectLabel(indicator, "1 / 5")
        expectLabel(status, "open 5/5 · next 0/0")
    }

    /// On a limited connection (cellular, Low Power Mode, after a memory
    /// warning) only the next chapter's opening pages load.
    func testLimitedConditionsLoadOnlyTheNextChaptersOpeningPages() {
        launch(["-preloadConditions", "limited"])
        expectLabel(status, "open 6/6 · next 0/0")
        turnForward(5)
        expectLabel(indicator, "6 / 6")
        expectLabel(status, "open 6/6 · next 4/4")
    }

    /// Low Data Mode: nothing beyond the reader's usual neighbors.
    func testLowDataModePreloadsNothing() {
        launch(["-preloadConditions", "constrained"])
        expectLabel(status, "open 0/6 · next 0/0")
        turnForward(5)
        expectLabel(indicator, "6 / 6")
        expectLabel(status, "open 0/6 · next 0/0", timeout: 3)
    }

    /// The page scrubber's thumbnails come from the preload.
    func testScrubberThumbnailsAreReady() {
        launch()
        expectLabel(status, "open 6/6 · next 0/0")
        remote.press(.down)
        XCTAssertTrue(element("reader.scrubber.page.5").waitForExistence(timeout: 5))
    }
}
