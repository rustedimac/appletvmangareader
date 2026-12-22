import XCTest

/// Siri and Shortcuts commands (docs/SHORTCUTS.md), launched with -uiTestingShortcut, which hands the command to ShortcutRouter like the intents do.
final class ShortcutsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(shortcut: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingShortcut", shortcut] + extra
        app.launch()
        return app
    }

    func testOpenStatsShowsCollectionStats() {
        let app = launch(shortcut: "open:stats")
        let stats = app.element("collection.section.stats")
        XCTAssertTrue(stats.waitForExistence(timeout: 15), "open:stats didn't open Collection")
        // The section's selected state can land a moment after the row
        // appears (the request is picked up once Collection shows).
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: stats)
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 10), .completed, "the Stats section isn't marked open")
    }

    /// Library's content (the server rows) stands in for the tab's selected state.
    func testOpenLibrarySelectsLibraryTab() {
        let app = launch(shortcut: "open:library")
        XCTAssertTrue(app.buttons["library.server.Demo Kavita"].waitForExistence(timeout: 15),
                      "open:library didn't show the Library")
    }

    /// `continue` opens the reader on the newest History series, as a Top Shelf read link does.
    func testContinueOpensReader() {
        let app = launch(shortcut: "continue", extra: ["-demoHistory"])
        XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 15), "continue didn't open the reader")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
    }

    /// A shortcut waits behind the profile picker like any other route into the app.
    func testShortcutWaitsForWhosReading() {
        let app = launch(shortcut: "open:stats", extra: ["-uiTestingSeed", "profiles"])
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 15), "the picker didn't show first")
    }

    /// `profile:<name>` switches as "Switch to <name>" does: the named profile
    /// becomes active and the picker that "profiles" shows at launch goes away.
    /// Apple TV has no profile button in Home's bar (`browseBar` drops bar
    /// actions there), so Settings' Switch Profile row names the profile.
    func testSwitchToNamedProfile() {
        let app = launch(shortcut: "profile:Kid", extra: ["-uiTestingSeed", "profiles", "-uiTestingTab", "settings"])
        let row = app.element("settings.switchProfile")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "Settings didn't show after the switch")
        XCTAssertFalse(app.staticTexts["Who's reading?"].exists, "the picker is still showing")
        // A tvOS button reads its texts as one label ("Kid, Switch Profile").
        let named = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH 'Kid'"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [named], timeout: 5), .completed, "the active profile isn't Kid: \(row.label)")
    }

    /// "Switch to Kid" while Me reads from a link: the reader closes.
    func testSwitchingProfileClosesALinkedReader() {
        let app = launch(shortcut: "profile:Kid", extra: ["-uiTestingSeed", "profiles",
                                                          "-uiTestingOpenLink", "read:Demo Kavita:3:3-2",
                                                          "-uiTestingShortcutWhenReading", "10"])
        XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 15), "the link didn't open the reader")
        XCTAssertTrue(app.element("reader.paged").waitForNonExistence(timeout: 15),
                      "Me's reader is still open after switching to Kid")
    }
}
