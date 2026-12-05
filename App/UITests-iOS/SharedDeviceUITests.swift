import XCTest

/// iPhone, iPad and Mac are one person's by default: no profile rows, no
/// Guest, no "Who's reading?". Settings → Advanced → Shared Device brings
/// them back, and an upgrade that already has several profiles starts with
/// it on (docs/IOS.md, "Profiles").
final class SharedDeviceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testProfilesHiddenUntilSharedDeviceIsOn() {
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        openSettings()
        let shared = element("settings.sharedDevice")
        scrollTo(shared)
        XCTAssertEqual(shared.value as? String, "0", "Shared Device should start off")
        XCTAssertFalse(element("settings.switchProfile").exists, "Switch Profile showed with Shared Device off")
        XCTAssertFalse(element("settings.manageProfiles").exists, "Manage Profiles showed with Shared Device off")
        XCTAssertFalse(element("settings.startGuest").exists, "Read as Guest showed with Shared Device off")

        tapSwitch(shared)
        find(shared)
        XCTAssertEqual(shared.value as? String, "1", "Shared Device didn't turn on")
        // The profile rows and Read as Guest come in under the switch, never
        // above it (docs/DESIGN_GUIDE.md, "Switches add rows below
        // themselves"; SettingsSwitchStabilityUITests checks nothing above
        // it moves). iOS 27 lists only rows near the screen: look below.
        for id in ["settings.switchProfile", "settings.manageProfiles", "settings.startGuest"] {
            let row = element(id)
            for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(id) didn't come back:\n\(app.debugDescription)")
            if shared.exists {
                XCTAssertGreaterThan(row.frame.minY, shared.frame.maxY - 1, "\(id) came in above Shared Device")
            }
        }

        // Off again hides them without a relaunch.
        find(shared)
        tapSwitch(shared)
        find(shared)
        XCTAssertEqual(shared.value as? String, "0", "Shared Device didn't turn off")
        // Look where they were, under the switch.
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(element("settings.startGuest").waitForExistence(timeout: 2))
        XCTAssertFalse(element("settings.manageProfiles").exists)
        XCTAssertFalse(element("settings.switchProfile").exists)
    }

    func testSeveralProfilesKeepPickerAfterUpgrade() {
        // Two saved profiles and no choice made yet: Shared Device starts on.
        app.launchArguments = ["-uiTesting", "-uiTestingSeed", "profiles"]
        app.launch()
        XCTAssertTrue(element("profilePicker.Kid").waitForExistence(timeout: 15),
                      "\"Who's reading?\" didn't show with two profiles:\n\(app.debugDescription)")
    }

    func testSharedDeviceArgumentTurnsProfilesOn() {
        app.launchArguments = ["-uiTesting", "-demoServers", "-sharedDevice"]
        app.launch()
        openSettings()
        // Under the Shared Device switch, near the end of the page.
        let row = element("settings.switchProfile")
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 10),
                      "Switch Profile missing with -sharedDevice")
    }

    // MARK: Helpers

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func openSettings() {
        let inBar = app.tabBars.buttons["Settings"]
        if inBar.waitForExistence(timeout: 15) {
            inBar.tap()
        } else {
            let other = app.buttons.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
            XCTAssertTrue(other.waitForExistence(timeout: 5), "No Settings tab:\n\(app.debugDescription)")
            other.tap()
        }
        XCTAssertTrue(element("settings.readerDefaults").waitForExistence(timeout: 10), "Settings didn't open")
    }

    private func scrollTo(_ target: XCUIElement, up: Bool = false) {
        for _ in 0..<8 where !(target.exists && target.isHittable) {
            if up { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(target.exists && target.isHittable, "Couldn't scroll to \(target):\n\(app.debugDescription)")
    }

    /// Scrolls to an element wherever the page has been scrolled: down the
    /// page first, then back up.
    private func find(_ target: XCUIElement) {
        sleep(1)
        for _ in 0..<4 where !(target.exists && target.isHittable) { app.swipeUp() }
        for _ in 0..<8 where !(target.exists && target.isHittable) { app.swipeDown() }
        XCTAssertTrue(target.exists && target.isHittable, "Couldn't find \(target):\n\(app.debugDescription)")
    }

    /// Taps the switch itself: a tap on the middle of a wide toggle row can
    /// land on the label, which doesn't flip it on every iOS version.
    private func tapSwitch(_ toggle: XCUIElement) {
        liftClearOfTabMenu(toggle)
        let control = toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        sleep(1)
    }

    /// iPad: the floating tab menu sits over the bottom right corner, which
    /// is where a row's switch is. A row that stops level with the menu is
    /// hittable in its middle, but a tap on its switch lands on a tab and
    /// leaves Settings. Nudges the page up until the row is above the menu;
    /// the page's bottom inset always leaves room for that (at the end of
    /// the page the last row stops about 12 pt above the menu on an iPad
    /// Pro 13", so there's no margin to ask for beyond "not under it").
    private func liftClearOfTabMenu(_ row: XCUIElement) {
        let menu = element("ipadMenu.tabs")
        guard menu.exists else { return }
        for _ in 0..<5 where row.frame.maxY > menu.frame.minY {
            // A slow drag on the left, clear of the menu: no fling.
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertLessThanOrEqual(row.frame.maxY, menu.frame.minY,
                                 "\(row) is still under the iPad tab menu:\n\(app.debugDescription)")
    }
}
