import XCTest

final class ICloudSyncUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// CI builds have no iCloud container and no Google client ID, so the
    /// screen explains why sync is off and there's nothing to pick.
    func testSyncIsOffWithAnExplanationWithoutAService() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.icloud"), maxPresses: 30)
        let service = app.element("sync.service")
        XCTAssertTrue(service.waitForExistence(timeout: 10))
        XCTAssertFalse(service.isEnabled)
        XCTAssertTrue(status(in: app, says: "Not set up").waitForExistence(timeout: 5), "status says sync isn't set up")
        XCTAssertTrue(app.element("icloud.explanation").exists)
        XCTAssertFalse(app.element("icloud.syncNow").exists)
    }

    /// iCloud, Google Drive or Off, one at a time. Google Drive asks to sign
    /// in, and says an iPhone is needed.
    func testSyncServiceIsPicked() {
        let app = XCUIApplication.launched(seed: "sync", tab: "settings", extra: ["-uiTestingSync", "off", "-googleDrive", "out"])
        select(app.element("settings.icloud"), maxPresses: 30)
        focus(app.element("sync.service"))
        XCTAssertFalse(app.element("icloud.status").exists)
        shot("sync-off")
        for (service, says) in [("Google Drive", "Not signed in"), ("iCloud", "Up to date")] {
            select(app.element("sync.service"), .up)
            let choice = app.buttons["settingsPicker.option.\(service)"]
            XCTAssertTrue(choice.waitForExistence(timeout: 5), "No \(service) among the choices")
            select(choice)
            XCTAssertTrue(status(in: app, says: says).waitForExistence(timeout: 15))
            XCTAssertEqual(app.element("googleDrive.signIn").exists, service == "Google Drive")
            shot("sync-\(service)")
        }
    }

    /// Signing out asks first and stops sync; a sign-in that Google ended can
    /// be renewed.
    func testGoogleDriveSignIn() {
        for (seed, appearance) in [("in", "light"), ("ended", "dark")] {
            let app = XCUIApplication.launched(tab: "settings", extra: ["-googleDrive", seed, "-uiTestingSync", "googleDrive",
                                                                        "-uiTestingAppearance", appearance])
            select(app.element("settings.icloud"), maxPresses: 30)
            XCTAssertTrue(status(in: app, says: seed == "in" ? "Up to date" : "Signed out by Google").waitForExistence(timeout: 15))
            XCTAssertEqual(app.element("googleDrive.signIn").exists, seed == "ended")
            focus(app.element("googleDrive.signOut"))
            shot("google-drive-\(seed)")
            select(app.element("googleDrive.signOut"))
            let confirm = app.buttons["googleDrive.confirmSignOut"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            shot("google-drive-sign-out-\(appearance)")
            select(confirm, .right)
            XCTAssertTrue(status(in: app, says: "Not signed in").waitForExistence(timeout: 5))
            focus(app.element("googleDrive.signIn"), .up)
        }
    }

    func testWiFiBackupShowsAnAddress() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.icloud"), maxPresses: 30)
        XCTAssertTrue(app.element("sync.service").waitForExistence(timeout: 10))
        select(app.element("icloud.backup"))
        let address = app.element("backup.address")
        let problem = app.element("backup.problem")
        let deadline = Date().addingTimeInterval(15)
        while !address.exists && !problem.exists && Date() < deadline { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertTrue(address.exists || problem.exists, "the page starts or explains why not")
        if address.exists {
            XCTAssertTrue(address.label.hasPrefix("http://"), address.label)
            XCTAssertTrue(app.element("backup.qr").exists)
        }
    }

    /// Removing a server with 40 favorites stops sync until the person
    /// answers; Put Back brings them back.
    func testManyMissingItemsStopSyncAndComeBack() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication.launched(seed: "sync", tab: "settings", extra: ["-uiTestingAppearance", appearance])
            select(app.element("settings.icloud"), maxPresses: 30)
            XCTAssertTrue(status(in: app, says: "Up to date").waitForExistence(timeout: 15))
            focus(app.element("icloud.restoreFirst"))
            shot("sync-up-to-date-\(appearance)")
            XCUIRemote.shared.press(.menu)

            select(app.element("settings.server.Test Kavita"), .up, maxPresses: 30)
            select(app.element("serverEditor.remove"), maxPresses: 22)
            let confirm = app.buttons["serverEditor.confirmRemove"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            select(confirm, .right)

            select(app.element("settings.icloud"), maxPresses: 30)
            let putBack = app.element("icloud.putBack")
            XCTAssertTrue(putBack.waitForExistence(timeout: 20))
            focus(putBack)
            shot("sync-stopped-\(appearance)")
            select(app.element("icloud.deleteMissing"))
            XCTAssertTrue(app.buttons["icloud.confirmDelete"].waitForExistence(timeout: 5))
            shot("sync-confirm-delete-\(appearance)")
            XCUIRemote.shared.press(.menu)
            select(putBack, .up)
            XCTAssertTrue(status(in: app, says: "Up to date").waitForExistence(timeout: 15))
            XCUIRemote.shared.press(.menu)
            focus(app.element("settings.server.Test Kavita"), .up, maxPresses: 30)
        }
    }

    /// Restoring the backup from before the first sync: "Restored" is on
    /// screen without moving focus, and a failure says why in an alert.
    func testRestoreSaysHowItWent() {
        for fails in [false, true] {
            let app = XCUIApplication.launched(seed: "sync", tab: "settings", extra: fails ? ["-uiTestingLosesFirstBackup"] : [])
            select(app.element("settings.icloud"), maxPresses: 30)
            XCTAssertTrue(status(in: app, says: "Up to date").waitForExistence(timeout: 15))
            select(app.element("icloud.restoreFirst"))
            let confirm = app.buttons["icloud.confirmRestore"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            select(confirm, .up)
            let restored = app.element("backup.restored")
            if fails {
                let alert = app.alerts["Couldn't Restore"]
                let appeared = alert.waitForExistence(timeout: 10)
                Thread.sleep(forTimeInterval: 1)
                shot("sync-restore-failed")
                XCTAssertTrue(appeared, "No alert says the restore failed")
                XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'BeforeFirstSync'")).firstMatch.exists,
                              "The alert doesn't say why")
                // tvOS lists the button twice.
                select(alert.buttons["OK"].firstMatch)
                XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
                XCTAssertFalse(restored.exists)
            } else {
                XCTAssertTrue(restored.waitForExistence(timeout: 10))
                Thread.sleep(forTimeInterval: 1)
                shot("sync-restored")
                let screen = app.windows.firstMatch.frame
                XCTAssertTrue(screen.contains(restored.frame), "\(restored.frame) is outside \(screen)")
            }
        }
    }

    private func status(in app: XCUIApplication, says text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
