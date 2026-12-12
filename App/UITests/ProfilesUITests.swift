import XCTest

final class ProfilesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testSingleProfileSkipsPicker() {
        let app = XCUIApplication.launched()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Who's reading?"].exists)
    }

    func testPickerShowsAtLaunchWithTwoProfiles() {
        let app = XCUIApplication.launched(seed: "profiles", tab: "settings")
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("profilePicker.Me").exists)
        let kid = app.element("profilePicker.Kid")
        select(kid, .right)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10))
        // Settings shows the newly active profile.
        XCTAssertTrue(app.staticTexts["Kid"].waitForExistence(timeout: 5))
    }

    func testAddProfileThenSwitch() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.manageProfiles"))
        select(app.element("profiles.add"))
        // The name is prefilled, so no typing is needed.
        // A new profile is created with "Add Profile" (the only button besides Delete).
        select(app.element("profileEditor.add"))
        XCTAssertTrue(app.element("profiles.row.Profile 2").waitForExistence(timeout: 5))

        XCUIRemote.shared.press(.menu)
        select(app.element("settings.switchProfile"), .up)
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 5))
        select(app.element("profilePicker.Profile 2"), .right)
        XCTAssertTrue(app.staticTexts["Profile 2"].waitForExistence(timeout: 5))
    }

    /// With two profiles and Guest, Down from the first tile (not only the
    /// middle one) reaches Manage Profiles (John 2026-12-08).
    func testManageProfilesReachableFromEveryTile() {
        let app = XCUIApplication.launched(seed: "profiles", tab: "settings")
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 10))
        let manage = app.element("profilePicker.manage")
        for tile in ["profilePicker.Me", "profilePicker.Kid", "profilePicker.guest"] {
            XCTAssertTrue(focus(app.element(tile), .left))
            XCUIRemote.shared.press(.down)
            XCTAssertTrue(waitUntil(manage, "hasFocus == true", timeout: 3), "Down from \(tile) didn't reach Manage Profiles")
            XCUIRemote.shared.press(.up)
        }
    }

    /// Opened from Settings, Back closes the picker and goes back to
    /// Settings with the same profile, instead of leaving the app.
    func testBackFromSwitchProfileReturnsToSettings() {
        let app = XCUIApplication.launched(seed: "profiles", tab: "settings")
        select(app.element("profilePicker.Kid"), .right)
        let row = app.element("settings.switchProfile")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        select(row, .up)
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 5))

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 5), "Back didn't return to Settings")
        XCTAssertEqual(app.state, .runningForeground, "Back left the app")
        XCTAssertFalse(app.staticTexts["Who's reading?"].exists)
        XCTAssertTrue(app.staticTexts["Kid"].exists, "Back changed the profile")
    }

    /// At launch there's nothing behind "Who's reading?", and Back does
    /// nothing there: it never leaves the app (John 2026-12-09).
    func testBackAtLaunchStaysInTheApp() {
        let app = XCUIApplication.launched(seed: "profiles", tab: "settings")
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(app.state, .runningForeground, "Back left the app from the launch picker")
        XCTAssertTrue(app.staticTexts["Who's reading?"].exists, "the picker went away")
        // The picker still works after the ignored press.
        select(app.element("profilePicker.Kid"), .right)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10))
    }

    func testDeleteProfile() {
        let app = XCUIApplication.launched(seed: "profiles", tab: "settings")
        select(app.element("profilePicker.Me"), .left)
        select(app.element("settings.manageProfiles"))
        select(app.element("profiles.row.Kid"))
        select(app.element("profileEditor.delete"))
        select(app.element("profileEditor.confirmDelete"), .right)
        XCTAssertTrue(app.element("profiles.row.Me").waitForExistence(timeout: 5))
        XCTAssertFalse(app.element("profiles.row.Kid").exists)
    }
}
