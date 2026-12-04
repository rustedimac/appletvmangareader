import XCTest

/// Going back after a jump (`ReaderPageReturn`, MangaCore `PageReturn`):
/// jumping far with the page thumbnails offers "Click to go back to page N"
/// and a click takes it. `-readerDemoLongChapter 30` gives chapter 1 thirty
/// pages; `-readerReturnPinned` keeps the offer on screen.
final class ReaderPageReturnUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoLongChapter", "30",
                               "-readerLayout", "single", "-readerDirection", "leftToRight",
                               "-readerReturnPinned"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private func thumb(_ page: Int) -> XCUIElement { element("reader.scrubber.page.\(page)") }
    private var offer: XCUIElement { element("reader.returnOffer") }
    private var indicator: XCUIElement { app.staticTexts["reader.pageIndicator"] }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        let shown = element.exists ? element.label : "<missing>"
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format); label \"\(shown)\"", file: file, line: line)
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(indicator, "label == '\(text)'", file: file, line: line)
    }

    /// Opens the thumbnails from the page and jumps ten pages on.
    private func jumpTenPagesOn(from page: Int) {
        remote.press(.down)
        XCTAssertTrue(element("reader.scrubber").waitForExistence(timeout: 5))
        wait(thumb(page), "hasFocus == true")
        remote.press(.down)
        wait(thumb(page + 10), "hasFocus == true")
        remote.press(.select)
        wait(element("reader.scrubber"), "exists == false")
    }

    func testClickGoesBackAndASecondClickReturns() {
        launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectPage("1 / 30")
        XCTAssertFalse(offer.exists, "nothing to go back to yet")
        jumpTenPagesOn(from: 0)
        expectPage("11 / 30")
        wait(offer, "label == 'Click to go back to page 1'")
        remote.press(.select)
        expectPage("1 / 30")
        wait(offer, "label == 'Click to go back to page 11'")
        remote.press(.select)
        expectPage("11 / 30")
        wait(offer, "label == 'Click to go back to page 1'")
    }

    /// The offer sits in the row above the page number, centered like it.
    func testOfferSitsAboveThePageNumber() {
        launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectPage("1 / 30")
        jumpTenPagesOn(from: 0)
        wait(offer, "exists == true")
        let o = offer.frame
        let p = indicator.frame
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(o.midX, screen.midX, accuracy: 1, "centered")
        XCTAssertEqual(p.midX, screen.midX, accuracy: 1)
        XCTAssertLessThan(o.maxY, p.minY, "above the page number, not over it")
        XCTAssertLessThanOrEqual(p.minY - o.maxY, 30, "and close to it")
    }

    func testThumbnailsMarkThePageYouWereOn() {
        launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectPage("1 / 30")
        jumpTenPagesOn(from: 0)
        expectPage("11 / 30")
        remote.press(.down)
        XCTAssertTrue(element("reader.scrubber").waitForExistence(timeout: 5))
        wait(thumb(10), "hasFocus == true")
        // Ten pages back: page 1's caption says it's where a click returns.
        remote.press(.up)
        wait(thumb(0), "hasFocus == true")
        wait(element("reader.scrubber.before"), "label == '1 · Before'")
    }

    func testReadingOnForgetsTheWayBack() {
        launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectPage("1 / 30")
        jumpTenPagesOn(from: 0)
        wait(offer, "exists == true")
        for _ in 0..<5 { remote.press(.right) }
        expectPage("16 / 30")
        wait(offer, "exists == false")
        // A click is back to doing nothing here.
        remote.press(.select)
        Thread.sleep(forTimeInterval: 0.5)
        expectPage("16 / 30")
    }

    func testAJumpNextDoorOffersNothing() {
        launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectPage("1 / 30")
        remote.press(.down)
        XCTAssertTrue(element("reader.scrubber").waitForExistence(timeout: 5))
        wait(thumb(0), "hasFocus == true")
        remote.press(.right)
        remote.press(.right)
        wait(thumb(2), "hasFocus == true")
        remote.press(.select)
        expectPage("3 / 30")
        XCTAssertFalse(offer.exists)
    }
}
