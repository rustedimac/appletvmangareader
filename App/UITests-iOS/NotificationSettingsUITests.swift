import XCTest

/// iPhone and iPad: Settings > Notifications (docs/COLLECTION.md,
/// "Notifications"): off at first, each way to send shows its own rows, and
/// a time can be added and removed. Screenshots in Light and Dark for the
/// look check.
final class NotificationSettingsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Scrolls Settings until `id` is on screen with room below it.
    private func show(_ id: String) -> XCUIElement {
        let row = element(id)
        var swipes = 0
        while !(row.exists && row.isHittable), swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "No \(id) in Settings:\n\(app.debugDescription)")
        return row
    }

    private func pick(_ choice: String, from id: String) {
        element(id).tap()
        let item = app.buttons[choice].firstMatch
        XCTAssertTrue(item.waitForExistence(slow: 5), "No \(choice) in the menu:\n\(app.debugDescription)")
        item.tap()
    }

    func testEachWayToSendInLightAndDark() {
        for appearance in ["light", "dark"] {
            app?.terminate()
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "settings", "-uiTestingAppearance", appearance]
            app.launch()
            XCTAssertTrue(element("settings.readerDefaults").waitForExistence(slow: 15),
                          "Settings never showed:\n\(app.debugDescription)")
            show("settings.notifications").tap()

            let toggle = app.switches["settings.notifications.on"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(slow: 10), "The Notifications page didn't open")
            XCTAssertEqual(toggle.value as? String, "0", "Off at first")
            XCTAssertFalse(element("settings.notifications.mode").exists)
            shot("settings-notifications-off-\(appearance)")

            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
            let add = element("settings.notifications.addTime")
            XCTAssertTrue(add.waitForExistence(slow: 5), "At Set Times is the first choice:\n\(app.debugDescription)")
            add.tap()
            let remove = app.buttons["Remove Time 2"].firstMatch
            XCTAssertTrue(remove.waitForExistence(slow: 5))
            shot("settings-notifications-times-\(appearance)")
            XCUIDevice.shared.orientation = .landscapeLeft
            shot("settings-notifications-times-landscape-\(appearance)")
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(remove.waitForExistence(slow: 5))
            remove.tap()
            XCTAssertTrue(remove.waitForNonExistence(timeout: 5 * ciSlow))

            element("settings.notifications.days").tap()
            let weekdays = app.buttons["Weekdays"].firstMatch
            XCTAssertTrue(weekdays.waitForExistence(slow: 5))
            weekdays.tap()
            // The menu stays open, and each day is one item in it.
            shot("settings-notifications-days-\(appearance)")
            app.buttons["Monday"].firstMatch.tap()
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap()
            XCTAssertEqual(element("settings.notifications.days").value as? String, "Tue, Wed, Thu, Fri")

            pick("Every Few Hours", from: "settings.notifications.mode")
            XCTAssertTrue(element("settings.notifications.every").waitForExistence(slow: 5))
            shot("settings-notifications-hours-\(appearance)")

            pick("As They Arrive", from: "settings.notifications.mode")
            XCTAssertTrue(element("settings.notifications.days").waitForNonExistence(timeout: 5 * ciSlow))
            shot("settings-notifications-arrive-\(appearance)")
        }
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
