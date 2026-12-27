import XCTest

/// Two people on one device, with servers that take 4 s to answer: what one
/// started stays theirs when the other is picked before the answer. Each has
/// an account of their own on the demo servers (`-demoOwnProgress`).
final class ProfileSwitchUITests: XCTestCase {
    private var app: XCUIApplication!
    private let slow = ["-demoLatency", "4000"]

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    /// Kid is picked before the series has loaded: nothing is marked for Kid.
    func testMarkingASeriesStopsWhenSomeoneElseIsPicked() {
        launch(slow)
        let poster = firstPoster()
        let id = poster.identifier
        markSeriesRead(poster)
        switchTo("Kid")
        XCTAssertFalse(undo.waitForExistence(slow: 15), "Kid is offered Undo for what Me marked")
        // Only the count: the percent goes from 22 to 25 once the open chapter's pages load.
        let value = app.buttons[id].firstMatch.value as? String ?? ""
        XCTAssertTrue(value.hasPrefix("7 unread"), "The series was marked for Kid: \(value)")
    }

    /// Kid is picked while the server marks it: Undo doesn't show to Kid.
    func testUndoDoesNotShowToTheNextPerson() {
        launch(slow)
        markSeriesRead(firstPoster())
        sleep(5) // The series has loaded; the mark is on its way.
        switchTo("Kid")
        XCTAssertFalse(undo.waitForExistence(slow: 12), "Kid is offered Undo for what Me marked")
    }

    /// The same for On Deck, whose bar moves on for Me.
    func testOnDeckMarkStaysWithWhoMadeIt() {
        launch(slow + ["-demoOnDeck"])
        let bar = element("onDeck.open").firstMatch
        XCTAssertTrue(bar.waitForExistence(slow: 20), "No On Deck bar:\n\(app.debugDescription)")
        bar.press(forDuration: 1.0)
        let mark = element("onDeck.menu.markRead")
        XCTAssertTrue(mark.waitForExistence(slow: 5), "No Mark Chapter as Read")
        mark.tap()
        sleep(5)
        switchTo("Kid")
        XCTAssertFalse(undo.waitForExistence(slow: 12), "Kid is offered Undo for what Me marked")
        switchTo("Me")
        XCTAssertTrue(bar.waitForExistence(slow: 15), "Me's On Deck bar is gone")
        XCTAssertTrue((bar.value as? String ?? "").hasPrefix("Chapter 4"),
                      "Me's bar didn't move on: \(String(describing: bar.value))")
    }

    /// Several series marked unread: the ones left aren't changed for Kid.
    func testMarkingSeveralSeriesStopsWhenSomeoneElseIsPicked() {
        launch(slow + ["-uiTestingTab", "library"])
        let first = app.buttons["poster.1"], other = app.buttons["poster.9"]
        XCTAssertTrue(first.waitForExistence(slow: 20), "No posters:\n\(app.debugDescription)")
        first.press(forDuration: 1.0)
        tap("poster.menu.select")
        XCTAssertTrue(app.buttons["select.done"].waitForExistence(slow: 5), "Select didn't start selecting")
        other.tap()
        tap("select.more")
        tap("select.unread")
        tap("select.unread.confirm")
        tab("Home")
        switchTo("Kid")
        tab("Library")
        XCTAssertTrue(other.waitForExistence(slow: 20), "No posters for Kid")
        sleep(15) // Past every answer Me was waiting for.
        // Chapters 1 and 2 of each are read (`-demoProgress`): 2 of 4 and 10 of 12 left.
        for (poster, unread) in [(first, "2 unread"), (other, "10 unread")] {
            XCTAssertTrue((poster.value as? String ?? "").contains(unread),
                          "\(poster) changed for Kid: \(String(describing: poster.value))")
        }
    }

    /// Kid turns on Look-Ahead Cache, which starts with the series last
    /// opened in the reader: not with the one Me was reading.
    func testLookAheadCacheDoesNotStartWithTheLastPersonsSeries() {
        launch(["-downloadsDemo", "-uiTestingShortcut", "profile:Kid",
                "-uiTestingShortcutWhenReading", "\(3 * ciSlow)"])
        firstPoster().tap()
        tap("series.continue")
        let reader = element("reader.paged")
        XCTAssertTrue(reader.waitForExistence(slow: 15), "The reader didn't open")
        XCTAssertTrue(reader.waitForNonExistence(timeout: 15 * ciSlow), "Me's reader is still open")
        wait(app.buttons["home.switchProfile"], "label == 'Switch Profile, Kid'")
        tab("Settings")
        tap("settings.downloads")
        let picker = app.buttons["settings.downloads.lookAheadCache"]
        XCTAssertTrue(picker.scrolledIntoView(in: app), "No Look-Ahead Cache")
        picker.tap()
        tap("Next 3")
        let size = element("settings.downloads.lookAheadCacheSize").firstMatch
        XCTAssertTrue(size.waitForExistence(slow: 5), "Look-Ahead Cache didn't turn on")
        let filled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (label CONTAINS ' 0 KB' OR value == '0 KB')"),
                                               object: size)
        XCTAssertEqual(XCTWaiter().wait(for: [filled], timeout: 10 * ciSlow), .timedOut,
                       "Me's series is cached for Kid: \(size.label) \(String(describing: size.value))")
    }

    /// "Switch to Kid" with a note open: it's Me's, not Kid's.
    func trace(_ fix: String) {
        launch(["-pagerFix", fix, "-demoFavorites", "-uiTestingTab", "bookmarks", "-uiTestingShortcut", "profile:Kid",
                "-uiTestingShortcutOnReturn"])
        let row = app.buttons["bookmark.1-2.4"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No bookmarks:\n\(app.debugDescription)")
        tap("bookmark.note.1-2.4")
        let field = element("bookmarkNote.field").firstMatch
        XCTAssertTrue(field.waitForExistence(slow: 5), "The note editor didn't open")
        field.tap()
        field.typeText("Harbor chase")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(field.waitForNonExistence(timeout: 15 * ciSlow), "Me's note is still open")
        let there = row.waitForExistence(slow: 15)
        let trace = "PAGERTRACE fix \(fix) there \(there): \(element("pager.trace").firstMatch.label)"
        print(trace)
        XCTFail(trace)
    }

    func testTraceA1() { trace("A") }
    func testTraceA2() { trace("A") }
    func testTraceB1() { trace("B") }
    func testTraceB2() { trace("B") }
    func testTraceC1() { trace("C") }
    func testTraceC2() { trace("C") }
    func testTraceN1() { trace("N") }

    /// "Switch to Kid" with a note open: it's Me's, not Kid's.
    func testABookmarkNoteStaysWithWhoWroteIt() {
        launch(["-demoFavorites", "-uiTestingTab", "bookmarks", "-uiTestingShortcut", "profile:Kid",
                "-uiTestingShortcutOnReturn"])
        let row = app.buttons["bookmark.1-2.4"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No bookmarks:\n\(app.debugDescription)")
        tap("bookmark.note.1-2.4")
        let field = element("bookmarkNote.field").firstMatch
        XCTAssertTrue(field.waitForExistence(slow: 5), "The note editor didn't open")
        field.tap()
        field.typeText("Harbor chase")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(field.waitForNonExistence(timeout: 15 * ciSlow), "Me's note is still open")
        XCTAssertTrue(row.waitForExistence(slow: 15), "Kid has no bookmarks:\n\(app.debugDescription)")
        XCTAssertFalse(row.label.contains("Harbor chase"), "Me's note is on Kid's bookmark")
        tab("Home")
        switchTo("Me")
        tab("Collection")
        XCTAssertTrue(row.waitForExistence(slow: 15), "Me has no bookmarks")
        XCTAssertTrue(row.label.contains("Harbor chase"), "Me's note is gone: \(row.label)")
    }

    /// A poster's unread count is each person's own.
    func testPosterCountsStartOverForTheNextPerson() {
        launch(["-demoPageCounts", "-uiTestingTab", "library"])
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters:\n\(app.debugDescription)")
        wait(poster, "value CONTAINS '2 unread'")
        poster.tap()
        tap("series.more")
        let unread = app.buttons.matching(NSPredicate(format: "identifier == 'series.more.unread' OR label == 'Mark Series as Unread'")).firstMatch
        XCTAssertTrue(unread.waitForExistence(slow: 5), "No Mark Series as Unread")
        unread.tap()
        wait(app.buttons["chapter.1-1"], "value == 'unread'")
        sleep(2) // The page loads again and records the new count.
        tab("Home")
        switchTo("Kid")
        tab("Library")
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters for Kid")
        wait(poster, "value CONTAINS '2 unread'") // Me's is 4.
    }

    // MARK: Helpers

    private var undo: XCUIElement { app.buttons["undo.button"] }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingSeed", "profiles", "-sharedDevice", "-demoServers",
                               "-demoOneServer", "-demoProgress", "-demoOwnProgress"] + extra
        app.launch()
        pick("Me")
    }

    private func firstPoster() -> XCUIElement {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 25), "No posters on Home:\n\(app.debugDescription)")
        return poster
    }

    private func markSeriesRead(_ poster: XCUIElement) {
        poster.press(forDuration: 1.5)
        // A long-press menu can drop its items' identifiers.
        let read = app.buttons.matching(NSPredicate(format: "identifier == 'poster.menu.seriesRead' OR label == 'Mark Series as Read'")).firstMatch
        XCTAssertTrue(read.waitForExistence(slow: 5), "No Mark Series as Read")
        read.tap()
    }

    /// The iPad menu's button, or the iPhone tab bar's.
    private func tab(_ name: String) {
        let menuTab = app.buttons["ipadMenu.tab.\(name.lowercased())"]
        (menuTab.exists ? menuTab : app.tabBars.buttons[name]).tap()
    }

    private func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(slow: 15), "No \(id):\n\(app.debugDescription)")
        button.tap()
    }

    private func pick(_ profile: String) {
        let tile = app.buttons["profilePicker.\(profile)"]
        XCTAssertTrue(tile.waitForExistence(slow: 15), "\"Who's reading?\" didn't show \(profile):\n\(app.debugDescription)")
        tile.tap()
    }

    /// Home's Switch Profile button, which then names the new profile.
    private func switchTo(_ profile: String) {
        let button = app.buttons["home.switchProfile"]
        XCTAssertTrue(button.waitForExistence(slow: 10), "No Switch Profile button")
        button.tap()
        pick(profile)
        wait(button, "label == 'Switch Profile, \(profile)'")
    }

    private func wait(_ element: XCUIElement, _ format: String, file: StaticString = #filePath, line: UInt = #line) {
        let matched = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [matched], timeout: 15 * ciSlow), .completed,
                       "\(element) never matched \(format): \(String(describing: element.value))", file: file, line: line)
    }
}
