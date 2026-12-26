import XCTest

/// IOS-21: the series page's title, authors and tags look things up
/// (John, 2026-11-29). Search in App opens the results on top of the
/// series page, like a tag, so Back returns to it (John, 2026-12-04; it
/// used to switch to the Search tab). Demo servers: every series is by
/// "Demo Author" and tagged "Demo".
final class SeriesLookupUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 10), "No series page")
    }

    private var results: XCUIElement { app.descendants(matching: .any)["seriesQuery"] }
    private var resultPosters: XCUIElementQuery {
        results.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    func testTagOpensEverySeriesWithIt() {
        let tag = app.buttons["series.tag.Demo"]
        XCTAssertTrue(tag.waitForExistence(slow: 10), "No Demo tag chip")
        tag.tap()
        XCTAssertTrue(results.waitForExistence(slow: 10), "Tag didn't open results")
        XCTAssertTrue(resultPosters.firstMatch.waitForExistence(slow: 10), "No series for the tag")

        // A series opened from the results stays open (it bounced back to
        // the results on Apple TV, John 2026-12-03), and Back returns to
        // the results, then to the series page the tag was on.
        resultPosters.firstMatch.tap()
        let continueButton = app.buttons["series.continue"]
        XCTAssertTrue(continueButton.waitForExistence(slow: 10), "The series didn't open")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(results.exists, "The series went back to the results")
        XCTAssertTrue(continueButton.exists, "The series page closed")
        let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        back.tap()
        XCTAssertTrue(results.waitForExistence(slow: 5), "Back didn't return to the results")
        back.tap()
        XCTAssertTrue(tag.waitForExistence(slow: 5), "Back didn't return to the series page")
        XCTAssertFalse(results.exists)
    }

    /// Search in App opens every server's results for `text` on top of
    /// the series page, in the same tab (no Search field), and Back
    /// returns to the series page.
    private func assertResultsOnPage(for text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(results.waitForExistence(slow: 10), "Search in App didn't open the results page", file: file, line: line)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'shelf.search.'"))
            .firstMatch.waitForExistence(slow: 15), "No results for \(text)", file: file, line: line)
        XCTAssertTrue(resultPosters.firstMatch.exists, file: file, line: line)
        XCTAssertFalse(app.searchFields.firstMatch.exists, "Search in App switched to the Search tab", file: file, line: line)
        app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 5),
                      "Back didn't return to the series page", file: file, line: line)
        XCTAssertFalse(results.exists, file: file, line: line)
    }

    /// The choices are always the popover pointing at what was tapped,
    /// never a centered alert or action sheet (John, 2026-12-01), and
    /// it sits close under that text.
    private func assertChoicesPopover(under anchor: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let inApp = app.buttons["Search in App"]
        XCTAssertTrue(inApp.waitForExistence(slow: 5), "No lookup choices", file: file, line: line)
        XCTAssertTrue(app.buttons["Search the Web"].exists, file: file, line: line)
        XCTAssertFalse(app.alerts.firstMatch.exists, "The choices came up as an alert", file: file, line: line)
        XCTAssertFalse(app.sheets.firstMatch.exists, "The choices came up as an action sheet", file: file, line: line)
        XCTAssertFalse(app.buttons["Cancel"].exists, "A popover has no Cancel button", file: file, line: line)
        XCTAssertLessThan(abs(inApp.frame.minY - anchor.maxY), 260,
                          "The choices aren't next to the tapped text", file: file, line: line)
    }

    func testTitleOffersAppAndWebSearch() {
        let title = app.buttons["series.title"]
        let name = title.label
        // The same popover every time.
        for _ in 0..<3 {
            title.tap()
            assertChoicesPopover(under: title.frame)
            // Outside the popover (the tap only closes it).
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
            XCTAssertTrue(app.buttons["Search in App"].waitForNonExistence(timeout: 5), "Tap outside didn't close it")
        }
        title.tap()
        assertChoicesPopover(under: title.frame)
        app.buttons["Search in App"].tap()
        assertResultsOnPage(for: name)
    }

    func testAuthorIsALinkAndFindsTheAuthorsSeries() {
        // The author leads the meta line ("Demo Author · …"); XCUI doesn't
        // always expose links inside Text, so tap where the name is.
        let meta = app.staticTexts["series.meta"]
        XCTAssertTrue(meta.waitForExistence(slow: 10), "No meta line")
        // On the first line: the line wraps in full now, so its middle can
        // be the second line.
        meta.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 12, dy: 10)).tap()
        assertChoicesPopover(under: meta.frame)
        app.buttons["Search in App"].tap()
        // Titles never contain "Demo Author": these are the author's series.
        assertResultsOnPage(for: "Demo Author")
    }

    /// IOS-24: the cover enlarges over the dimmed page; a tap outside it
    /// closes the overlay and the series page is still there.
    func testCoverEnlargesAndClosesOnTapOutside() {
        let cover = app.buttons["series.cover"]
        XCTAssertTrue(cover.waitForExistence(slow: 10), "No cover button")
        cover.tap()
        let enlarged = app.descendants(matching: .any)["series.coverViewer.image"]
        XCTAssertTrue(enlarged.waitForExistence(slow: 5), "Cover didn't enlarge")
        let window: CGRect = app.windows.firstMatch.frame
        XCTAssertGreaterThan(enlarged.frame.width, window.width * 0.6, "Enlarged cover is too small")
        XCTAssertLessThan(enlarged.frame.height, window.height, "The cover should be a popup, not full screen")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        XCTAssertTrue(enlarged.waitForNonExistence(timeout: 5), "Tap outside didn't close it")
        XCTAssertTrue(app.buttons["series.title"].exists)
    }
}
