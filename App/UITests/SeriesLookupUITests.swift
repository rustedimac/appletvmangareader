import XCTest

/// TV-SERIES-LOOKUP: on Apple TV the series page's title, authors and tags
/// take focus and look things up, and the description shows three lines
/// with More (John, 2026-11-29: the iPhone features on Apple TV too). Demo
/// servers: every series is by "Demo Author", tagged "Demo", and has a
/// description longer than three lines.
final class SeriesLookupUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication.launched(extra: ["-demoServers"])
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

        // Search in App shows the title's results on top of the series page.
        let name = title.label
        remote.press(.select)
        XCTAssertTrue(inApp.waitForExistence(timeout: 5))
        waitFor(inApp, "hasFocus == true")
        remote.press(.select)
        assertResultsThenBack(for: name, returnsTo: title)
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
        assertResultsThenBack(for: "Demo Author", returnsTo: author)
    }

    /// Search in App: the results open on top of the series page, headed
    /// with what was searched and grouped by server. Back returns to the
    /// series page with focus on what opened the search, and Back again
    /// goes to Home: never out of the app (John, 2026-12-01).
    private func assertResultsThenBack(for text: String, returnsTo origin: XCUIElement,
                                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(results.waitForExistence(timeout: 10), "Search in App didn't open results", file: file, line: line)
        let heading = app.staticTexts["seriesQuery.title"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertEqual(heading.label, "Results for “\(text)”", file: file, line: line)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'shelf.search.'"))
            .firstMatch.waitForExistence(timeout: 15), "No results shelf", file: file, line: line)
        XCTAssertTrue(resultPosters.firstMatch.waitForExistence(timeout: 10), "No series in the results",
                      file: file, line: line)
        assertBackReturnsToSeries(focusing: origin, file: file, line: line)
    }

    /// Back from a page opened on the series page: the series page, with
    /// `origin` focused; Back again: Home, and the app is still running.
    private func assertBackReturnsToSeries(focusing origin: XCUIElement,
                                           file: StaticString = #filePath, line: UInt = #line) {
        remote.press(.menu)
        waitFor(results, "exists == false", timeout: 5, file: file, line: line)
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Back didn't return to the series page", file: file, line: line)
        waitFor(origin, "hasFocus == true", file: file, line: line)
        remote.press(.menu)
        waitFor(title, "exists == false", timeout: 5, file: file, line: line)
        XCTAssertEqual(app.state, .runningForeground, "Back left the app", file: file, line: line)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .firstMatch.waitForExistence(timeout: 5), "Back from the series page didn't show Home",
                      file: file, line: line)
    }

    func testTagChipShowsEverySeriesWithTheTag() {
        select(app.buttons["series.tag.Demo"], .up)
        XCTAssertTrue(results.waitForExistence(timeout: 10), "Tag didn't open results")
        XCTAssertTrue(app.element("seriesQuery.title").label.hasPrefix("Demo · "))
        XCTAssertTrue(resultPosters.firstMatch.waitForExistence(timeout: 10), "No series for the tag")
        // Focus lands on the first series once they load: with nothing
        // focused, Menu left the app instead of going back.
        waitFor(resultPosters.firstMatch, "hasFocus == true")
        assertBackReturnsToSeries(focusing: app.buttons["series.tag.Demo"])
    }

    /// Past three tags a "+N" chip brings in the rest, focus moves to the
    /// first of them, and the chip turns into "Less" (John, 2026-12-04).
    func testTagsPastThreeSitBehindAMoreChip() {
        app.terminate()
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoManyTags"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .firstMatch.waitForExistence(timeout: 15), "No posters on Home")
        openFocusedPoster(app)
        XCTAssertTrue(app.buttons["series.continue"].waitForExistence(timeout: 10))
        let tags = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.tag.'"))
        let more = app.buttons["series.tags.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No +N chip after the tags")
        XCTAssertEqual(tags.count, 3, "Three tags show before +N")
        XCTAssertTrue(app.buttons["series.author.Demo Author"].exists, "The author chip always shows")
        XCTAssertEqual(more.frame.midY, tags.element(boundBy: 0).frame.midY, accuracy: 1, "+N isn't on the tags' line")
        // +N is at the end of the chip line: up to the line, then right.
        focus(app.buttons["series.synopsis"], .up)
        remote.press(.up)
        select(more, .right)
        let less = app.buttons["series.tags.less"]
        XCTAssertTrue(less.waitForExistence(timeout: 5), "+N didn't show the rest")
        XCTAssertGreaterThan(tags.count, 3)
        waitFor(tags.element(boundBy: 3), "hasFocus == true")
    }

    /// The location line ("Demo Kavita · All Series") opens that server's
    /// library page on the series' library; Menu comes back (John,
    /// 2026-12-05).
    func testLocationOpensTheServersLibrary() {
        let location = app.buttons["series.location"]
        select(location, .up)
        let library = app.buttons["category.all"]
        XCTAssertTrue(library.waitForExistence(timeout: 10), "The location didn't open the library. Focus: \(focusedDescription())")
        waitFor(library, "value == 'selected'")
        remote.press(.menu)
        XCTAssertTrue(location.waitForExistence(timeout: 5), "Menu didn't go back to the series")
        waitFor(location, "hasFocus == true")
    }

    /// A tag's results: the first series has focus, not the tab bar, so
    /// Back goes back a page instead of leaving the app. A series opened
    /// from the results stays open (it bounced back to the results, and
    /// Back then showed every series tried), however often it's done
    /// (John, 2026-12-03).
    func testTagResultsFocusTheFirstSeriesAndOpenedSeriesStays() {
        let tag = app.buttons["series.tag.Demo"]
        select(tag, .up)
        XCTAssertTrue(results.waitForExistence(timeout: 10), "Tag didn't open results")
        let focusedPoster = results.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
        XCTAssertTrue(focusedPoster.waitForExistence(timeout: 10),
                      "No result took focus. Focus: \(focusedDescription())")
        XCTAssertEqual(focusedPoster.identifier, resultPosters.firstMatch.identifier, "Focus isn't on the first result")
        XCTAssertFalse(app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists,
                       "The tab bar has focus")

        for round in 1...3 {
            let opened = focusedPoster.identifier
            remote.press(.select)
            waitFor(results, "exists == false", timeout: 10)
            XCTAssertTrue(app.buttons["series.continue"].waitForExistence(timeout: 10),
                          "round \(round): the series didn't open")
            // It went straight back to the results before.
            Thread.sleep(forTimeInterval: 2)
            XCTAssertFalse(results.exists, "round \(round): the series went back to the results")
            XCTAssertTrue(app.buttons["series.continue"].exists, "round \(round): the series page closed")
            // Back: the results, with focus on the series that was opened.
            remote.press(.menu)
            XCTAssertTrue(results.waitForExistence(timeout: 5), "round \(round): Back didn't return to the results")
            waitFor(results.buttons[opened], "hasFocus == true")
        }
        // Back: the series page the tag was on, not a pile of the series
        // opened above; then Home.
        assertBackReturnsToSeries(focusing: tag)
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
