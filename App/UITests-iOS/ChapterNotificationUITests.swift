import XCTest

/// iPhone and iPad: a grouped new-chapters notification comes, and holding
/// it lists every series with Download All New (docs/COLLECTION.md,
/// "Notifications"). Screenshots for the look check.
final class ChapterNotificationUITests: XCTestCase {
    func testHoldingAGroupedNotificationListsEverySeries() {
        continueAfterFailure = false
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = XCUIApplication()
        for style in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = style
            app.terminate()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoUpdates", "-uiTestingNotify",
                                   "-uiTestingTab", "favorites"]
            app.launch()
            let allow = springboard.alerts.buttons["Allow"].firstMatch
            if style == .light {
                XCTAssertTrue(allow.waitForExistence(slow: 20), "iOS never asked:\n\(springboard.debugDescription)")
                allow.tap()
            }
            // Time for the covers.
            sleep(3)
            XCUIDevice.shared.press(.home)

            let banner = springboard.otherElements["NotificationShortLookView"].firstMatch
            XCTAssertTrue(banner.waitForExistence(slow: 30), "No notification came:\n\(springboard.debugDescription)")
            shot("notification-\(style == .light ? "light" : "dark")")
            banner.press(forDuration: 1.5)
            XCTAssertTrue(springboard.buttons["Download All New"].firstMatch.waitForExistence(slow: 10),
                          "Holding it didn't open the list:\n\(springboard.debugDescription)")
            shot("notification-held-\(style == .light ? "light" : "dark")")
            XCUIDevice.shared.press(.home)
        }
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
