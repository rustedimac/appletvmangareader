import XCTest

/// iPhone and iPad: the reader's top bar has the series on top and the
/// chapter under it; the time left in the chapter follows the chapter name
/// and stays whole when the name is cut short.
final class ReaderTimeLeftTouchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func testTopBarShowsTimeLeftInsideTheBar() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerPace", "30"]
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15))
        let chrome = element("reader.chrome")
        if !chrome.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(chrome.waitForExistence(slow: 5), "No reader bar:\n\(app.debugDescription)")
        let timeLeft = element("reader.chrome.timeLeft")
        XCTAssertTrue(timeLeft.waitForExistence(slow: 5), "No time left:\n\(app.debugDescription)")
        XCTAssertTrue(timeLeft.label.hasSuffix("3 min left"), "got \"\(timeLeft.label)\"")
        let bar = chrome.frame
        let text = timeLeft.frame
        XCTAssertGreaterThanOrEqual(text.minX, bar.minX)
        XCTAssertLessThanOrEqual(text.maxX, bar.maxX, "the time left stays inside the bar")
        let close = element("reader.chrome.close").frame
        // Options sits in the bottom bar; bookmark starts the top bar's right end.
        let buttons = element("reader.chrome.bookmark").frame
        XCTAssertGreaterThanOrEqual(text.minX, close.maxX, "clear of Close")
        XCTAssertLessThanOrEqual(text.maxX, buttons.minX, "clear of the buttons on the right")
    }

    /// The series on the first line, the chapter under it with the time
    /// left after it (John, 2026-12-14). On an iPad wide enough the two
    /// share one line, the series first.
    func testSeriesFirstThenChapterAndTimeLeft() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerPace", "30"]
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15))
        let title = element("reader.chrome.title")
        if !title.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(title.waitForExistence(slow: 5), "No reader bar:\n\(app.debugDescription)")
        // The series line is a button to VoiceOver (it opens the full
        // title), so look the two up by their names, whatever their type.
        let series = title.descendants(matching: .any)["reader.chrome.titleButton"].firstMatch
        let chapter = title.descendants(matching: .any)["reader.chrome.subtitle"].firstMatch
        XCTAssertTrue(series.waitForExistence(slow: 5), "No series title:\n\(title.debugDescription)")
        XCTAssertTrue(chapter.exists, "No chapter line:\n\(title.debugDescription)")
        XCTAssertEqual(series.label, "Demo Series")
        XCTAssertEqual(chapter.label, "Chapter 1")
        let s = series.frame, c = chapter.frame
        XCTAssertGreaterThanOrEqual(s.height, 43.5, "VoiceOver's title button is under 44 pt tall (\(s))")
        if abs(s.midY - c.midY) < 4 {
            XCTAssertLessThan(s.maxX, c.minX + 1, "one line: the series first (\(s), \(c))")
        } else {
            XCTAssertLessThan(s.midY, c.midY, "the series above the chapter (\(s), \(c))")
        }
        let timeLeft = element("reader.chrome.timeLeft").frame
        XCTAssertEqual(timeLeft.midY, c.midY, accuracy: 4, "the time left on the chapter's line")
        XCTAssertGreaterThanOrEqual(timeLeft.minX, c.maxX - 1, "the time left after the chapter")
    }
}
