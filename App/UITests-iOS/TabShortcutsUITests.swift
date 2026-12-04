import XCTest

/// iPhone and iPad with a hardware keyboard: ⌘F opens Search and ⌘, opens
/// Settings from any tab (`tabKeyboardShortcuts`, HIG Keyboards).
/// TESTING_GUIDE IOS-59.
final class TabShortcutsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
    }

    func testCommandFOpensSearchAndCommandCommaOpensSettings() {
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(timeout: 15), "Home didn't open:\n\(app.debugDescription)")
        XCTAssertFalse(app.searchFields.firstMatch.exists, "A search field shows on Home")

        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5),
                      "⌘F didn't open Search:\n\(app.debugDescription)")

        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.descendants(matching: .any)["settings.addServer"].waitForExistence(timeout: 5),
                      "⌘, didn't open Settings:\n\(app.debugDescription)")

        // And back to Search from Settings.
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5),
                      "⌘F didn't open Search from Settings:\n\(app.debugDescription)")
    }
}
