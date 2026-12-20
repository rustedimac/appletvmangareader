import XCTest

/// Checklist tour: SettingsSwitches (#298). Settings with the demo servers.
/// Steps, as SharedDeviceUITests and SettingsSwitchStabilityUITests do:
/// Shared Device starts off, so Switch Profile, Manage Profiles and Read as
/// Guest are absent; turn it on, and those rows come in under the switch;
/// turn it off, and they go. Shared Device is on the Settings page itself
/// (its own test opens Settings and scrolls to it); the sweep over every
/// switch on each page is SettingsSwitchStabilityUITests, not repeated here.
/// Pass when: Rows appear or go only below the switch; the page never jumps.
final class TourSettingsSwitchesUITests: ChecklistTour {
    func testSettingsSwitches() {
        eachLook(["-demoServers", "-uiTestingTab", "settings"]) { look in
            XCTAssertTrue(element("settings.readerDefaults").waitForExistence(slow: 15), "Settings didn't open (\(look)):\n\(app.debugDescription)")
            checkpoint("settings-top", look)

            let shared = element("settings.sharedDevice")
            scrollTo(shared)
            XCTAssertTrue(shared.exists, "No Shared Device switch (\(look))")
            checkpoint("shared-device-off", look)

            tapSwitch(shared)
            find(shared)
            // The rows come in under the switch.
            for id in ["settings.switchProfile", "settings.manageProfiles", "settings.startGuest"] {
                let row = element(id)
                for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp() }
                XCTAssertTrue(row.waitForExistence(slow: 5), "\(id) didn't come in with Shared Device on (\(look)):\n\(app.debugDescription)")
            }
            checkpoint("shared-device-on", look)

            // Off again: the rows go, with no relaunch.
            find(shared)
            tapSwitch(shared)
            find(shared)
            for _ in 0..<4 { app.swipeUp() }
            XCTAssertFalse(element("settings.switchProfile").waitForExistence(slow: 2), "Switch Profile stayed with Shared Device off (\(look))")
            checkpoint("shared-device-off-again", look)
        }
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func scrollTo(_ target: XCUIElement) {
        for _ in 0..<8 where !(target.exists && target.isHittable) { app.swipeUp() }
        XCTAssertTrue(target.exists && target.isHittable, "Couldn't scroll to \(target):\n\(app.debugDescription)")
    }

    /// Scrolls to an element wherever the page has been scrolled: up a bit,
    /// then back down (as SharedDeviceUITests.find does).
    private func find(_ target: XCUIElement) {
        sleep(1)
        for _ in 0..<4 where !(target.exists && target.isHittable) { app.swipeUp() }
        for _ in 0..<8 where !(target.exists && target.isHittable) { app.swipeDown() }
        XCTAssertTrue(target.exists && target.isHittable, "Couldn't find \(target):\n\(app.debugDescription)")
    }

    /// Taps the switch itself (the right end of the row), waiting for the
    /// page to stop moving first, and once more if the first tap did nothing
    /// (as SharedDeviceUITests.tapSwitch does).
    private func tapSwitch(_ toggle: XCUIElement) {
        liftClearOfTabMenu(toggle)
        waitUntilStill(toggle)
        let before = toggle.value as? String
        let control = toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        if valueChanges(toggle, from: before) { return }
        if !toggle.exists { find(toggle) }
        if (toggle.value as? String) != before { return }
        liftClearOfTabMenu(toggle)
        waitUntilStill(toggle)
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        _ = valueChanges(toggle, from: before)
    }

    private func valueChanges(_ element: XCUIElement, from before: String?) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if element.exists, (element.value as? String) != before { return true }
            usleep(200_000)
        }
        return false
    }

    /// Waits for a swipe's fling to settle: the element sits at the same
    /// place twice in a row, 0.3 s apart (up to 3 s).
    private func waitUntilStill(_ element: XCUIElement) {
        var last = element.frame
        for _ in 0..<10 {
            usleep(300_000)
            let now = element.frame
            if abs(now.minY - last.minY) < 0.5 { return }
            last = now
        }
    }

    /// iPad: the floating tab menu sits over the bottom right corner, where
    /// a switch is. Drag the page up, slowly and on the left, until the row
    /// is above the menu.
    private func liftClearOfTabMenu(_ row: XCUIElement) {
        let menu = element("ipadMenu.tabs")
        guard menu.exists else { return }
        for _ in 0..<5 where row.frame.maxY > menu.frame.minY {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
    }
}
