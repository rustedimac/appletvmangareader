import XCTest

/// Settings → iCloud Sync and Backup when sync stops to ask, and restoring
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
        shots("sync-restored-\(appearance)")
        app.backButton().tap()
        open("settings.servers")
        XCTAssertTrue(element("settings.server.Test Kavita").waitForExistence(slow: 5))
    }

    /// A restore that fails says so with a warning, never a check mark.
    func testARestoreThatFailsShowsAWarning() {
        app.launchArguments = ["-uiTesting", "-uiTestingSeed", "sync", "-uiTestingLosesFirstBackup", "-uiTestingTab", "settings"]
        app.launch()
        open("settings.icloud")
        XCTAssertTrue(upToDate.waitForExistence(slow: 15))
        open("icloud.restoreFirst")
        XCTAssertTrue(element("icloud.confirmRestore").waitForExistence(slow: 5))
        element("icloud.confirmRestore").tap()
        XCTAssertTrue(element("backup.problem").waitForExistence(slow: 10))
        XCTAssertFalse(element("backup.restored").exists)
        shot("sync-restore-failed")
    }

    private var upToDate: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier == 'icloud.status' AND label CONTAINS 'Up to date'")).firstMatch
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Scrolls to a row and taps it.
    private func open(_ id: String) {
        let row = element(id)
        _ = row.waitForExistence(slow: 5)
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeDown() }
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
