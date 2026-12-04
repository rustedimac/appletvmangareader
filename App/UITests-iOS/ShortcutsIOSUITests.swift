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
        // The section tab is a pill where it fits, a segmented control on narrow iPhones (SmokeUITests).
        let pill = app.buttons["collection.section.stats"]
        let button = pill.waitForExistence(timeout: 15) ? pill : app.segmentedControls.buttons["Stats"]
        XCTAssertTrue(button.exists, "open:stats didn't open Collection:\n\(app.debugDescription)")
        XCTAssertTrue(button.isSelected, "the Stats section isn't marked open")
    }

    /// Library's content (the server rows) stands in for the tab's selected state.
    func testOpenLibrarySelectsLibraryTab() {
        launch(shortcut: "open:library")
        XCTAssertTrue(app.buttons["library.server.Demo Kavita"].waitForExistence(timeout: 15),
                      "open:library didn't show the Library:\n\(app.debugDescription)")
    }

    /// `continue` opens the reader on the newest History series, as a Top Shelf read link does.
    /// The reader's close isn't asserted here: only that it opened.
    func testContinueOpensReader() {
        launch(shortcut: "continue", extra: ["-demoHistory"])
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15), "continue didn't open the reader")
    }
}
