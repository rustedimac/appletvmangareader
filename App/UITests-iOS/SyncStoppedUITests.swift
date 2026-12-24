import XCTest

/// Settings → Cloud Sync and Backup when sync stops to ask, and restoring
/// the backup from before the first sync (`-uiTestingSeed sync`).
final class SyncStoppedUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    func testManyMissingItemsStopSyncAndComeBackLight() { check("light") }
    func testManyMissingItemsStopSyncAndComeBackDark() { check("dark") }

    /// Removing a server with 40 favorites stops sync until the person
    /// answers; Put Back brings them back.
    private func check(_ appearance: String) {
        app.launchArguments = ["-uiTesting", "-uiTestingSeed", "sync", "-uiTestingTab", "settings", "-uiTestingAppearance", appearance]
        app.launch()
        open("settings.icloud")
        XCTAssertTrue(upToDate.waitForExistence(slow: 15))
        app.backButton().tap()

        open("settings.servers")
        open("settings.server.Test Kavita")
        open("serverEditor.remove")
        open("serverEditor.confirmRemove")
        XCTAssertTrue(element("settings.addServer").waitForExistence(slow: 5))
        app.backButton().tap()

        open("settings.icloud")
        XCTAssertTrue(element("icloud.putBack").waitForExistence(slow: 20))
        shots("sync-stopped-\(appearance)")
        open("icloud.deleteMissing")
        XCTAssertTrue(element("icloud.confirmDelete").waitForExistence(slow: 5))
        shot("sync-confirm-delete-\(appearance)")
        app.alerts.buttons["Cancel"].tap()
        open("icloud.putBack")
        XCTAssertTrue(upToDate.waitForExistence(slow: 15))

        open("icloud.restoreFirst")
        XCTAssertTrue(element("icloud.confirmRestore").waitForExistence(slow: 5))
        shot("sync-confirm-restore-\(appearance)")
        element("icloud.confirmRestore").tap()
        XCTAssertTrue(element("backup.restored").waitForExistence(slow: 10))
        shot("sync-restored-first-seen-\(appearance)")
        assertInView(element("backup.restored"))
        shots("sync-restored-\(appearance)")
        app.backButton().tap()
        open("settings.servers")
        XCTAssertTrue(element("settings.server.Test Kavita").waitForExistence(slow: 5))
    }

    /// A restore that fails says why in an alert, never with a check mark.
    func testARestoreThatFailsShowsAnAlert() {
        app.launchArguments = ["-uiTesting", "-uiTestingSeed", "sync", "-uiTestingLosesFirstBackup", "-uiTestingTab", "settings"]
        app.launch()
        open("settings.icloud")
        XCTAssertTrue(upToDate.waitForExistence(slow: 15))
        open("icloud.restoreFirst")
        XCTAssertTrue(element("icloud.confirmRestore").waitForExistence(slow: 5))
        element("icloud.confirmRestore").tap()
        let alert = app.alerts["Couldn't Restore"]
        let appeared = alert.waitForExistence(slow: 10)
        shot("sync-restore-failed")
        XCTAssertTrue(appeared, "No alert says the restore failed")
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'BeforeFirstSync'")).firstMatch.exists,
                      "The alert doesn't say why")
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5 * ciSlow))
        XCTAssertFalse(element("backup.restored").exists)
    }

    /// iCloud, Google Drive or Off, one at a time. Google Drive asks to sign in.
    func testSyncServiceIsPicked() {
        app.launchArguments = ["-uiTesting", "-uiTestingSeed", "sync", "-uiTestingSync", "off", "-googleDrive", "out", "-uiTestingTab", "settings"]
        app.launch()
        open("settings.icloud")
        XCTAssertTrue(element("sync.service").waitForExistence(slow: 10))
        XCTAssertFalse(element("icloud.status").exists)
        shots("sync-off")
        pick("Google Drive")
        XCTAssertTrue(status("Not signed in").waitForExistence(slow: 5))
        XCTAssertTrue(element("googleDrive.signIn").exists)
        XCTAssertFalse(element("icloud.syncNow").exists)
        shots("sync-google-drive-signed-out")
        open("googleDrive.signIn")
        let prompt = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(slow: 10), "The system didn't ask about signing in")
        shot("google-drive-sign-in-prompt")
        XCTAssertTrue(prompt.label.contains("ato。Reader"), prompt.label)
        prompt.buttons["Cancel"].tap()
        pick("iCloud")
        XCTAssertTrue(upToDate.waitForExistence(slow: 15))
        XCTAssertFalse(element("googleDrive.signIn").exists)
        shots("sync-icloud")
        pick("Off")
        XCTAssertTrue(element("icloud.status").waitForNonExistence(timeout: 5 * ciSlow))
    }

    /// Signing out asks first and stops sync; a sign-in that Google ended can
    /// be renewed.
    func testGoogleDriveSignIn() {
        for (seed, appearance) in [("in", "dark"), ("ended", "light")] {
            app.launchArguments = ["-uiTesting", "-uiTestingTab", "settings", "-uiTestingAppearance", appearance,
                                   "-googleDrive", seed, "-uiTestingSync", "googleDrive"]
            app.launch()
            open("settings.icloud")
            XCTAssertTrue((seed == "in" ? upToDate : status("Signed out by Google")).waitForExistence(slow: 15))
            XCTAssertEqual(element("googleDrive.signIn").exists, seed == "ended")
            shots("google-drive-\(seed)")
            open("googleDrive.signOut")
            XCTAssertTrue(element("googleDrive.confirmSignOut").waitForExistence(slow: 5))
            shot("google-drive-sign-out-\(appearance)")
            element("googleDrive.confirmSignOut").tap()
            XCTAssertTrue(status("Not signed in").waitForExistence(slow: 5))
            XCTAssertFalse(element("googleDrive.account").exists)
            XCTAssertTrue(element("googleDrive.signIn").exists)
        }
    }

    private func pick(_ service: String) {
        open("sync.service")
        let choice = app.buttons[service].firstMatch
        XCTAssertTrue(choice.waitForExistence(slow: 5), "No \(service) among the choices")
        choice.tap()
    }

    private func status(_ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier == 'icloud.status' AND label CONTAINS %@", text)).firstMatch
    }

    private var upToDate: XCUIElement { status("Up to date") }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// The whole row can be read without scrolling: under the navigation bar
    /// and above the tab bar. A row behind the tab bar still counts as
    /// hittable, so this compares frames.
    private func assertInView(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        let tabBar = app.tabBars.firstMatch
        // iPad has its tab bar at the top.
        let bottom = tabBar.exists && tabBar.frame.midY > window.midY ? tabBar.frame.minY : window.maxY
        let top = app.navigationBars.firstMatch.frame.maxY
        let deadline = Date().addingTimeInterval(3 * ciSlow)
        var frame = row.frame
        while !(frame.minY >= top && frame.maxY <= bottom), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
            frame = row.frame
        }
        XCTAssertTrue(frame.minY >= top && frame.maxY <= bottom,
                      "\(row) is at \(frame), outside \(top)...\(bottom)", file: file, line: line)
    }

    /// Scrolls to a row and taps it. A row behind the page title still counts
    /// as hittable, but the tap goes to the title.
    private func open(_ id: String) {
        let row = element(id)
        _ = row.waitForExistence(slow: 5)
        func isInTheOpen() -> Bool { row.exists && row.isHittable && row.frame.midY > 120 }
        for _ in 0..<8 where !isInTheOpen() { app.swipeUp() }
        for _ in 0..<8 where !isInTheOpen() { app.swipeDown() }
        XCTAssertTrue(row.exists, "No \(id):\n\(app.debugDescription)")
        row.tap()
    }

    private func shots(_ name: String) {
        for (orientation, suffix) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            shot("\(name)-\(suffix)")
        }
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
