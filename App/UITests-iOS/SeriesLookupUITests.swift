import XCTest

/// IOS-21: the series page's title, authors and tags look things up
/// (John, 2026-11-29). Search in App runs in the Search tab with the text
/// in its field, and the tab the series page is on keeps it (John,
/// 2026-11-30). Demo servers: every series is by "Demo Author" and tagged
/// "Demo".
final class SeriesLookupUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(timeout: 10), "No series page")
    }

    private var results: XCUIElement { app.descendants(matching: .any)["seriesQuery"] }
    private var resultPosters: XCUIElementQuery {
        results.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    func testTagOpensEverySeriesWithIt() {
        let tag = app.buttons["series.tag.Demo"]
        XCTAssertTrue(tag.waitForExistence(timeout: 10), "No Demo tag chip")
        tag.tap()
        XCTAssertTrue(results.waitForExistence(timeout: 10), "Tag didn't open results")
        XCTAssertTrue(resultPosters.firstMatch.waitForExistence(timeout: 10), "No series for the tag")

        // A series opened from the results stays open (it bounced back to
        // the results on Apple TV, John 2026-12-03), and Back returns to
        // the results, then to the series page the tag was on.
        resultPosters.firstMatch.tap()
        let continueButton = app.buttons["series.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10), "The series didn't open")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(results.exists, "The series went back to the results")
        XCTAssertTrue(continueButton.exists, "The series page closed")
        let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        back.tap()
        XCTAssertTrue(results.waitForExistence(timeout: 5), "Back didn't return to the results")
        back.tap()
        XCTAssertTrue(tag.waitForExistence(timeout: 5), "Back didn't return to the series page")
        XCTAssertFalse(results.exists)
    }

    /// Results in the Search tab: the server shelves under the field.
    private var searchPosters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Search in App lands on the Search tab with `text` in the field and
    /// results under it, then Home still shows the series page.
    private func assertSearchTab(for text: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Search in App didn't open the Search tab", file: file, line: line)
        XCTAssertEqual(field.value as? String, text, "the search isn't in the field to refine", file: file, line: line)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'shelf.search.'"))
            .firstMatch.waitForExistence(timeout: 15), "No results for \(text)", file: file, line: line)
        XCTAssertTrue(searchPosters.firstMatch.exists, file: file, line: line)
        XCTAssertFalse(results.exists, "no separate results page any more", file: file, line: line)
        tab("Home").tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(timeout: 10),
                      "Home lost the series page", file: file, line: line)
    }

    /// The choices are always the popover pointing at what was tapped,
    /// never a centered alert or action sheet (John, 2026-12-01), and
    /// it sits close under that text.
    private func assertChoicesPopover(under anchor: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let inApp = app.buttons["Search in App"]
        XCTAssertTrue(inApp.waitForExistence(timeout: 5), "No lookup choices", file: file, line: line)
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
        assertSearchTab(for: name)
    }

    func testAuthorIsALinkAndFindsTheAuthorsSeries() {
        // The author leads the meta line ("Demo Author · …"); XCUI doesn't
        // always expose links inside Text, so tap where the name is.
        let meta = app.staticTexts["series.meta"]
        XCTAssertTrue(meta.waitForExistence(timeout: 10), "No meta line")
        meta.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 12, dy: 0)).tap()
        assertChoicesPopover(under: meta.frame)
        app.buttons["Search in App"].tap()
        // Titles never contain "Demo Author": these are the author's series.
        assertSearchTab(for: "Demo Author")
    }

    /// IOS-24: the cover enlarges over the dimmed page; a tap outside it
    /// closes the overlay and the series page is still there.
    func testCoverEnlargesAndClosesOnTapOutside() {
        let cover = app.buttons["series.cover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 10), "No cover button")
        cover.tap()
        let enlarged = app.descendants(matching: .any)["series.coverViewer.image"]
        XCTAssertTrue(enlarged.waitForExistence(timeout: 5), "Cover didn't enlarge")
        let window: CGRect = app.windows.firstMatch.frame
        XCTAssertGreaterThan(enlarged.frame.width, window.width * 0.6, "Enlarged cover is too small")
        XCTAssertLessThan(enlarged.frame.height, window.height, "The cover should be a popup, not full screen")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        XCTAssertTrue(enlarged.waitForNonExistence(timeout: 5), "Tap outside didn't close it")
        XCTAssertTrue(app.buttons["series.title"].exists)
    }
}
