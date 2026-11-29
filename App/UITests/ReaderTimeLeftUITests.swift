import XCTest

/// "· 3 min left" beside the page number (`ReaderSession.timeLeftMinutes`,
/// MangaCore `ReadingPace`) and the clock a tap shows on Apple TV. The pace
/// is fixed with `-readerPace <seconds a page>`; `-readerHUDPinned` keeps
/// what a tap shows on screen, since XCUITest can't tap the touch surface.
final class ReaderTimeLeftUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        let webtoon = extra.contains("webtoon")
        let reader = element(webtoon ? "reader.webtoon" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var timeLeft: XCUIElement { element("reader.timeLeft") }

    private func expectTimeLeft(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label == %@", text)
        let exp = XCTNSPredicateExpectation(predicate: predicate, object: timeLeft)
        let got = XCTWaiter().wait(for: [exp], timeout: 10)
        let shown = timeLeft.exists ? timeLeft.label : "<missing>"
        XCTAssertEqual(got, .completed, "Expected \"\(text)\", got \"\(shown)\"", file: file, line: line)
    }

    /// Chapter 1 has 6 pages. At 30 seconds a page: 5 pages left is 3
    /// minutes, 4 is 2, and the last page shows nothing.
    func testTimeLeftCountsDownAndGoesOnTheLastPage() {
        launch(["-readerLayout", "single", "-readerPace", "30"])
        expectTimeLeft("About 3 minutes left in this chapter")
        remote.press(.left)
        expectTimeLeft("About 2 minutes left in this chapter")
        for _ in 0..<4 { remote.press(.left) }
        let indicator = app.staticTexts["reader.pageIndicator"]
        let last = NSPredicate(format: "label == %@", "6 / 6")
        let exp = XCTNSPredicateExpectation(predicate: last, object: indicator)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 10), .completed)
        XCTAssertTrue(timeLeft.waitForNonExistence(timeout: 3), "nothing is left on the last page")
    }

    /// A spread counts both its pages: on pages 2–3 of 6, three are left.
    func testSpreadCountsFromItsLastPage() {
        launch(["-readerPace", "60"])
        expectTimeLeft("About 5 minutes left in this chapter")
        remote.press(.left)
        expectTimeLeft("About 3 minutes left in this chapter")
    }

    func testNothingShowsWithoutAPace() {
        launch(["-readerLayout", "single"])
        XCTAssertTrue(app.staticTexts["reader.pageIndicator"].waitForExistence(timeout: 10))
        XCTAssertFalse(timeLeft.exists, "no pace yet, so no time left")
    }

    func testVerticalReaderShowsTimeLeft() {
        launch(["-readerMode", "webtoon", "-readerPace", "30"])
        expectTimeLeft("About 3 minutes left in this chapter")
    }

    /// The clock mirrors the "Hold for options" hint: same height, same
    /// line, each 60 pt from its side of the screen.
    func testClockMirrorsTheOptionsHint() {
        launch(["-readerLayout", "single", "-readerHUDPinned"])
        let clock = element("reader.hud.clock")
        let hint = element("reader.hud.hint")
        XCTAssertTrue(clock.waitForExistence(timeout: 10), "No clock:\n\(app.debugDescription)")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        let screen = app.windows.firstMatch.frame
        let c = clock.frame
        let h = hint.frame
        XCTAssertEqual(c.minX, 60, accuracy: 1, "clock: 60 pt from the left edge")
        XCTAssertEqual(screen.maxX - h.maxX, 60, accuracy: 1, "hint: 60 pt from the right edge")
        XCTAssertEqual(c.height, h.height, accuracy: 1, "same pill height")
        XCTAssertEqual(c.midY, h.midY, accuracy: 1, "on one line")
        let value = clock.value as? String ?? ""
        XCTAssertTrue(value.contains(":"), "the clock shows the time, got \"\(value)\"")
    }
}
