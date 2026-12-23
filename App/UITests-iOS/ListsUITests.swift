import XCTest

/// iPhone and iPad: Collection > Lists (docs/COLLECTION.md), against the
/// demo lists seeded by `-demoLists` (`AppModel.installDemoLists`):
/// "Weekend Reads" holds series 2, 5 and 1 in that order, "Try Next" holds 6,
/// and the smart list "Long Unread" shows favorites 4 and 3.
final class ListsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoLists", "-uiTestingTab", "lists"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func openWeekendReads(file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons["lists.list.Weekend Reads"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)", file: file, line: line)
        row.tap()
        XCTAssertTrue(element("list.grid").waitForExistence(timeout: 8), "The list's page didn't open", file: file, line: line)
    }

    func testListsShowTheirCountsAndOpenInListOrder() {
        let weekend = app.buttons["lists.list.Weekend Reads"]
        XCTAssertTrue(weekend.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
        XCTAssertEqual(weekend.value as? String, "3 series")
        XCTAssertEqual(app.buttons["lists.list.Try Next"].value as? String, "1 series")

        openWeekendReads()
        // Like a library: the name in the bar with Shuffle, Sort and More;
        // Read (the Home card's play capsule) beside the count.
        XCTAssertTrue(app.navigationBars.staticTexts["Weekend Reads"].firstMatch.exists, "No name in the bar")
        XCTAssertFalse(element("list.smart").exists, "A plain list isn't smart")
        let shuffle = app.buttons["list.shuffle"], sort = app.buttons["list.sort.menu"], more = app.buttons["list.more"]
        XCTAssertTrue(shuffle.exists && sort.exists && more.exists, "Not in the bar:\n\(app.debugDescription)")
        XCTAssertEqual(shuffle.frame.midY, more.frame.midY, accuracy: 1, "Shuffle and More aren't on one row")
        let read = app.buttons["list.start"]
        XCTAssertEqual(read.label, "Start Reading")
        XCTAssertGreaterThanOrEqual(read.frame.height, 44)
        XCTAssertEqual(read.frame.midY, element("list.count").frame.midY, accuracy: 12, "Read isn't beside the count")
        XCTAssertEqual(element("list.grid").value as? String, "2,5,1", "Not in list order")
    }

    func testASmartListShowsItsRulesAndTheFavoritesThatMatch() {
        let row = app.buttons["lists.list.Long Unread"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
        XCTAssertEqual(row.value as? String, "2 series")
        XCTAssertEqual(row.label, "Long Unread, smart list", "The row doesn't say it's a smart list")
        XCTAssertEqual(app.buttons["lists.list.Weekend Reads"].label, "Weekend Reads")
        row.tap()
        XCTAssertTrue(element("list.grid").waitForExistence(timeout: 8), "The list's page didn't open")
        XCTAssertEqual(element("list.smart").label, "Smart List", "The page doesn't say it's a smart list")
        XCTAssertEqual(element("list.grid").value as? String, "4,3", "Not newest favorite first")
        XCTAssertEqual(element("list.rules").label, "From Favorites where Unread Chapters at least 5")
        XCTAssertEqual(app.buttons["list.sort.menu"].value as? String, "dateAdded")
        XCTAssertFalse(app.buttons["list.more.reorder"].exists)
        // Its series come from its rules: no Remove from List.
        let poster = app.buttons["poster.4"]
        XCTAssertTrue(poster.waitForExistence(timeout: 8))
        poster.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["poster.menu.favorite"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["poster.menu.removeFromList"].exists)
    }

    /// Deleting a rule (here from the rule's own page) offers Undo, which
    /// puts it back.
    func testDeletingARuleOffersUndo() {
        let row = app.buttons["lists.list.Long Unread"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
        row.tap()
        XCTAssertTrue(element("list.rules").waitForExistence(timeout: 8))
        app.buttons["list.more"].tap()
        app.buttons["list.more.rules"].tap()
        let rule = app.buttons["smartList.rule.unread"]
        XCTAssertTrue(rule.waitForExistence(timeout: 8), "The rules page didn't open")
        rule.tap()
        let delete = app.buttons["smartRule.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8))
        delete.tap()
        wait(rule, "exists == false")
        XCTAssertEqual(element("undo.text").label, "Rule deleted")
        app.buttons["undo.button"].tap()
        wait(rule, "exists == true")
        XCTAssertEqual(rule.value as? String, "At Least 5")
    }

    /// Locked by the feature gate (`-featureGate locked`, a test-only
    /// switch): no New Smart List and no Edit Rules, but the smart list
    /// still opens with its rules line and series.
    func testLockedGateKeepsSmartListsReadable() {
        app.terminate()
        app.launchArguments += ["-featureGate", "locked"]
        app.launch()
        let row = app.buttons["lists.list.Long Unread"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["lists.new"].exists, "New List is gated too")
        XCTAssertFalse(app.buttons["lists.newSmart"].exists, "New Smart List shows while locked")
        row.tap()
        XCTAssertTrue(element("list.grid").waitForExistence(timeout: 8), "The list's page didn't open")
        XCTAssertEqual(element("list.grid").value as? String, "4,3")
        XCTAssertEqual(element("list.rules").label, "From Favorites where Unread Chapters at least 5")
        app.buttons["list.more"].tap()
        XCTAssertTrue(app.buttons["list.more.rename"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["list.more.rules"].exists, "Edit Rules shows while locked")
    }

    func testEditRulesAddsARuleFromTheValuePicker() {
        let row = app.buttons["lists.list.Long Unread"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
        row.tap()
        app.buttons["list.more"].tap()
        let edit = app.buttons["list.more.rules"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "No Edit Rules in More")
        edit.tap()
        let unread = app.buttons["smartList.rule.unread"]
        XCTAssertTrue(unread.waitForExistence(timeout: 8), "The rules page didn't open")
        XCTAssertEqual(unread.value as? String, "At Least 5")

        app.buttons["smartList.add"].tap()
        app.buttons["smartList.add.author"].tap()
        // The rule opens on its value picker, with the favorites' authors.
        let author = app.buttons["smartRule.value.Demo Author"]
        XCTAssertTrue(author.waitForExistence(timeout: 8), "No authors offered:\n\(app.debugDescription)")
        XCTAssertEqual(author.value as? String, "off")
        author.tap()
        wait(author, "value == 'on'")
        app.backButton().tap()
        let authorRule = app.buttons["smartList.rule.author"]
        XCTAssertTrue(authorRule.waitForExistence(timeout: 5))
        XCTAssertEqual(authorRule.value as? String, "Is Demo Author")
        app.backButton().tap()
        // Every demo favorite has that author, so the list keeps both.
        wait(element("list.rules"), "label == 'From Favorites where Unread Chapters at least 5 and Author is Demo Author'")
        XCTAssertEqual(element("list.grid").value as? String, "4,3")
    }

    /// Only Favorites off: the count follows each change, the limit starts
    /// at 100, and the list fills from the demo servers.
    func testASmartListFromTheWholeLibraryCountsAsRulesChange() {
        let row = app.buttons["lists.list.Long Unread"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
        row.tap()
        app.buttons["list.more"].tap()
        app.buttons["list.more.rules"].tap()
        let matches = element("smartList.matches")
        XCTAssertTrue(matches.waitForExistence(timeout: 8), "No Matches row")
        XCTAssertEqual(matches.value as? String, "2 series")
        let scope = app.switches["smartList.onlyFavorites"]
        scope.switches.firstMatch.tap()
        wait(scope, "value == '0'")
        wait(matches, "value BEGINSWITH '100 of '", timeout: 15)
        XCTAssertFalse(app.buttons["smartList.add.rating"].exists)
        shot("rules-whole-library")

        app.buttons["smartList.add"].tap()
        app.buttons["smartList.add.genre"].tap()
        let mystery = app.buttons["smartRule.value.Mystery"]
        XCTAssertTrue(mystery.waitForExistence(timeout: 8), "No genres from the servers:\n\(app.debugDescription)")
        mystery.tap()
        wait(matches, "value MATCHES '[0-9]+ series'", timeout: 15)
        shot("rule-genre-whole-library")
        let count = matches.value as? String
        app.backButton().tap()
        app.backButton().tap()
        wait(element("list.rules"), "label == 'From your library where Unread Chapters at least 5 and Genre is Mystery, up to 100 series'")
        XCTAssertEqual(element("list.count").label, count)
        XCTAssertTrue(element("list.grid").waitForExistence(timeout: 8))
        shot("smart-list-page-whole-library")
    }

    /// Screenshots of the rules page and a rule's value picker in Light
    /// and Dark, for the look check (`screenshots.yml`).
    func testRulePagesInLightAndDark() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        for appearance in ["light", "dark"] {
            app.terminate()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoLists", "-uiTestingTab", "lists",
                                   "-uiTestingAppearance", appearance]
            app.launch()
            let row = app.buttons["lists.list.Long Unread"]
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            shot("lists-\(appearance)")
            row.tap()
            XCTAssertTrue(element("list.rules").waitForExistence(timeout: 8))
            shot("smart-list-page-\(appearance)")
            app.buttons["list.more"].tap()
            app.buttons["list.more.rules"].tap()
            XCTAssertTrue(app.buttons["smartList.rule.unread"].waitForExistence(timeout: 8))
            shot("rules-\(appearance)")
            app.buttons["smartList.add"].tap()
            app.buttons["smartList.add.genre"].tap()
            XCTAssertTrue(element("smartRule.search").waitForExistence(timeout: 8))
            shot("rule-genre-\(appearance)")
            app.backButton().tap()
            app.buttons["smartList.rule.unread"].tap()
            XCTAssertTrue(app.buttons["smartRule.delete"].waitForExistence(timeout: 8))
            shot("rule-unread-\(appearance)")
            // One rule about a date and one that picks from a fixed set.
            for field in ["lastRead", "server"] {
                app.backButton().tap()
                app.buttons["smartList.add"].tap()
                app.buttons["smartList.add.\(field)"].tap()
                XCTAssertTrue(app.buttons["smartRule.delete"].waitForExistence(timeout: 8), "No page for the \(field) rule")
                shot("rule-\(field)-\(appearance)")
            }
            app.backButton().tap()
            XCTAssertEqual(app.buttons["smartList.rule.lastRead"].value as? String, "In the Last 30 days")
            XCUIDevice.shared.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: 2)
            shot("rules-landscape-\(appearance)")
            XCUIDevice.shared.orientation = .portrait
            Thread.sleep(forTimeInterval: 2)
        }
    }

    /// Temporary: what redraws the Rules page when it freezes on iPad.
    func testRulesFreezeProbe() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        let path = "/tmp/ato-freeze.log"
        var report = ""
        let runs: [(turn: Bool, look: String)] = [(false, "dark"), (true, "dark"), (true, "dark"), (true, "light"), (false, "dark"), (true, "dark"), (true, "light"), (true, "dark")]
        for (n, run) in runs.enumerated() {
            if run.turn {
                XCUIDevice.shared.orientation = .landscapeLeft
                Thread.sleep(forTimeInterval: 0.6)
                XCUIDevice.shared.orientation = .portrait
            }
            app.terminate()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoLists", "-uiTestingTab", "lists",
                                   "-uiTestingAppearance", run.look, "-freezeProbe"]
            app.launch()
            guard app.buttons["lists.list.Long Unread"].waitForExistence(timeout: 60) else { continue }
            app.buttons["lists.list.Long Unread"].tap()
            app.buttons["list.more"].tap()
            let offset = (try? Data(contentsOf: URL(fileURLWithPath: path)).count) ?? 0
            let start = Date()
            app.buttons["list.more.rules"].tap()
            _ = app.buttons["smartList.rule.unread"].waitForExistence(timeout: 60)
            let took = Date().timeIntervalSince(start)
            let data = ((try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()).dropFirst(offset)
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            var counts: [String: Int] = [:]
            for line in lines { counts[line, default: 0] += 1 }
            report += "\n== \(n) turn=\(run.turn) \(run.look) took=\(took) lines=\(lines.count)\n"
            report += lines.prefix(took > 20 ? 150 : 40).joined(separator: "\n") + "\n-- counts\n"
            report += counts.sorted { $0.value > $1.value }.prefix(25).map { "\($0.value) \($0.key)" }.joined(separator: "\n") + "\n"
            if took > 20 { break }
        }
        let attachment = XCTAttachment(string: report)
        attachment.name = "freeze-report"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testShuffleSwitchesToRandomAndKeepsEverySeries() {
        openWeekendReads()
        XCTAssertEqual(app.buttons["list.sort.menu"].value as? String, "listOrder")
        app.buttons["list.shuffle"].tap()
        wait(app.buttons["list.sort.menu"], "value == 'random'")
        // The panel: Shuffle in the order button's place, and Use Default.
        app.buttons["list.sort.menu"].tap()
        XCTAssertTrue(app.buttons["list.sort.shuffle"].waitForExistence(slow: 5), "No Shuffle in the sort panel")
        XCTAssertFalse(app.buttons["list.sort.direction"].exists, "Random has no direction")
        app.closePopover(app.buttons["list.sort.random"])
        let shown = (element("list.grid").value as? String ?? "").split(separator: ",").sorted()
        XCTAssertEqual(shown, ["1", "2", "5"])
        // A second press deals again: the seed changes.
        let seed = app.buttons["list.shuffle"].value as? String
        app.buttons["list.shuffle"].tap()
        wait(app.buttons["list.shuffle"], "value != '\(seed ?? "")'")
    }

    func testNewListFromTheSection() {
        let new = app.buttons["lists.new"]
        XCTAssertTrue(new.waitForExistence(timeout: 15))
        new.tap()
        // A system alert; its field and buttons don't always keep their
        // identifiers, so find them through the alert.
        let alert = app.alerts["New List"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "The name prompt didn't open:\n\(app.debugDescription)")
        let field = alert.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        field.tap()
        field.typeText("Rainy Day")
        alert.buttons["Create"].firstMatch.tap()
        let row = app.buttons["lists.list.Rainy Day"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The new list isn't in the section")
        XCTAssertEqual(row.value as? String, "0 series")
    }

    /// Adding a series that isn't a favorite asks "Also Add to Favorites?":
    /// Add to Favorites favorites it; Don't Ask Again stops the question.
    func testAddingToAListOffersFavorites() {
        app.terminate()
        let appearance = ProcessInfo.processInfo.environment["UI_APPEARANCE"] ?? "light"
        app.launchArguments += ["-uiTestingListFavoriteOffer", "-uiTestingAppearance", appearance]
        app.launch()
        openWeekendReads()
        // Series 5 isn't a favorite: add it to Try Next.
        addToList("poster.5", "Try Next")
        let alert = app.alerts["Also Add to Favorites?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "No offer after adding:\n\(app.debugDescription)")
        shot("list-favorite-offer-\(appearance)")
        alert.buttons["Add to Favorites"].firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        app.buttons["poster.5"].press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Unfavorite"].firstMatch.waitForExistence(timeout: 5), "Series 5 wasn't favorited")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()

        // Taking it out and back in doesn't ask: it's a favorite now. Then
        // Don't Ask Again on a removed favorite stops the question.
        app.buttons["poster.5"].press(forDuration: 1.0)
        app.buttons["Unfavorite"].firstMatch.tap()
        addToList("poster.5", "Try Next") // removes
        XCTAssertFalse(alert.waitForExistence(timeout: 2), "Removing asked")
        addToList("poster.5", "Try Next")
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "No offer for a series that isn't a favorite")
        alert.buttons["Don't Ask Again"].firstMatch.tap()
        addToList("poster.5", "Try Next")
        addToList("poster.5", "Try Next")
        XCTAssertFalse(alert.waitForExistence(timeout: 3), "Asked after Don't Ask Again")
    }

    /// Hold a poster, Add to List, then the list (a long-press submenu
    /// drops its items' identifiers, so this goes by names).
    private func addToList(_ poster: String, _ list: String) {
        app.buttons[poster].press(forDuration: 1.0)
        let menu = app.buttons.matching(NSPredicate(format: "identifier == 'listMenu' OR label == 'Add to List'")).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "No Add to List in the poster's menu")
        menu.tap()
        let entry = app.buttons[list].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "No \(list) in Add to List:\n\(app.debugDescription)")
        entry.tap()
    }

    func testRemoveFromListKeepsTheFavorite() {
        openWeekendReads()
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(timeout: 8))
        poster.press(forDuration: 1.0)
        let remove = app.buttons["poster.menu.removeFromList"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "No Remove from List in the menu")
        remove.tap()
        wait(element("list.grid"), "value == '2,5'")
        wait(element("list.count"), "label == '2 series'")
    }

    func testMoveFromTheHoldMenuInListOrder() {
        openWeekendReads()
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(timeout: 8))
        poster.press(forDuration: 1.0)
        let move = app.buttons["poster.menu.move"]
        XCTAssertTrue(move.waitForExistence(timeout: 5), "No Move in the menu:\n\(app.debugDescription)")
        move.tap()
        // A submenu's items keep their titles but not always their
        // identifiers, so find them by title.
        let top = app.buttons["Move to Top"].firstMatch
        XCTAssertTrue(top.waitForExistence(timeout: 5), "No Move to Top:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["Move to Bottom"].exists, "The last series can't go further down")
        top.tap()
        wait(element("list.grid"), "value == '1,2,5'")
    }

    func testReorderPageListsTheSeriesInListOrder() {
        openWeekendReads()
        app.buttons["list.more"].tap()
        let reorder = app.buttons["list.more.reorder"]
        XCTAssertTrue(reorder.waitForExistence(timeout: 5), "No Reorder in More")
        reorder.tap()
        let page = element("list.reorder")
        XCTAssertTrue(page.waitForExistence(timeout: 8), "The Reorder page didn't open")
        XCTAssertEqual(page.value as? String, "2,5,1")
    }

    /// Start Reading, then Close on the first page without turning: the
    /// series goes On Deck, as it does from a series page (John,
    /// 2026-12-15: it didn't from a list).
    /// John 2026-12-15: opened by a list's Start Reading and closed on the
    /// first page without turning it, the bar kept the series that was On
    /// Deck before. Demo Kavita's series 1 starts On Deck (`-demoOnDeck`);
    /// Start Reading opens series 2, and closing on its first page has to
    /// put series 2 on the bar.
    func testClosingOnTheFirstPageLeavesTheSeriesOnDeck() {
        app.terminate()
        app.launchArguments += ["-demoOnDeck"]
        app.launch()
        let bars = app.descendants(matching: .any).matching(identifier: "onDeck.open")
        func shownLabel() -> String? {
            bars.allElementsBoundByIndex.first { $0.exists && $0.isHittable }?.label
        }
        func waitForBar(_ check: @escaping (String) -> Bool, _ message: String) {
            let shown = NSPredicate { _, _ in shownLabel().map(check) ?? false }
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 10),
                           .completed, "\(message): \(shownLabel() ?? "no bar")\n\(app.debugDescription)")
        }
        waitForBar({ _ in true }, "The seeded series isn't On Deck")
        let before = shownLabel() ?? ""
        openWeekendReads()
        let start = app.buttons["list.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8), "No Start Reading")
        start.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 30), "The reader didn't open:\n\(app.debugDescription)")
        let close = element("reader.chrome.close")
        if !close.waitForExistence(timeout: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No Close button")
        close.tap()
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 8), "Reader didn't close")
        waitForBar({ $0 != before }, "The bar still shows the series from before")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "on-deck-after-list"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// John 2026-12-15: the series the list opens was already On Deck at
    /// a later chapter; closing on the first page left the old chapter on
    /// the bar. Series 2 starts On Deck at chapter 3 (`-demoOnDeck 2`);
    /// Start Reading opens it at its first unread chapter (chapter 1).
    func testClosingOnTheFirstPageMovesTheSameSeriesOnDeck() {
        app.terminate()
        app.launchArguments += ["-demoOnDeck", "2"]
        app.launch()
        let bars = app.descendants(matching: .any).matching(identifier: "onDeck.open")
        func shownValue() -> String? {
            bars.allElementsBoundByIndex.first { $0.exists && $0.isHittable }?.value as? String
        }
        func waitForBar(_ check: @escaping (String) -> Bool, _ message: String) {
            let shown = NSPredicate { _, _ in shownValue().map(check) ?? false }
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 30),
                           .completed, "\(message): \(shownValue() ?? "no bar")\n\(app.debugDescription)")
        }
        waitForBar({ $0.hasPrefix("Chapter 3") }, "Series 2 isn't On Deck at chapter 3")
        shot("same-series-before")
        openWeekendReads()
        let start = app.buttons["list.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8), "No Start Reading")
        start.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 30), "The reader didn't open:\n\(app.debugDescription)")
        sleep(2)
        shot("same-series-reader")
        let close = element("reader.chrome.close")
        if !close.waitForExistence(timeout: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No Close button")
        close.tap()
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 8), "Reader didn't close")
        sleep(1)
        shot("same-series-after")
        waitForBar({ !$0.hasPrefix("Chapter 3") }, "The bar still shows the chapter from before")
    }

    func testStartReadingOpensTheFirstSeries() {
        openWeekendReads()
        let start = app.buttons["list.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8), "No Start Reading")
        XCTAssertEqual(start.value as? String, "2", "Start Reading should open the first series in the list's order")
        start.tap()
        let reader = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'reader.paged', 'reader.webtoon'}")).firstMatch
        XCTAssertTrue(reader.waitForExistence(slow: 30), "The reader didn't open:\n\(app.debugDescription)")
    }
}
