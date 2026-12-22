import XCTest

/// Add Server → Folder on iPhone and iPad (docs/FOLDERS.md): the Folder
/// section comes first, the app's own folder can be picked without the
/// Files sheet, and a chosen folder hides the address, login and other
/// address rows. TESTING_GUIDE SRV-16. Also Stump's form.
final class FolderUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // No demo servers: their stand-in client would answer Test Connection.
        app.launchArguments = ["-uiTesting"]
        app.launch()
    }

    func testOnThisDeviceFolderHidesTheNetworkRows() {
        openAddServer()
        pickType("Folder")

        let choose = app.buttons["serverEditor.chooseFolder"]
        XCTAssertTrue(choose.waitForExistence(slow: 5), "No Choose a Folder button")
        XCTAssertTrue(app.textFields["serverEditor.address"].exists, "WebDAV address field before a folder is chosen")
        let onDevice = app.buttons["serverEditor.onThisDevice"]
        XCTAssertTrue(onDevice.exists)
        onDevice.tap()

        let folder = app.descendants(matching: .any)["serverEditor.folderName"]
        XCTAssertTrue(folder.waitForExistence(slow: 5), "No folder row after choosing the app's folder")
        XCTAssertFalse(app.textFields["serverEditor.address"].exists, "address field still shown for a folder")
        XCTAssertFalse(app.textFields["serverEditor.username"].exists, "login still shown for a folder")
        XCTAssertFalse(app.buttons["serverEditor.addAddress"].exists, "Other Addresses still shown for a folder")
        XCTAssertFalse(app.buttons["serverEditor.onThisDevice"].exists, "the chosen option is still offered")
        XCTAssertTrue(app.buttons["serverEditor.useWebDAV"].exists)
        let name = app.textFields["serverEditor.name"]
        XCTAssertTrue((name.value as? String)?.hasPrefix("On This") == true, "name not filled in: \(String(describing: name.value))")
        XCTAssertTrue(folder.label.contains("Ato Reader Folder"), "folder row: \(folder.label)")

        // The app's folder is empty in a fresh simulator, which still connects.
        let test = app.buttons["serverEditor.test"]
        XCTAssertTrue(scrollTo(test), "No Test Connection")
        test.tap()
        // The result is in the footer under the row, which can be below
        // the fold (and so not built yet) on an iPhone.
        let connected = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Connected'")).firstMatch
        for _ in 0..<4 where !connected.waitForExistence(slow: 3) { app.swipeUp() }
        XCTAssertTrue(connected.waitForExistence(slow: 5), "Test didn't connect:\n\(app.debugDescription)")

        // Back to WebDAV brings the address field back.
        let webdav = app.buttons["serverEditor.useWebDAV"]
        XCTAssertTrue(scrollUpTo(webdav))
        webdav.tap()
        XCTAssertTrue(app.textFields["serverEditor.address"].waitForExistence(slow: 5))
    }

    /// Stump's form (SRV-01, SRV-14): the API key only, on the page's
    /// width, in both looks and orientations, with a screenshot of each.
    func testStumpFormShowsItsAPIKeyField() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        for look in ["light", "dark"] {
            app.terminate()
            app.launchArguments = ["-uiTesting", "-uiTestingAppearance", look]
            app.launch()
            openAddServer()
            pickType("Stump")
            for (name, orientation) in [("portrait", UIDeviceOrientation.portrait), ("landscape", .landscapeLeft)] {
                XCUIDevice.shared.orientation = orientation
                sleep(2)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "stump-form-\(look)-\(name)"
                shot.lifetime = .keepAlways
                add(shot)
                let key = app.textFields["serverEditor.apiKey"]
                XCTAssertTrue(scrollTo(key), "No API key field, \(look) \(name)")
                XCTAssertFalse(app.textFields["serverEditor.username"].exists, "username shown beside the API key")
            }
            XCUIDevice.shared.orientation = .portrait
        }
    }

    // MARK: Helpers

    /// A server type: a segment, or on an iPhone in portrait an item in
    /// the Type menu.
    private func pickType(_ type: String) {
        let segment = app.segmentedControls["serverEditor.kind"].buttons[type]
        if segment.waitForExistence(slow: 3) {
            segment.tap()
            return
        }
        let menu = app.buttons["serverEditor.kind"]
        XCTAssertTrue(menu.waitForExistence(slow: 5), "No server type picker:\n\(app.debugDescription)")
        menu.tap()
        let item = app.buttons[type]
        XCTAssertTrue(item.waitForExistence(slow: 5), "No \(type) in the Type menu:\n\(app.debugDescription)")
        item.tap()
    }

    private func openAddServer() {
        let settings = tab("Settings")
        XCTAssertTrue(settings.waitForExistence(slow: 15), "No Settings tab:\n\(app.debugDescription)")
        settings.tap()
        let add = app.descendants(matching: .any)["settings.addServer"]
        // iOS 27 lists only the rows near the screen in the accessibility
        // tree, and the Downloads group pushed Add Server below the fold.
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(slow: 10),
                      "Settings didn't open:\n\(app.debugDescription)")
        let servers = app.descendants(matching: .any)["settings.servers"]
        XCTAssertTrue(scrollTo(servers), "Servers row not reachable:\n\(app.debugDescription)")
        servers.tap()
        XCTAssertTrue(scrollTo(add), "Add Server row not reachable:\n\(app.debugDescription)")
        add.tap()
        XCTAssertTrue(app.textFields["serverEditor.name"].waitForExistence(slow: 5), "Add Server didn't open")
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        // An iPad sidebar row is a cell.
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func scrollTo(_ element: XCUIElement) -> Bool {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    private func scrollUpTo(_ element: XCUIElement) -> Bool {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return true }
            app.swipeDown()
        }
        return element.exists && element.isHittable
    }
}
