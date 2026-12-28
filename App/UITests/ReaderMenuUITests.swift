import XCTest

/// Drives the in-reader menu on the demo series (`-readerDemo`). Chapter 1
/// has 6 pages with page 4 wide, so in two-page layout it reads
/// 1 | 2–3 | 4 | 5–6. Chapter 3 has 4 pages.
final class ReaderMenuUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectIndicator("1 / 6")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private func menuItem(_ id: String) -> XCUIElement { element("reader.menu.\(id)") }
    private var indicator: XCUIElement { app.staticTexts["reader.pageIndicator"] }

    private func expectIndicator(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: indicator)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 10), .completed,
                       "Expected page indicator \"\(text)\", got \"\(indicator.exists ? indicator.label : "<missing>")\"",
                       file: file, line: line)
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 5,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private var menu: MenuRowDriver { MenuRowDriver(app: app, prefix: "reader.menu") }

    private func openMenu() {
        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        wait(menuItem("mode"), "hasFocus == true")
    }

    private func closeMenu() {
        remote.press(.menu)
        wait(element("reader.menu"), "exists == false")
    }

    private func moveFocus(to id: String, file: StaticString = #filePath, line: UInt = #line) {
        menu.moveFocus(to: id, file: file, line: line)
    }

    private func choose(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        menu.press(id, file: file, line: line)
    }

    // MARK: Tests

    func testOpensOnCurrentModeWithPagedRows() {
        launch()
        openMenu()
        menu.expectValue("mode", "Paged")
        menu.expectValue("layout", "Two Pages")
        menu.expectValue("direction", "Right to Left")
        menu.expectValue("firstPageAlone", "On")
        // Help shows for the focused row only, in the strip at the bottom.
        XCTAssertFalse(menuItem("firstPageAlone.hint").exists)
        moveFocus(to: "firstPageAlone")
        wait(menuItem("help"), "label BEGINSWITH 'If the two halves of a spread'")
        XCTAssertFalse(menuItem("shiftPairing").exists)   // folded into Cover on Its Own Page
        menu.expectValue("background", "Automatic")
        XCTAssertFalse(menuItem("webtoonWidth").exists)
        XCTAssertEqual(menuItem("position").label, "Page 1 of 6")
        // Rows, not chips: no option of any row is on screen until its row is opened.
        XCTAssertFalse(menuItem("mode.webtoon").exists)
        XCTAssertFalse(menuItem("layout.single").exists)
    }

    /// A row with a chevron slides its choices in on the panel over the
    /// rows; Menu closes it without changing anything, a second Menu closes
    /// the drawer.
    func testRowOpensChoicesAndMenuGoesBack() {
        launch()
        openMenu()
        choose("direction")
        wait(menuItem("direction.rightToLeft"), "hasFocus == true")
        XCTAssertTrue(menuItem("direction.rightToLeft").isSelected)
        XCTAssertTrue(element("choicePanel").exists)
        // The rows behind are locked (and hidden from VoiceOver) while it's open.
        XCTAssertFalse(menuItem("mode").exists)
        remote.press(.menu)
        wait(menuItem("direction"), "hasFocus == true")
        XCTAssertTrue(element("reader.menu").exists)
        menu.expectValue("direction", "Right to Left")
        closeMenu()
    }

    /// John (2026-11-28): opening a setting must not collapse the rows and
    /// scroll back afterwards. The choices slide in from the right edge over
    /// the drawer, and the row lower down the list is exactly where it was
    /// when they close, with focus back on it.
    func testChoicesPanelSlidesInAndRowsStayPut() {
        launch()
        openMenu()
        moveFocus(to: "picture.color")
        Thread.sleep(forTimeInterval: 0.6)   // let the scroll settle
        let before = menuItem("picture.color").frame
        remote.press(.select)
        let panel = element("choicePanel")
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "no choices panel")
        XCTAssertTrue(menuItem("picture.color.title").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)   // slide-in
        let screen = app.windows.firstMatch.frame
        let scale = screen.width / 1920
        XCTAssertEqual(panel.frame.maxX, screen.maxX, accuracy: 2, "the panel isn't on the right edge")
        XCTAssertEqual(panel.frame.width, 720 * scale, accuracy: 4, "the panel isn't 720 pt wide")
        XCTAssertEqual(panel.frame.height, screen.height, accuracy: 2, "the panel isn't full height")
        remote.press(.menu)
        wait(panel, "exists == false")
        wait(menuItem("picture.color"), "hasFocus == true")
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertEqual(menuItem("picture.color").frame.minY, before.minY, accuracy: 2,
                       "the rows moved while the choices were open")
        XCTAssertTrue(element("reader.menu").exists)
        closeMenu()
    }

    func testSingleLayoutAppliesLiveAndHidesPairing() {
        launch()
        openMenu()
        menu.pick("layout.single")
        menu.expectValue("layout", "Single Page")
        wait(menuItem("firstPageAlone"), "exists == false")
        closeMenu()
        remote.press(.left)
        expectIndicator("2 / 6")
        remote.press(.left)
        expectIndicator("3 / 6")
    }

    /// Cover on Its Own Page is the one pairing fix: Off re-pairs the spreads
    /// (what "Shift by one" used to do), On puts them back.
    func testFirstPageAloneRepairsPairsBothWays() {
        launch()
        openMenu()
        menu.setToggle("firstPageAlone", on: false)
        // The cover now pairs with page 2 behind the menu.
        wait(menuItem("position"), "label == 'Pages 1–2 of 6'")
        closeMenu()
        expectIndicator("1–2 / 6")
        remote.press(.left)
        expectIndicator("3 / 6")       // page 3 can't pair with the wide page 4
        openMenu()
        menu.setToggle("firstPageAlone", on: true)
        closeMenu()
        expectIndicator("2–3 / 6")
    }

    /// Flipping First Page Alone off and back on returns to the very pages
    /// that were on screen, however many times (John 2026-12-03: each flip
    /// used to walk back a page until the cover).
    func testFirstPageAloneOffAndOnAgainKeepsThePages() {
        launch()
        remote.press(.left)
        expectIndicator("2–3 / 6")
        openMenu()
        for _ in 0..<3 {
            menu.setToggle("firstPageAlone", on: false)
            wait(menuItem("position"), "label == 'Pages 1–2 of 6'")
            menu.setToggle("firstPageAlone", on: true)
            wait(menuItem("position"), "label == 'Pages 2–3 of 6'")
        }
        closeMenu()
        expectIndicator("2–3 / 6")
    }

    func testDirectionLeftToRight() {
        launch()
        openMenu()
        menu.pick("direction.leftToRight")
        menu.expectValue("direction", "Left to Right")
        closeMenu()
        remote.press(.right)
        expectIndicator("2–3 / 6")
        remote.press(.left)
        expectIndicator("1 / 6")
    }

    func testVerticalModeSwapsRowsAndSetsWidth() {
        launch()
        openMenu()
        menu.pick("mode.webtoon")
        menu.expectValue("mode", "Vertical Scroll")
        XCTAssertTrue(element("reader.webtoon").waitForExistence(timeout: 5))
        wait(menuItem("layout"), "exists == false")
        XCTAssertFalse(menuItem("firstPageAlone").exists)
        menu.expectValue("webtoonWidth", "60%")
        menu.pick("webtoonWidth.80")
        menu.expectValue("webtoonWidth", "80%")
        // Back to paged: the paged rows come back with their old values.
        menu.pick("mode.paged")
        menu.expectValue("layout", "Two Pages")
        closeMenu()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 5))
        remote.press(.left)
        expectIndicator("2–3 / 6")
    }

    func testBackgroundChoice() {
        launch()
        openMenu()
        menu.pick("background.white")
        menu.expectValue("background", "White")
    }

    func testChapterListJumpsToChapter() {
        launch()
        openMenu()
        choose("tab.chapters")
        // The open chapter is marked and focused.
        wait(menuItem("chapter.demo-1"), "hasFocus == true")
        XCTAssertTrue(menuItem("chapter.demo-1").isSelected)
        choose("chapter.demo-3")
        wait(element("reader.menu"), "exists == false")
        expectIndicator("1 / 4")
    }

    func testChapterListReturnsToTheExactPageLeft() {
        launch()
        remote.press(.left)
        remote.press(.left)
        expectIndicator("4 / 6")
        openMenu()
        choose("tab.chapters")
        choose("chapter.demo-3")
        expectIndicator("1 / 4")
        openMenu()
        choose("tab.chapters")
        choose("chapter.demo-1")
        wait(element("reader.menu"), "exists == false")
        expectIndicator("4 / 6")
    }

    /// A PDF chapter with an outline gets a Contents tab; picking a row
    /// jumps to its page. The outline loads in the background, so if the
    /// menu was opened before it arrived, reopen it once.
    func testPDFChaptersTabListsItsOwnChapters() {
        launch(["-readerDemoPDF", "1"])
        openMenu()
        choose("tab.chapters")
        if !menuItem("outline.0").waitForExistence(timeout: 10) {
            closeMenu()
            openMenu()
            choose("tab.chapters")
        }
        // The PDF's own chapters come first; the one you're in is marked.
        XCTAssertTrue(menuItem("outline.0").waitForExistence(timeout: 10), "No PDF chapters in the Chapters tab")
        XCTAssertTrue(menuItem("outline.0").isSelected)
        // Row 3 is "Landfall", page index 4: page 5, paired with 6 in Two Pages.
        choose("outline.3")
        wait(element("reader.menu"), "exists == false")
        expectIndicator("5–6 / 6")
    }

    /// A PDF chapter gets a fourth tab, Search, drawn like the others; it
    /// holds the search field. Other chapters keep three tabs
    /// (testSectionTabsLookLikeTheTopBar). Typing isn't driven here: the
    /// tvOS keyboard is slow in UI tests, so PDFTextTests cover the words.
    func testPDFHasASearchTab() {
        launch(["-readerDemoPDF", "1"])
        openMenu()
        let ids = ["tab.settings", "tab.chapters", "tab.bookmarks", "tab.search"]
        assertSectionTabLayout(app, track: "reader.menu.tabs", tabs: ids.map { "reader.menu.\($0)" },
                               titles: ["Settings", "Chapters", "Bookmarks", "Search"])
        choose("tab.search")
        wait(menuItem("tab.search"), "isSelected == true")
        XCTAssertTrue(element("reader.search.field").waitForExistence(timeout: 5), "No search field")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "pdf-search-tab"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testNoPDFChaptersWithoutOutline() {
        launch()
        openMenu()
        choose("tab.chapters")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(menuItem("outline.0").exists, "A demo without an outline lists PDF chapters")
    }

    /// The Settings tab has two leading lines only (docs/DESIGN_GUIDE.md,
    /// "Two leading lines"): cards and headings on the drawer's edge, and
    /// the help strip, captions and the Controls legend on the rows' text
    /// line, 30 pt in. The help strip stays put whichever row has focus.
    func testSettingsTabLeadingLines() {
        for appearance in ["dark", "light"] {
            checkSettingsTabLeadingLines(appearance)
            app.terminate()
        }
    }

    private func checkSettingsTabLeadingLines(_ appearance: String) {
        launch(["-uiTestingAppearance", appearance])
        openMenu()
        let edge = menuItem("layout").frame.minX
        let textLine = edge + 30
        let trailing = menuItem("layout").frame.maxX
        for id in ["direction", "picture", "picture.reset", "makeDefault", "controls"] {
            XCTAssertEqual(menuItem(id).frame.minX, edge, accuracy: 0.5, "\(id) starts on the rows' edge")
        }
        moveFocus(to: "firstPageAlone")
        XCTAssertTrue(menuItem("help").waitForExistence(timeout: 5))
        let help = menuItem("help").frame
        attach("reader-options-cards-\(appearance)")
        moveFocus(to: "directionCue")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(menuItem("help").frame.minY, help.minY, accuracy: 0.5, "the help text moved")
        attach("reader-options-page-display-\(appearance)")
        for id in ["help", "isDefault"] {
            XCTAssertEqual(menuItem(id).frame.minX, textLine, accuracy: 0.5, "\(id) starts on the rows' text line")
            XCTAssertLessThanOrEqual(menuItem(id).frame.maxX, trailing - 30 + 0.5, "\(id) ends inside the rows' text")
        }
        let legendRow = element("controls.reader.remote.Hold Play/Pause")
        XCTAssertEqual(legendRow.frame.minX, textLine, accuracy: 0.5, "the Controls legend starts on the rows' text line")
        // A legend row's frame hugs its text, so only its upper bound is fixed.
        XCTAssertLessThanOrEqual(legendRow.frame.maxX, trailing - 30 + 0.5, "the Controls legend ends inside the rows' text")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSetAsDefaultAndReset() {
        launch()
        openMenu()
        XCTAssertTrue(menuItem("isDefault").exists)       // demo starts on the default
        menu.pick("layout.single")
        wait(menuItem("isDefault"), "exists == false")
        choose("makeDefault")
        // Apple TV asks first (Set as Default above Cancel).
        let confirm = app.buttons["reader.menu.makeDefault.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Set as Default didn't ask first")
        select(confirm, .up)
        wait(menuItem("isDefault"), "exists == true")
        menu.pick("layout.double")
        wait(menuItem("isDefault"), "exists == false")
        choose("resetToDefault")
        menu.expectValue("layout", "Single Page")
        XCTAssertTrue(menuItem("isDefault").exists)
    }

    func testPlayPauseClosesMenuAndPagesStillTurn() {
        launch()
        openMenu()
        remote.press(.playPause)
        wait(element("reader.menu"), "exists == false")
        remote.press(.left)
        expectIndicator("2–3 / 6")
    }

    /// The title and tabs scroll with the options. They used to stay pinned
    /// while the rows slid underneath, so both were drawn over each other.
    func testHeaderScrollsWithOptions() {
        launch()
        openMenu()
        let title = menuItem("title")
        let tab = menuItem("tab.settings")
        let firstRow = menuItem("mode")
        XCTAssertTrue(title.frame.maxY <= tab.frame.minY + 1, "title should start above the tabs")

        moveFocus(to: "resetToDefault")
        Thread.sleep(forTimeInterval: 0.6)
        // Wherever the scroll ends up, the rows stay below the tabs.
        XCTAssertGreaterThanOrEqual(firstRow.frame.minY, tab.frame.maxY - 1, "options are drawn under the tabs")
        if title.exists, title.frame.maxY > 0 {
            XCTAssertLessThanOrEqual(title.frame.maxY, tab.frame.minY + 1, "title is drawn over the tabs")
        }

        // Back up to the tabs: the title comes back into view above them.
        moveFocus(to: "tab.settings")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertGreaterThanOrEqual(title.frame.minY, 0, "title didn't scroll back into view")
        XCTAssertTrue(title.frame.maxY <= tab.frame.minY + 1)
    }

    /// Settings / Chapters / Bookmarks are tabs, drawn like the top tab bar:
    /// text only, one line ("Bookmarks" used to wrap), the open one marked
    /// with the selected trait. Passing over a tab doesn't open it; a click does.
    func testSectionTabsLookLikeTheTopBar() {
        launch()
        openMenu()
        let ids = ["tab.settings", "tab.chapters", "tab.bookmarks"]
        assertSectionTabLayout(app, track: "reader.menu.tabs", tabs: ids.map { "reader.menu.\($0)" },
                               titles: ["Settings", "Chapters", "Bookmarks"])
        XCTAssertTrue(menuItem("tab.settings").isSelected)
        XCTAssertFalse(menuItem("tab.chapters").isSelected)

        // Focus over the tabs (Settings → Bookmarks passes Chapters): still on Settings.
        moveFocus(to: "tab.settings")
        moveFocus(to: "tab.bookmarks")
        XCTAssertTrue(menuItem("tab.settings").isSelected)
        XCTAssertTrue(menuItem("mode").exists, "moving focus switched the pane")
        // With focus on a tab it still fits on one line (focus grows it).
        assertSectionTabLayout(app, track: "reader.menu.tabs", tabs: ids.map { "reader.menu.\($0)" },
                               titles: ["Settings", "Chapters", "Bookmarks"])

        remote.press(.select)
        wait(menuItem("tab.bookmarks"), "isSelected == true")
        XCTAssertFalse(menuItem("tab.settings").isSelected)
        XCTAssertFalse(menuItem("mode").exists)
    }

    /// A new install shows the everyday rows and Brightness; Page Display,
    /// Zoom and Picture are closed until their title row is clicked, and
    /// open in place.
    func testGroupsStartClosedAndOpenInPlace() {
        launch(["-readerMenuGroups"])
        openMenu()
        for id in ["mode", "layout", "direction", "fit", "picture.brightness",
                   "section.display", "section.touch", "picture"] {
            XCTAssertTrue(menuItem(id).exists, "No \(id) on the first screen")
        }
        for id in ["cropBorders", "zoom", "picture.color"] {
            XCTAssertFalse(menuItem(id).exists, "\(id) shows before its group is opened")
        }
        menu.expectValue("section.display", "Closed")
        choose("section.display")
        XCTAssertTrue(menuItem("cropBorders").waitForExistence(timeout: 5), "Page Display didn't open")
        menu.expectValue("section.display", "Open")
        wait(menuItem("section.display"), "hasFocus == true")
        XCTAssertFalse(menuItem("zoom").exists, "Opening Page Display opened Zoom")
        // A row inside the group works as before.
        menu.setToggle("cropBorders", on: true)
        choose("section.display")
        wait(menuItem("cropBorders"), "exists == false")
        menu.expectValue("section.display", "Closed, changed for this series")
    }
}
