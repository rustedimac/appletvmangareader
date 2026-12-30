import XCTest

/// Siri and Shortcuts commands (docs/SHORTCUTS.md), launched with -uiTestingShortcut, which hands the command to ShortcutRouter like the intents do.
final class ShortcutsIOSUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(shortcut: String, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingShortcut", shortcut] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func testOpenStatsShowsCollectionStats() {
        launch(shortcut: "open:stats")
        app.expectCollectionSection("stats")
        XCTAssertTrue(element("stats.page.stats").waitForExistence(slow: 15),
                      "open:stats didn't open Stats:\n\(app.debugDescription)")
    }

    /// Library's content (the server rows) stands in for the tab's selected state.
    func testOpenLibrarySelectsLibraryTab() {
        launch(shortcut: "open:library")
        XCTAssertTrue(app.buttons["library.server.Demo Kavita"].waitForExistence(slow: 15),
                      "open:library didn't show the Library:\n\(app.debugDescription)")
    }

    /// `continue` opens the reader on the newest History series, as a Top Shelf read link does.
    /// The reader's close isn't asserted here: only that it opened.
    func testContinueOpensReader() {
        launch(shortcut: "continue", extra: ["-demoHistory"])
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "continue didn't open the reader")
    }

    /// "Switch to Kid" while Me reads from a link: the reader closes.
    func testSwitchingProfileClosesALinkedReader() {
        launch(shortcut: "profile:Kid", extra: ["-uiTestingSeed", "profiles", "-sharedDevice",
                                                "-uiTestingOpenLink", "read:Demo Kavita:3:3-2",
                                                "-uiTestingShortcutWhenReading", "\(5 * ciSlow)"])
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "The link didn't open the reader")
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 15 * ciSlow),
                      "Me's reader is still open after switching to Kid")
    }

    /// "Switch to Kid" while Me reads from the tabs: the series is On Deck
    /// for Me, not for Kid.
    func testSwitchingProfileKeepsReadingWithItsOwner() {
        launch(shortcut: "profile:Kid", extra: ["-uiTestingSeed", "profiles", "-sharedDevice", "-demoProgress",
                                                "-uiTestingShortcutWhenReading", "\(5 * ciSlow)"])
        pick("Me")
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home:\n\(app.debugDescription)")
        poster.tap()
        let read = element("series.continue")
        XCTAssertTrue(read.waitForExistence(slow: 10), "No Continue button:\n\(app.debugDescription)")
        read.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "Reader didn't open")
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 15 * ciSlow),
                      "Me's reader is still open after switching to Kid")

        checkHomeIsOf("Kid")
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Kid's Home:\n\(app.debugDescription)")
        XCTAssertFalse(element("onDeck.open").waitForExistence(slow: 3), "What Me was reading is On Deck for Kid")

        app.buttons["home.switchProfile"].tap()
        pick("Me")
        checkHomeIsOf("Me")
        XCTAssertTrue(element("onDeck.open").waitForExistence(slow: 10),
                      "What Me was reading isn't On Deck for Me:\n\(app.debugDescription)")
    }

    /// "Switch to Kid" while a guest reads: Kid is found, and the session ends.
    func testSwitchingFromAGuestOpensTheProfile() {
        launch(shortcut: "profile:Kid", extra: ["-uiTestingSeed", "profiles", "-sharedDevice",
                                                "-uiTestingShortcutWhenReading", "\(5 * ciSlow)"])
        pick("guest")
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on the guest's Home:\n\(app.debugDescription)")
        poster.tap()
        let read = element("series.continue")
        XCTAssertTrue(read.waitForExistence(slow: 10), "No Read button:\n\(app.debugDescription)")
        read.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "Reader didn't open")
        checkHomeIsOf("Kid")
    }

    private func pick(_ profile: String) {
        let tile = app.buttons["profilePicker.\(profile)"]
        XCTAssertTrue(tile.waitForExistence(slow: 15), "\"Who's reading?\" didn't show \(profile):\n\(app.debugDescription)")
        tile.tap()
    }

    /// Home's Switch Profile button names the profile reading now.
    private func checkHomeIsOf(_ profile: String, file: StaticString = #filePath, line: UInt = #line) {
        let named = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Switch Profile, \(profile)"),
                                              object: app.buttons["home.switchProfile"])
        XCTAssertEqual(XCTWaiter().wait(for: [named], timeout: 15 * ciSlow), .completed,
                       "Home isn't \(profile)'s:\n\(app.debugDescription)", file: file, line: line)
    }
}
