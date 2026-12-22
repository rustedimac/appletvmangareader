import XCTest

/// iPhone and iPad: a grouped new-chapters notification comes, and holding
/// it lists every series with Download All New (docs/COLLECTION.md,
/// "Notifications"). Screenshots for the look check, with covers when
/// `TEST_RUNNER_MR_COVER_BASE` is `tools/demo_cover_server.py`'s URL.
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
            if let covers = ProcessInfo.processInfo.environment["MR_COVER_BASE"] {
                app.launchArguments += ["-demoCoverBase", covers]
            }
            app.launch()
            let allow = springboard.alerts.buttons["Allow"].firstMatch
            // iOS asks once per install: not again in Dark or on a retry.
            // On a new simulator it can take over 20 seconds.
            if style == .light, allow.waitForExistence(timeout: 60) { allow.tap() }
            // Time for the covers.
            sleep(3)
            XCUIDevice.shared.press(.home)

            // By its text: the banner's own name differs between iOS versions.
            let banner = springboard.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'new chapters in'")).firstMatch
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
