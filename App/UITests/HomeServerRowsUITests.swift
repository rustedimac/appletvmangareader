import XCTest

/// Home with two servers ("Demo Kavita" and "Demo Suwayomi", see
/// `SampleLibraryServer`): server feeds merged into one row each by
/// default, the "Row per Server" option, where posters name their server,
/// and the server + library line on series detail. Demo content is
/// generated ("Lantern Chronicles 3"); series whose id is a multiple of 3
/// are in both demo libraries ("All Series" and "Every Third").
final class HomeServerRowsUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"] + extra
        app.launch()
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private var focusedPoster: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
    }

    private func posters(labelEndingWith suffix: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND label ENDSWITH %@", suffix))
    }

    /// Lines under posters that mention `server` (on Home: "Server · Library").
    private func captions(naming server: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(
            format: "(identifier BEGINSWITH 'poster.place.' OR identifier BEGINSWITH 'poster.server.') AND label CONTAINS %@",
            server))
    }

    /// Waits up to 15 s for `count` to be more than `above` and at most `atMost`.
    private func waitFor(count: () -> Int, above: Int, atMost: Int = .max) -> Bool {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            let current = count()
            if current > above, current <= atMost { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format). Focus: \(focusedDescription())", file: file, line: line)
    }

    /// Moves focus toward `element` by comparing frames.
    @discardableResult
    private func moveFocus(to element: XCUIElement, maxPresses: Int = 40,
                           file: StaticString = #filePath, line: UInt = #line) -> Bool {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) doesn't exist", file: file, line: line)
        for _ in 0..<maxPresses {
            Thread.sleep(forTimeInterval: 0.3)
            if isFocused(element) { return true }
            let current = focused
            guard current.exists else { continue }
            let a = current.frame, b = element.frame
            if b.width == 0 || b.height == 0 { remote.press(.down) }
            else if b.midY > a.maxY { remote.press(.down) }
            else if b.midY < a.minY { remote.press(.up) }
            else if b.midX > a.midX { remote.press(.right) }
            else { remote.press(.left) }
        }
        let ok = isFocused(element)
        XCTAssertTrue(ok, "Couldn't focus \(element). Focus: \(focusedDescription())", file: file, line: line)
        return ok
    }

    private func selectTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        let anyTab = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        // Customize Home's Server Name row sits below a dozen rows.
        for _ in 0..<20 where !anyTab.exists {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(anyTab.exists, "tab bar never took focus")
        moveFocus(to: tab, maxPresses: 8)
    }

    private func openCustomizeHome() {
        selectTab("Settings")
        if app.buttons["homeLayout.serverRows"].waitForExistence(timeout: 2) { return }
        let link = app.buttons["settings.customizeHome"]
        moveFocus(to: link)
        remote.press(.select)
        XCTAssertTrue(app.buttons["homeLayout.serverRows"].waitForExistence(timeout: 10))
    }

    /// Opens a Customize Home value row, picks `option` on its page and
    /// waits for the row to show it.
    private func choose(_ row: String, _ option: String) {
        let button = app.buttons[row]
        moveFocus(to: button)
        remote.press(.select)
        let choice = app.buttons["settingsPicker.option.\(option)"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "\(row) didn't open its choices")
        moveFocus(to: choice)
        remote.press(.select)
        wait(button, "value == '\(option)'")
    }

    /// Left until focus stops moving: the first poster of the focused row.
    private func goToRowStart() {
        for _ in 0..<20 {
            let before = focused.frame
            remote.press(.left)
            Thread.sleep(forTimeInterval: 0.4)
            if focused.frame == before { break }
        }
    }

    // MARK: Tests

    func testServersMergeIntoOneRowPerFeedByDefault() {
        launch()
        let row = app.staticTexts["shelf.recentlyUpdated"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no merged Recently Updated row")
        XCTAssertEqual(row.label, "Recently Updated", "a merged row doesn't name a server")
        XCTAssertFalse(app.staticTexts["shelf.Demo Kavita.recentlyUpdated"].exists)
        XCTAssertFalse(app.staticTexts["shelf.Demo Suwayomi.recentlyUpdated"].exists)
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].exists)

        // Both servers' series are in the row, and each poster names its server.
        XCTAssertTrue(posters(labelEndingWith: ", Demo Kavita").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(posters(labelEndingWith: ", Demo Suwayomi").firstMatch.exists)
        XCTAssertTrue(captions(naming: "Demo Suwayomi").firstMatch.exists, "server name under the title")
        let caption = captions(naming: "Demo Kavita").firstMatch
        XCTAssertTrue(caption.exists)
        XCTAssertTrue(caption.label.hasPrefix("Demo Kavita"),
                      "the line under the title starts with the server: \(caption.label)")
        // …followed by the series' library once its name loads.
        let withLibrary = app.staticTexts.matching(NSPredicate(
            format: "identifier BEGINSWITH 'poster.place.' AND label == 'Demo Kavita · All Series'")).firstMatch
        XCTAssertTrue(withLibrary.waitForExistence(timeout: 10), "no library after the server: \(caption.label)")
    }

    /// Settings pages: a row's choices slide in on a panel from the right
    /// over the page (John, 2026-11-28), with a checkmark on the current
    /// one. Menu closes it without changing anything and focus is back on
    /// the same row, which hasn't moved.
    func testSettingsChoicesPanelMenuKeepsValueAndFocus() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        openCustomizeHome()
        let row = app.buttons["homeLayout.serverRows"]
        moveFocus(to: row)
        Thread.sleep(forTimeInterval: 0.6)   // the focus animation moves the row a few points
        let before = row.frame
        remote.press(.select)
        let panel = app.descendants(matching: .any)["choicePanel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "no choices panel")
        let current = app.buttons["settingsPicker.option.All in One Row"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        wait(current, "hasFocus == true")
        XCTAssertTrue(current.isSelected, "the current value isn't checked")
        XCTAssertTrue(app.staticTexts["settingsPicker.option.title"].exists)
        Thread.sleep(forTimeInterval: 0.5)   // slide-in
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(panel.frame.maxX, screen.maxX, accuracy: 2, "the panel isn't on the right edge")
        XCTAssertLessThan(panel.frame.width, screen.width / 2, "the panel covers the page")
        remote.press(.down)
        remote.press(.menu)
        wait(panel, "exists == false")
        wait(row, "hasFocus == true")
        XCTAssertEqual(row.value as? String, "All in One Row", "Menu changed the value")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(row.frame.minY, before.minY, accuracy: 2, "the page moved")
    }

    func testRowPerServerOption() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        openCustomizeHome()
        XCTAssertEqual(app.buttons["homeLayout.serverRows"].value as? String, "All in One Row", "merged is the default")
        choose("homeLayout.serverRows", "Row per Server")

        selectTab("Home")
        let kavita = app.staticTexts["shelf.Demo Kavita.recentlyUpdated"]
        XCTAssertTrue(kavita.waitForExistence(timeout: 15))
        XCTAssertEqual(kavita.label, "Recently Updated · Demo Kavita")
        XCTAssertTrue(app.staticTexts["shelf.Demo Suwayomi.recentlyUpdated"].exists)
        XCTAssertFalse(app.staticTexts["shelf.recentlyUpdated"].exists)

        openCustomizeHome()
        choose("homeLayout.serverRows", "All in One Row")
        selectTab("Home")
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        XCTAssertFalse(kavita.exists)
    }

    /// Row per Server splits Recently Updated and Newly Added, never
    /// Continue Reading, which stays one row for every server (John,
    /// 2026-12-08).
    func testRowPerServerKeepsContinueReadingInOneRow() {
        launch(["-demoContinueReading", "-homePerServer"])
        let continueReading = app.staticTexts["shelf.continueReading"]
        XCTAssertTrue(continueReading.waitForExistence(timeout: 15), "Continue Reading isn't one row")
        XCTAssertEqual(continueReading.label, "Continue Reading")
        XCTAssertFalse(app.staticTexts["shelf.Demo Kavita.continueReading"].exists, "Continue Reading split per server")
        XCTAssertFalse(app.staticTexts["shelf.Demo Suwayomi.continueReading"].exists, "Continue Reading split per server")
        XCTAssertTrue(app.staticTexts["shelf.Demo Kavita.recentlyUpdated"].waitForExistence(timeout: 10),
                      "Recently Updated isn't per server")
    }

    /// See All on Apple TV (John, 2026-12-08): a row shows 15 posters and
    /// ends with a poster-shaped See All tile, reached with Right from the
    /// last poster. Select opens the row as a grid with a poster in focus,
    /// its grid/list switch on the title's line turns it into a list and
    /// back, and Menu goes back to Home. Newly Added has about 40 series
    /// across the two demo servers.
    func testSeeAllTileEndsLongRowAndOpensGrid() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(timeout: 15))
        let seeAll = app.buttons["shelf.seeAll.newlyAdded"]
        let rowPosters = app.descendants(matching: .any)["shelfRow.newlyAdded"].buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        moveFocus(to: rowPosters.firstMatch)
        // The same poster id is in other rows too, so make sure focus is
        // at the start of this row before counting.
        goToRowStart()
        var passed: [String] = []
        // The tile is built only once the row scrolls near it (lazy stack).
        for _ in 0..<20 where !(seeAll.exists && isFocused(seeAll)) {
            let key = focusedPoster.exists ? focusedPoster.identifier + "|" + focusedPoster.label : nil
            if let key, passed.last != key { passed.append(key) }
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.35)
        }
        wait(seeAll, "hasFocus == true")
        XCTAssertEqual(passed.count, 15, "the row should hold 15 posters before See All: \(passed)")
        // Shaped like the posters before it, with nothing under it.
        let poster = rowPosters.firstMatch.frame
        XCTAssertGreaterThan(seeAll.frame.height, seeAll.frame.width * 1.3, "See All isn't poster-shaped: \(seeAll.frame)")
        XCTAssertLessThan(abs(seeAll.frame.minY - poster.minY), 40, "See All \(seeAll.frame) isn't on the posters' line \(poster)")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label == 'See All'")).allElementsBoundByIndex
            .contains { $0.frame.minY > seeAll.frame.maxY }, "text under the See All tile")

        remote.press(.select)
        XCTAssertTrue(app.staticTexts["homeGrid.title"].waitForExistence(timeout: 10), "See All didn't open the grid")
        XCTAssertEqual(app.staticTexts["homeGrid.title"].label, "Newly Added")
        XCTAssertTrue(focusedPoster.waitForExistence(timeout: 5), "no poster in focus on the grid")

        // The grid/list switch sits on the title's line, on the right margin.
        let layout = app.buttons["homeGrid.layout"]
        XCTAssertTrue(layout.exists, "no grid/list switch")
        XCTAssertEqual(layout.value as? String, "Grid")
        XCTAssertEqual(layout.frame.midY, app.staticTexts["homeGrid.title"].frame.midY, accuracy: 4,
                       "the switch isn't on the title's line")
        moveFocus(to: layout)
        remote.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["series.list"].waitForExistence(timeout: 10), "List didn't show")
        wait(layout, "value == 'List'")
        remote.press(.select)
        wait(app.descendants(matching: .any)["series.list"], "exists == false")
        wait(layout, "value == 'Grid'")

        remote.press(.menu)
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(timeout: 10), "Menu didn't go back to Home")
        XCTAssertFalse(app.staticTexts["homeGrid.title"].exists)
    }

    /// No See All on a row that already shows every series (John,
    /// 2026-12-08): demo Continue Reading has six series per server, so
    /// Right along it ends on its last poster, with no tile after it. The
    /// first of the 12 is the card (look job 12), the other 11 posters.
    func testShortRowHasNoSeeAll() {
        launch(["-demoContinueReading"])
        XCTAssertTrue(app.staticTexts["shelf.continueReading"].waitForExistence(timeout: 15))
        let rowPosters = app.descendants(matching: .any)["shelfRow.continueReading"].buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        moveFocus(to: rowPosters.firstMatch)
        // The same poster id is in other rows too, so make sure focus is
        // at the start of this row before counting.
        goToRowStart()
        var passed = Set<String>()
        for _ in 0..<16 {
            // The same ids are on both demo servers; the label names the server.
            if focusedPoster.exists { passed.insert(focusedPoster.identifier + "|" + focusedPoster.label) }
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertEqual(passed.count, 11, "Continue Reading should hold the card and 11 more demo series: \(passed)")
        XCTAssertTrue(focusedPoster.exists, "Right went past the last poster. Focus: \(focusedDescription())")
        XCTAssertFalse(app.buttons["shelf.seeAll.continueReading"].exists, "See All on a row that shows everything")
    }

    /// Picking a profile, then waiting for Home to load (John, 2026-12-08):
    /// focus ended up on nothing, because Customize Home, the only thing on
    /// Home while the rows load, took it and was then pushed off the page.
    /// Now focus stays somewhere real, and Down reaches a poster.
    func testFocusAfterPickingProfileLandsOnPoster() {
        launch(["-uiTestingSeed", "profiles", "-demoLatency", "4000"])
        let kid = app.element("profilePicker.Kid")
        XCTAssertTrue(kid.waitForExistence(timeout: 10), "no profile picker")
        select(kid, .right)
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 30), "Home never loaded")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(focused.exists, "focus is on nothing after Home loaded")
        XCTAssertNotEqual(focused.identifier, "home.customize", "focus stayed on Customize Home")
        for _ in 0..<2 where !focusedPoster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(focusedPoster.exists, "Down didn't reach a poster. Focus: \(focusedDescription())")
    }

    /// After a slow first load every Home row is built, not only the ones on
    /// screen: a lazy stack left Newly Added and Customize Home unbuilt, so
    /// Down from the second row reached nothing (John, 2026-12-09).
    func testSlowLoadBuildsEveryRow() {
        launch(["-demoContinueReading", "-demoLatency", "4000"])
        XCTAssertTrue(app.staticTexts["shelf.continueReading"].waitForExistence(timeout: 30), "Home never loaded")
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].exists, "Recently Updated wasn't built")
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(timeout: 2), "Newly Added wasn't built")
        XCTAssertTrue(app.buttons["home.customize"].waitForExistence(timeout: 2), "Customize Home wasn't built")
    }

    /// Customize Home > Continue Reading: posters by default, the first
    /// entry as a card (look job 12); Card draws the whole row as wide
    /// cards that say the chapter and page, and Posters puts the covers
    /// back. The row keeps its place and title either way.
    func testContinueReadingCardOption() {
        launch(["-demoContinueReading"])
        XCTAssertTrue(app.staticTexts["shelf.continueReading"].waitForExistence(timeout: 15))
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'continueCard.'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 15), "no card for the first entry")
        XCTAssertEqual(cards.count, 1, "posters are the default, only the first entry is a card")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Home, Continue Reading, Posters"
        shot.lifetime = .keepAlways
        add(shot)

        openCustomizeHome()
        XCTAssertEqual(app.buttons["homeLayout.continueStyle"].value as? String, "Posters", "posters are the default")
        choose("homeLayout.continueStyle", "Card")
        selectTab("Home")
        XCTAssertTrue(waitFor(count: { cards.count }, above: 1), "no Continue Reading cards")
        XCTAssertTrue(app.staticTexts["shelf.continueReading"].exists)
        // Demo series 1: chapters 1 and 2 read, chapter 3 open at page 14 of 20.
        // The card reads as one button: title, place and (two servers) the
        // server, then what's left as its value.
        let card = app.buttons["continueCard.1"].firstMatch
        wait(card, "label CONTAINS 'Chapter 3 · Page 14 of 20'")
        XCTAssertTrue(card.label.hasSuffix(", Demo Kavita") || card.label.hasSuffix(", Demo Suwayomi"),
                      "a mixed row names the server: \(card.label)")
        XCTAssertEqual(card.value as? String, "6 pages left")
        let cardShot = XCTAttachment(screenshot: app.screenshot())
        cardShot.name = "Home, Continue Reading, Card"
        cardShot.lifetime = .keepAlways
        add(cardShot)

        openCustomizeHome()
        choose("homeLayout.continueStyle", "Posters")
        selectTab("Home")
        XCTAssertTrue(app.staticTexts["shelf.continueReading"].waitForExistence(timeout: 15))
        XCTAssertTrue(waitFor(count: { cards.count }, above: 0, atMost: 1), "the cards stayed after picking Posters")
    }

    /// Server Name is Under Title or Off; "On Cover" was removed (John,
    /// 2026-12-08), and the choices panel no longer offers it.
    func testServerNameUnderTitleThenOff() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        XCTAssertTrue(captions(naming: "Demo Kavita").firstMatch.waitForExistence(timeout: 5),
                      "the server is named under the title by default")

        openCustomizeHome()
        let row = app.buttons["homeLayout.serverLabel"]
        XCTAssertEqual(row.value as? String, "Under Title")
        moveFocus(to: row)
        remote.press(.select)
        XCTAssertTrue(app.buttons["settingsPicker.option.Off"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["settingsPicker.option.On Cover"].exists, "On Cover is still offered")
        remote.press(.menu)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        choose("homeLayout.serverLabel", "Off")
        selectTab("Home")
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(timeout: 5))
        XCTAssertFalse(posters(labelEndingWith: ", Demo Kavita").firstMatch.exists)
        XCTAssertFalse(posters(labelEndingWith: ", Demo Suwayomi").firstMatch.exists)
        XCTAssertFalse(captions(naming: "Demo").firstMatch.exists)
    }

    func testSeriesDetailShowsServerAndLibraries() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        for _ in 0..<6 where !focusedPoster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(focusedPoster.exists, "no poster took focus")
        let id = Int(focusedPoster.identifier.dropFirst("poster.".count)) ?? 0
        let server = focusedPoster.label.hasSuffix(", Demo Suwayomi") ? "Demo Suwayomi" : "Demo Kavita"
        XCTAssertGreaterThan(id, 0)
        remote.press(.select)

        let location = app.descendants(matching: .any)["series.location"]
        XCTAssertTrue(location.waitForExistence(timeout: 10))
        // Every third series is in both demo libraries.
        let expected = "\(server) · All Series" + (id % 3 == 0 ? ", Every Third" : "")
        wait(location, "label == '\(expected)'")
    }
}
