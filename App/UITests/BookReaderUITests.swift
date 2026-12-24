import XCTest

/// Drives the book reader on the demo book (`-readerDemo -readerBook`):
/// public-domain "Alice's Adventures in Wonderland", Part One (three EPUB
/// sections with a table of contents) and Part Two (plain text).
///
/// `book.page`'s value is "<section>.<page>", both one-based.
final class BookReaderUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = [], opensAt first: String = "1.1") {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra
        app.launch()
        XCTAssertTrue(element("book.reader").waitForExistence(timeout: 15))
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        expectPage(first)
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }

    private var pageValue: String { (page.value as? String) ?? "" }

    private func expectPage(_ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 10), .completed,
                       "Expected page \(value), got \(page.exists ? pageValue : "<missing>")", file: file, line: line)
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func moveFocus(to id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id)
        XCTAssertTrue(target.waitForExistence(timeout: 5), "No \(id)", file: file, line: line)
        for _ in 0..<30 {
            if target.hasFocus { return }
            let current = focused
            guard current.exists else { Thread.sleep(forTimeInterval: 0.3); continue }
            let a = current.frame, b = target.frame
            if b.midY > a.maxY { remote.press(.down) }
            else if b.midY < a.minY { remote.press(.up) }
            else if b.midX > a.midX { remote.press(.right) }
            else { remote.press(.left) }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(target.hasFocus, "Couldn't move focus to \(id)", file: file, line: line)
    }

    private func openMenu() {
        remote.holdPlayPause()
        XCTAssertTrue(element("book.menu").waitForExistence(timeout: 5))
        wait(element("book.menu.size.larger"), "hasFocus == true")
    }

    // MARK: Tests

    func testTurnsPagesForwardAndBack() {
        launch()
        XCTAssertTrue(page.label.contains("Alice was beginning"), page.label)
        XCTAssertTrue(app.staticTexts["book.position"].label.hasPrefix("Page 1 of "))
        remote.press(.right)
        expectPage("1.2")
        remote.press(.left)
        expectPage("1.1")
        // Nothing before the first page of the first chapter.
        remote.press(.left)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertFalse(element("book.edge").exists)
        expectPage("1.1")
    }

    /// Time left at a fixed 30 s a screen (`-readerPace 30`): this
    /// chapter and the whole book on the position line.
    func testPositionLineShowsTimeLeft() {
        launch(["-readerPace", "30"])
        let line = app.staticTexts["book.position"]
        wait(line, "label CONTAINS ' min left'")
        XCTAssertTrue(line.label.contains(" in book"), line.label)
    }

    func testCrossesSectionsAndChapters() {
        launch()
        // Walk to section 2.
        for _ in 0..<12 where !pageValue.hasPrefix("2.") {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
        }
        expectPage("2.1")
        XCTAssertTrue(page.label.contains("Curiouser and curiouser"), page.label)
        // Back across the section edge lands on section 1's last page.
        remote.press(.left)
        wait(page, "value BEGINSWITH '1.'")
        remote.press(.right)
        expectPage("2.1")
        // On to the end of Part One, then into Part Two (plain text).
        for _ in 0..<12 where !element("book.edge").exists {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(element("book.edge").waitForExistence(timeout: 5))
        XCTAssertTrue(element("book.edge").label.contains("Part Two"), element("book.edge").label)
        remote.press(.right)
        expectPage("1.1")
        XCTAssertTrue(page.label.contains("White Rabbit, trotting"), page.label)
    }

    /// A section that doesn't load is asked for again: the press that needs
    /// it says so, and a later press turns into it.
    func testSectionThatDidNotLoadIsAskedForAgain() {
        // The second section fails 12 times: ahead of time as the book opens
        // and at each turn inside section 1, then for the presses past
        // section 1's last page.
        launch(["-readerPageFaults", "book.1=fail12"])
        var told = false
        for _ in 0..<20 where !pageValue.hasPrefix("2.") {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
            if element("reader.notice").exists { told = true }
        }
        expectPage("2.1")
        XCTAssertTrue(told, "Nothing said the section didn't load")
    }

    func testSettingsApplyLive() {
        launch()
        openMenu()
        let size = app.staticTexts["book.menu.size.value"]
        let start = size.label
        remote.press(.select)
        wait(size, "label != '\(start)'")

        let menu = MenuRowDriver(app: app, prefix: "book.menu")
        // Automatic by default, with its Light and Dark Theme rows under it;
        // a fixed theme takes the rows away.
        menu.expectValue("theme", "Default: Automatic")
        menu.expectValue("lightTheme", "Light")
        menu.expectValue("darkTheme", "Dark")
        menu.pick("theme.sepia")
        menu.expectValue("theme", "Sepia")
        XCTAssertTrue(element("book.menu.lightTheme").waitForNonExistence(timeout: 5))

        XCTAssertEqual(element("book.menu.dimPictures").value as? String, "Off")
        // Text color is kept per theme; Sepia offers dark inks only.
        menu.pick("color.brown")
        menu.expectValue("color", "Brown")
        XCTAssertFalse(element("book.menu.color.cream").exists)

        // The demo book is English: Automatic picks Latin fonts.
        menu.expectValue("language", "Automatic")
        menu.pick("font.georgia")
        menu.expectValue("font", "Georgia")

        // Automatic by default: two on the TV's wide screen.
        menu.expectValue("columns", "Automatic")
        menu.pick("columns.1")
        menu.expectValue("columns", "One")

        // Character and Word Spacing sit under Line Spacing, Normal until
        // picked (John, 2026-12-14).
        menu.expectValue("characterSpacing", "Normal")
        menu.pick("characterSpacing.wide")
        menu.expectValue("characterSpacing", "Wide")
        menu.expectValue("wordSpacing", "Normal")
        menu.pick("wordSpacing.wider")
        menu.expectValue("wordSpacing", "Wider")

        // Menu goes back from an open list first, then closes the drawer.
        menu.press("font")
        XCTAssertTrue(element("book.menu.font.title").waitForExistence(timeout: 5))
        remote.press(.menu)
        wait(element("book.menu.font"), "hasFocus == true")

        remote.press(.menu)
        wait(element("book.menu"), "exists == false")
        expectPage("1.1")
        remote.press(.right)
        expectPage("1.2")
    }

    /// Bold Text, Margins, First-line Indent, Hyphenation, Publisher Styles
    /// and the Gray and Black themes for this series; Default goes back.
    func testBookStyleForThisSeries() {
        launch()
        openMenu()
        let menu = MenuRowDriver(app: app, prefix: "book.menu")
        menu.expectValue("boldText", "Default: Off")
        menu.pick("boldText.on")
        menu.expectValue("publisherStyles", "Default: On")
        menu.pick("publisherStyles.off")
        menu.pick("theme.gray")
        menu.expectValue("theme", "Gray")
        shot("book-style-gray-options")
        menu.pick("margins.wide")
        menu.pick("firstLineIndent.on")
        menu.pick("hyphenation.off")
        shot("book-style-layout-options")
        remote.press(.menu)
        wait(element("book.menu"), "exists == false")
        shot("book-style-gray-wide-bold")
        openMenu()
        menu.pick("boldText.default")
        menu.expectValue("boldText", "Default: Off")
        menu.pick("theme.black")
        menu.pick("margins.narrow")
        remote.press(.menu)
        wait(element("book.menu"), "exists == false")
        shot("book-style-black-narrow")
    }

    /// Direction for this series: Right to Left turns forward with Left;
    /// Default goes back to Left to Right.
    func testRightToLeftTurnsWithLeft() {
        launch()
        openMenu()
        let menu = MenuRowDriver(app: app, prefix: "book.menu")
        menu.expectValue("direction", "Default: Left to Right")
        menu.pick("direction.rightToLeft")
        menu.expectValue("direction", "Right to Left")
        remote.press(.menu)
        wait(element("book.menu"), "exists == false")
        remote.press(.left)
        expectPage("1.2")
        remote.press(.right)
        expectPage("1.1")
        openMenu()
        menu.pick("direction.default")
        menu.expectValue("direction", "Default: Left to Right")
        remote.press(.menu)
        wait(element("book.menu"), "exists == false")
        remote.press(.right)
        expectPage("1.2")
    }

    func testContentsJumpsToEntry() {
        launch()
        openMenu()
        moveFocus(to: "book.menu.tab.contents")
        remote.press(.select)
        XCTAssertTrue(element("book.toc.3").waitForExistence(timeout: 5))
        moveFocus(to: "book.toc.3")
        remote.press(.select)
        wait(element("book.menu"), "exists == false")
        expectPage("3.1")
        XCTAssertTrue(page.label.contains("queer-looking party"), page.label)
    }

    /// A book with landmarks and a page list opens at the start of its
    /// text, shows the printed page, and lists Cover in Contents.
    func testPrintPagesAndLandmarks() {
        launch(["-readerBookPrintPages"], opensAt: "2.1")
        wait(element("book.position"), "label BEGINSWITH 'p. 7 · '")
        shot("book-print-page")
        remote.press(.down)
        XCTAssertTrue(element("book.toc.Start of Text").waitForExistence(timeout: 5), "No Start of Text in Contents")
        Thread.sleep(forTimeInterval: 1)
        shot("book-landmarks")
        moveFocus(to: "book.toc.Cover")
        remote.press(.select)
        wait(element("book.menu"), "exists == false")
        expectPage("1.1")
        wait(element("book.position"), "label BEGINSWITH 'p. iii · '")
    }

    func testDownOpensContentsOnTheCurrentChapter() {
        launch()
        // Walk to section 2, as testCrossesSectionsAndChapters does.
        for _ in 0..<10 where !pageValue.hasPrefix("2.") {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(pageValue.hasPrefix("2."), "Expected section 2, got \(pageValue)")
        remote.press(.down)
        XCTAssertTrue(element("book.menu").waitForExistence(timeout: 5), "Down didn't open the drawer")
        wait(element("book.menu.tab.contents"), "isSelected == true")
        Thread.sleep(forTimeInterval: 1)
        // Section 2 is "The Pool of Tears", or "Nine Feet High" past its anchor.
        XCTAssertFalse(element("book.toc.0").hasFocus, "The first chapter has focus on page \(pageValue)")
        XCTAssertTrue(element("book.toc.1").hasFocus || element("book.toc.2").hasFocus,
                      "Neither The Pool of Tears nor Nine Feet High has focus")
        remote.press(.menu)
        wait(element("book.menu"), "exists == false")
    }

    /// Settings / Contents / Bookmarks / Search are tabs like the top bar, not radio
    /// options. Search shows its field.
    func testSectionTabsLookLikeTheTopBar() {
        launch()
        openMenu()
        let ids = ["book.menu.tab.settings", "book.menu.tab.contents", "book.menu.tab.bookmarks", "book.menu.tab.search"]
        assertSectionTabLayout(app, track: "book.menu.tabs", tabs: ids,
                               titles: ["Settings", "Contents", "Bookmarks", "Search"])
        XCTAssertTrue(element("book.menu.tab.settings").isSelected)
        moveFocus(to: "book.menu.tab.contents")
        remote.press(.select)
        wait(element("book.menu.tab.contents"), "isSelected == true")
        XCTAssertFalse(element("book.menu.tab.settings").isSelected)
        moveFocus(to: "book.menu.tab.search")
        remote.press(.select)
        wait(element("book.menu.tab.search"), "isSelected == true")
        XCTAssertTrue(element("book.search.field").waitForExistence(timeout: 5), "No search field")
    }

    /// BOK-30: a click of Up bookmarks the page on screen (a place in the
    /// text), a bigger text size keeps it on screen, the Bookmarks tab
    /// lists it and opens it, and Up again removes it.
    func testUpBookmarksThePlaceInTheText() {
        launch()
        remote.press(.right)
        expectPage("1.2")
        let ribbon = element("reader.bookmarked")
        XCTAssertFalse(ribbon.exists)
        remote.press(.up)
        XCTAssertTrue(ribbon.waitForExistence(timeout: 5), "Up didn't bookmark the page")
        XCTAssertTrue(element("reader.notice").label.contains("Press Up again to remove"),
                      element("reader.notice").label)

        // Bigger text: the pages are cut again, the bookmarked text stays on screen.
        openMenu()
        remote.press(.select)
        remote.press(.menu)
        wait(element("book.menu"), "exists == false")
        XCTAssertTrue(ribbon.waitForExistence(timeout: 5), "The bookmarked text left the screen")
        let marked = pageValue
        remote.press(.right)
        wait(ribbon, "exists == false")

        // The Bookmarks tab lists it with the page's first words and opens it.
        openMenu()
        moveFocus(to: "book.menu.tab.bookmarks")
        remote.press(.select)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'book.bookmark.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The bookmark isn't listed")
        XCTAssertTrue(row.label.contains("…"), row.label)
        remote.press(.down)
        wait(row, "hasFocus == true")
        remote.press(.select)
        wait(element("book.menu"), "exists == false")
        expectPage(marked)
        XCTAssertTrue(ribbon.waitForExistence(timeout: 5))

        remote.press(.up)
        wait(ribbon, "exists == false")
    }

    // MARK: Highlights (BOK-34)

    private var hint: XCUIElement { element("book.highlight.hint") }
    private var hintValue: String { (hint.value as? String) ?? "" }

    private func waitHint(changedFrom old: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", old), object: hint)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed, "The mark stayed on \(old)",
                       file: file, line: line)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// BOK-34: a click of Select marks the page's first sentence; Right
    /// moves to the next, Down takes in one more and Up lets it go; Select
    /// highlights it and opens its panel, where a colour applies at once;
    /// Back closes it. Select on the same words opens it again, and Remove
    /// takes it away. Back while marking drops the mark, never the book.
    func testSelectHighlightsSentences() {
        launch()
        remote.press(.right)
        expectPage("1.2")
        remote.press(.select)
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "Select didn't mark a sentence")
        let first = hintValue
        XCTAssertFalse(first.isEmpty)
        remote.press(.menu)
        wait(hint, "exists == false")
        XCTAssertTrue(page.exists, "Back closed the book")

        remote.press(.select)
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        remote.press(.right)
        waitHint(changedFrom: first)
        let second = hintValue
        remote.press(.down)
        waitHint(changedFrom: second)
        XCTAssertTrue(hintValue.hasPrefix(second) && hintValue.count > second.count, hintValue)
        shot("highlight-pick")
        remote.press(.up)
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", second), object: hint)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed, "Up didn't let the last sentence go")
        expectPage("1.2")

        // Select highlights it in yellow (the first colour) and opens its panel.
        remote.press(.select)
        let panel = element("book.highlight")
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "No highlight panel")
        XCTAssertFalse(hint.exists)
        XCTAssertTrue(element("book.highlight.text").label.contains(String(second.prefix(20))),
                      element("book.highlight.text").label)
        let yellow = element("book.highlight.color.yellow"), green = element("book.highlight.color.green")
        wait(yellow, "hasFocus == true")
        XCTAssertTrue(yellow.isSelected)
        remote.press(.down)
        wait(green, "hasFocus == true")
        remote.press(.select)
        wait(green, "isSelected == true")
        shot("highlight-panel")
        remote.press(.menu)
        wait(panel, "exists == false")
        expectPage("1.2")
        shot("highlight-page")

        // The same words open the same highlight, still green; Remove takes it.
        remote.press(.select)
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        remote.press(.right)
        waitHint(changedFrom: first)
        remote.press(.select)
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        wait(green, "isSelected == true")
        moveFocus(to: "book.highlight.remove")
        remote.press(.select)
        wait(panel, "exists == false")
        expectPage("1.2")
    }

    /// BOK-34 in Dark: the mark and the panel read on the dark page.
    func testHighlightPickInDark() {
        launch(["-uiTestingAppearance", "dark"])
        remote.press(.right)
        expectPage("1.2")
        remote.press(.select)
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        remote.press(.down)
        shot("highlight-pick-dark")
        remote.press(.select)
        XCTAssertTrue(element("book.highlight").waitForExistence(timeout: 5))
        shot("highlight-panel-dark")
    }
}
