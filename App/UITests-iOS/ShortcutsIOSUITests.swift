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
        // iPhone and iPad: Stats is a page pushed in Collection.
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
}
