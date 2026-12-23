import XCTest

/// iPhone and iPad: a grouped new-chapters notification comes, and holding
/// it lists every series with Download All New (docs/COLLECTION.md,
/// "Notifications"). Screenshots for the look check, with covers when
/// `TEST_RUNNER_MR_COVER_BASE` is `tools/demo_cover_server.py`'s URL.
final class ChapterNotificationUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let app = XCUIApplication()
    private var allowed = false
    /// By its text: the banner's own name differs between iOS versions.
    private var banner: XCUIElement { labelled("CONTAINS 'new chapters in'") }

    private func labelled(_ condition: String) -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label " + condition)).firstMatch
    }

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    func testHoldingAGroupedNotificationListsEverySeries() {
        let download = springboard.buttons["Download All New"].firstMatch
        for style in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = style
            let name = style == .light ? "light" : "dark"
            // iPad takes a test's hold on the banner as a tap, and iPhone
            // takes none in Notification Center.
            for place in ["center", "banner"] {
                notify()
                if place == "center" { shot("notification-\(name)") }
                if place == "center" { holdInNotificationCenter() } else { banner.press(forDuration: 3) }
                if download.waitForExistence(slow: 10) { break }
                shot("not-opened-\(place)-\(name)")
            }
            XCTAssertTrue(download.exists, "Holding it didn't open the list:\n\(springboard.debugDescription)")
            XCTAssertTrue(labelled("BEGINSWITH 'Since '").waitForExistence(slow: 20),
                          "The list stayed empty:\n\(springboard.debugDescription)")
            shot("notification-held-\(name)")
            XCUIDevice.shared.press(.home)
        }
    }

    /// Opens the app and leaves it, and waits for its notification. A
    /// simulator that just got the app may not know it yet: iOS then asks
    /// nothing, or drops the notification. A new launch sends again.
    private func notify() {
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoUpdates", "-uiTestingNotify",
                               "-uiTestingTab", "favorites"]
        if let covers = ProcessInfo.processInfo.environment["MR_COVER_BASE"] {
            app.launchArguments += ["-demoCoverBase", covers]
        }
        for _ in 1...3 {
            XCUIDevice.shared.press(.home)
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
            if banner.waitForExistence(slow: 20) { return }
        }
        XCTFail("No notification came:\n\(springboard.debugDescription)")
    }

    private func holdInNotificationCenter() {
        // The banner goes first.
        sleep(8)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)))
        XCTAssertTrue(banner.waitForExistence(slow: 10), "Not in Notification Center:\n\(springboard.debugDescription)")
        // Still sliding in, it takes no hold.
        sleep(2)
        banner.press(forDuration: 3)
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
