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
        // By its text: the banner's own name differs between iOS versions.
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'new chapters in'")).firstMatch
        var allowed = false
        for style in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = style
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoUpdates", "-uiTestingNotify",
                                   "-uiTestingTab", "favorites"]
            if let covers = ProcessInfo.processInfo.environment["MR_COVER_BASE"] {
                app.launchArguments += ["-demoCoverBase", covers]
            }
            // A simulator that just got the app may not know it yet: iOS then
            // asks nothing, or drops the notification. A new launch sends again.
            for _ in 1...3 {
                app.terminate()
                app.launch()
                // Asked once per install, so not on a retry of the test.
                let allow = springboard.alerts.buttons["Allow"].firstMatch
                if !allowed, allow.waitForExistence(timeout: 45) {
                    allow.tap()
                    allowed = true
                }
                // Time for the covers.
                sleep(3)
                XCUIDevice.shared.press(.home)
                if banner.waitForExistence(slow: 20) { break }
            }
            XCTAssertTrue(banner.exists, "No notification came:\n\(springboard.debugDescription)")
            shot("notification-\(style == .light ? "light" : "dark")")
            // Held in Notification Center: iOS takes a test's hold on the
            // banner itself as a tap.
            sleep(8)
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
                .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)))
            XCTAssertTrue(banner.waitForExistence(slow: 10), "Not in Notification Center:\n\(springboard.debugDescription)")
            // Still sliding in, Notification Center takes no hold.
            sleep(2)
            let download = springboard.buttons["Download All New"].firstMatch
            for _ in 1...2 where !download.exists {
                banner.press(forDuration: 3)
                _ = download.waitForExistence(slow: 10)
            }
            XCTAssertTrue(download.exists,
                          "Holding it didn't open the list:\n\(springboard.debugDescription)")
            let since = springboard.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Since '")).firstMatch
            XCTAssertTrue(since.waitForExistence(slow: 20), "The list stayed empty:\n\(springboard.debugDescription)")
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
