import XCTest

/// TV-SERIES-LOOKUP: on Apple TV the series page's title, authors and tags
/// take focus and look things up, and the description shows two lines with
/// More (John, 2026-11-29: the iPhone features on Apple TV too). Demo
/// servers: every series is by "Demo Author", tagged "Demo", and has a
/// description longer than two lines.
final class SeriesLookupUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        // A tab out of sight resets after 1 s, so keeping the series page
        // after Search in App is tested, not the 10 s grace.
        app = XCUIApplication.launched(extra: ["-demoServers", "-uiTestingNavigationResetDelay", "1"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .firstMatch.waitForExistence(timeout: 15), "No posters on Home")
        openFocusedPoster(app)
        XCTAssertTrue(app.buttons["series.continue"].waitForExistence(timeout: 10))
    }

    private var title: XCUIElement { app.buttons["series.title"] }
    private var panel: XCUIElement { app.element("choicePanel") }
    private var results: XCUIElement { app.element("seriesQuery") }
    private var resultPosters: XCUIElementQuery {
        results.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func waitFor(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 5,
                         file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format). Focus: \(focusedDescription())", file: file, line: line)
    }

    func testTitleOffersSearchInAppAndAPhoneCode() {
        select(title, .up)
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "Title didn't open the lookup panel")
        let inApp = app.buttons["series.lookup.app"]
        XCTAssertTrue(inApp.exists)
        waitFor(inApp, "hasFocus == true")
        // What's behind is locked while the panel is open.
        XCTAssertFalse(app.buttons["series.continue"].exists)

        // The web search is a QR code for the phone.
        select(app.buttons["series.lookup.web"], .down)
        XCTAssertTrue(app.element("series.lookup.qr").waitForExistence(timeout: 5), "No QR code")

        // Menu closes the panel, not the page, and focus goes back.
        remote.press(.menu)
        waitFor(panel, "exists == false")
        XCTAssertTrue(title.exists, "Menu left the series page")
        waitFor(title, "hasFocus == true")

        // Search in App runs the title in the Search tab (John, 2026-11-30).
        let name = title.label
        remote.press(.select)
        XCTAssertTrue(inApp.waitForExistence(timeout: 5))
        waitFor(inApp, "hasFocus == true")
        remote.press(.select)
        assertSearchTab(for: name)
    }

    func testAuthorChipSearchesTheAuthorsSeries() {
        let author = app.buttons["series.author.Demo Author"]
        select(author, .up)
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "Author didn't open the lookup panel")
        XCTAssertEqual(app.element("series.lookup.title").label, "Demo Author")
        remote.press(.menu)
        waitFor(panel, "exists == false")
        waitFor(author, "hasFocus == true")
        // Titles never contain "Demo Author": these are the author's series.
        remote.press(.select)
        let inApp = app.buttons["series.lookup.app"]
        XCTAssertTrue(inApp.waitForExistence(timeout: 5))
        waitFor(inApp, "hasFocus == true")
        remote.press(.select)
        assertSearchTab(for: "Demo Author")
    }

    private var focusedTab: XCUIElement {
        app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    /// Search in App: the Search tab shows results for `text`, headed with
    /// it; back on Home (where the test opened the
    /// series), the series page is still there.
    private func assertSearchTab(for text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'shelf.search.'"))
            .firstMatch.waitForExistence(timeout: 15), "Search in App didn't search in the Search tab", file: file, line: line)
        // Only the Search tab has these shelves (tvOS hides the tab bar and
        // its selection while the content has focus).
        // tvOS doesn't draw text the app puts in the search field, so the
        // results name the search.
        let heading = app.staticTexts["search.resultsTitle"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "results don't say what was searched", file: file, line: line)
        XCTAssertEqual(heading.label, "Results for “\(text)”", file: file, line: line)
        XCTAssertFalse(results.exists, "no separate results page any more", file: file, line: line)
        sleep(2)
        // Up into the tab bar, then over to Home: the series page is kept.
        for _ in 0..<12 where !focusedTab.exists {
            remote.press(.up)
            usleep(350_000)
        }
        let home = app.tabBars.buttons["Home"]
        for _ in 0..<8 where !home.hasFocus {
            remote.press(.left)
            usleep(350_000)
        }
        XCTAssertTrue(home.hasFocus, "couldn't focus the Home tab", file: file, line: line)
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Home lost the series page", file: file, line: line)
    }

    func testTagChipShowsEverySeriesWithTheTag() {
        select(app.buttons["series.tag.Demo"], .up)
        XCTAssertTrue(results.waitForExistence(timeout: 10), "Tag didn't open results")
        XCTAssertTrue(app.element("seriesQuery.title").label.hasPrefix("Demo · "))
        XCTAssertTrue(resultPosters.firstMatch.waitForExistence(timeout: 10), "No series for the tag")
    }

    func testDescriptionShowsTwoLinesAndMoreOpensTheRest() {
        let synopsis = app.buttons["series.synopsis"]
        XCTAssertTrue(synopsis.waitForExistence(timeout: 10), "Long description isn't a More button")
        XCTAssertEqual(synopsis.value as? String, "collapsed")
        let collapsed = synopsis.frame.height
        select(synopsis, .up)
        waitFor(synopsis, "value == 'expanded'")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertGreaterThan(synopsis.frame.height, collapsed + 20, "More didn't open the description")
        remote.press(.select)
        waitFor(synopsis, "value == 'collapsed'")
    }

    func testReadCountStaysOnTheDetailLine() {
        // "Ongoing · 0 of 4 read": the count is one phrase, never split.
        let meta = app.staticTexts["series.meta"]
        XCTAssertTrue(meta.waitForExistence(timeout: 10))
        XCTAssertTrue(meta.label.range(of: #"\d+\x{00A0}of\x{00A0}\d+\x{00A0}read"#, options: .regularExpression) != nil
                      || meta.label.range(of: #"\d+ of \d+ read"#, options: .regularExpression) != nil, meta.label)
        // Authors moved to chips, so they aren't repeated on the line.
        XCTAssertFalse(meta.label.contains("Demo Author"))
    }

    func testCoverEnlargesAndBackOrSelectCloses() {
        let cover = app.buttons["series.cover"]
        let viewer = app.element("series.coverViewer")
        select(cover, .left)
        XCTAssertTrue(viewer.waitForExistence(timeout: 5), "The cover didn't enlarge")
        let image = app.element("series.coverViewer.image")
        XCTAssertTrue(image.exists)
        XCTAssertLessThan(image.frame.height, app.windows.firstMatch.frame.height * 0.95,
                          "An enlarged view, not full screen")
        // Back closes it and focus is on the cover again.
        remote.press(.menu)
        waitFor(viewer, "exists == false")
        XCTAssertTrue(title.exists, "Back left the series page")
        waitFor(cover, "hasFocus == true")
        // The center button closes it too.
        remote.press(.select)
        XCTAssertTrue(viewer.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        remote.press(.select)
        waitFor(viewer, "exists == false")
        XCTAssertTrue(title.exists)
    }
}
