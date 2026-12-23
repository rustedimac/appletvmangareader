import XCTest

/// The one series long-press menu (John, 2026-12-20; docs/CONTROLS.md,
/// "Series long-press menu"): Library grid, Library list and Home posters
/// show the same items in the same order; Download has its four choices and
/// Delete Downloads (greyed with nothing downloaded); Mark Series as Read
/// happens at once with Undo. Screenshots in Light and Dark for the iPhone
/// and iPad checks.
final class SeriesMenuUITests: XCTestCase {
    private var app: XCUIApplication!

    /// In menu order; Select only where the page can select.
    private static let shared = ["poster.menu.favorite|Favorite", "listMenu|Add to List",
                                 "poster.menu.seriesRead|Mark Series as Read",
                                 "poster.menu.seriesUnread|Mark Series as Unread",
                                 "poster.menu.download|Download"]

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testGridAndListMenusMatch() {
        launchLibrary(["-uiTestingAppearance", "dark"])
        app.buttons["poster.1"].press(forDuration: 1.5)
        expectMenu(["poster.menu.select|Select"] + Self.shared)
        snapshot("series-menu-grid-dark")
        dismissMenu()

        showList()
        app.buttons["poster.1"].press(forDuration: 1.5)
        expectMenu(["poster.menu.select|Select"] + Self.shared)
        snapshot("series-menu-list-dark")
    }

    func testHomePosterMenu() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingAppearance", "light"]
        app.launch()
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(slow: 15), "No Home rows")
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 10), "No poster on Home")
        poster.press(forDuration: 1.5)
        expectMenu(Self.shared)
        snapshot("series-menu-home-light")
    }

    func testDownloadSubmenu() {
        launchLibrary(["-uiTestingAppearance", "light"])
        app.buttons["poster.1"].press(forDuration: 1.5)
        let download = item("poster.menu.download|Download")
        XCTAssertTrue(download.waitForExistence(slow: 5), "No Download:\n\(app.debugDescription)")
        download.tap()
        // A submenu's items drop their identifiers: by name.
        for name in ["Next 5 Unread", "Next 10 Unread", "Unread Chapters", "All Chapters"] {
            XCTAssertTrue(app.buttons[name].waitForExistence(slow: 5), "No \(name):\n\(app.debugDescription)")
            XCTAssertTrue(app.buttons[name].isEnabled, "\(name) is greyed")
        }
        let delete = app.buttons["Delete Downloads"]
        XCTAssertTrue(delete.exists, "No Delete Downloads")
        XCTAssertFalse(delete.isEnabled, "Delete Downloads is on with nothing downloaded")
        snapshot("series-menu-download-light")
    }

    func testMarkSeriesReadOffersUndo() {
        launchLibrary()
        app.buttons["poster.1"].press(forDuration: 1.5)
        let read = item("poster.menu.seriesRead|Mark Series as Read")
        XCTAssertTrue(read.waitForExistence(slow: 5), "No Mark Series as Read")
        read.tap()
        // At once, no question; the Undo notice shows.
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1), "Mark Series as Read asked first")
        let undo = app.buttons["undo.button"]
        XCTAssertTrue(undo.waitForExistence(slow: 10), "No Undo notice:\n\(app.debugDescription)")
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5), "Undo didn't close the notice")
    }

    /// A series finished without its page ever opening joins Home's Up to
    /// Date row.
    func testAFinishedSeriesIsUpToDateWithoutItsPage() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(slow: 15), "No Home rows")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch.press(forDuration: 1.5)
        let read = item("poster.menu.seriesRead|Mark Series as Read")
        XCTAssertTrue(read.waitForExistence(slow: 5), "No Mark Series as Read")
        read.tap()
        XCTAssertTrue(app.buttons["undo.button"].waitForExistence(slow: 10), "No Undo notice:\n\(app.debugDescription)")
        // The last row by default, built once it's near the screen.
        let shelf = app.staticTexts["shelf.caughtUp"]
        for _ in 0..<8 where !shelf.exists {
            app.swipeUp()
            sleep(1)
        }
        XCTAssertTrue(shelf.exists, "No Up to Date row:\n\(app.debugDescription)")
    }

    /// Home's Pick Up Again row (series 6 and 7) has its own Remove, before
    /// the shared items; other rows' menus don't. Undo puts the poster back.
    func testRemoveFromPickUpAgain() {
        let remove = "poster.menu.removeFromPickUpAgain|Remove from Pick Up Again"
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoPickUpAgain", "-uiTestingAppearance", "dark"]
        app.launch()
        let row = app.descendants(matching: .any).matching(identifier: "shelfRow.pickUpAgain").firstMatch
        XCTAssertTrue(row.waitForExistence(slow: 15), "No Pick Up Again row:\n\(app.debugDescription)")
        let poster = row.buttons["poster.6"]
        poster.press(forDuration: 1.5)
        expectMenu([remove] + Self.shared)
        snapshot("series-menu-pick-up-again-dark")
        item(remove).tap()
        let undo = app.buttons["undo.button"]
        XCTAssertTrue(undo.waitForExistence(slow: 10), "No Undo notice:\n\(app.debugDescription)")
        XCTAssertFalse(poster.exists, "The removed series is still in the row")
        XCTAssertTrue(row.buttons["poster.7"].exists, "The other series left too")
        snapshot("series-menu-pick-up-again-undo-dark")
        undo.tap()
        XCTAssertTrue(poster.waitForExistence(timeout: 5), "Undo didn't put the series back")

        let updated = app.descendants(matching: .any).matching(identifier: "shelfRow.recentlyUpdated").firstMatch
        updated.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch.press(forDuration: 1.5)
        expectMenu(Self.shared)
        XCTAssertFalse(item(remove).exists, "Another row offers Remove from Pick Up Again")
    }

    // MARK: Helpers

    /// A menu item by identifier or, where iOS drops it, by name.
    private func item(_ idAndName: String) -> XCUIElement {
        let parts = idAndName.split(separator: "|").map(String.init)
        return app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", parts[0], parts[1])).firstMatch
    }

    /// Every item is there, top to bottom in this order.
    private func expectMenu(_ items: [String], file: StaticString = #filePath, line: UInt = #line) {
        var lastY = -CGFloat.greatestFiniteMagnitude
        for entry in items {
            let element = item(entry)
            XCTAssertTrue(element.waitForExistence(slow: 5), "No \(entry) in the menu:\n\(app.debugDescription)",
                          file: file, line: line)
            let y = element.frame.minY
            XCTAssertGreaterThan(y, lastY, "\(entry) is out of order", file: file, line: line)
            lastY = y
        }
    }

    private func dismissMenu() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(item("poster.menu.favorite|Favorite").waitForNonExistence(timeout: 5), "The menu stayed open")
    }

    private func launchLibrary(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "library"] + extra
        app.launch()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 15), "No server list:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(slow: 10), "No posters:\n\(app.debugDescription)")
        sleep(1)
    }

    /// Display → List in Filter & Display (as BrowseBarUITests does).
    private func showList() {
        let options = app.buttons["library.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10))
        options.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Filter & Display didn't open")
        tabs.buttons["Display"].tap()
        let layout = app.segmentedControls["libraryOptions.layout"]
        XCTAssertTrue(layout.waitForExistence(slow: 5), "No Layout picker")
        layout.buttons["List"].tap()
        // Closes the sheet with a tap above it.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(tabs.waitForNonExistence(timeout: 5), "Filter & Display didn't close")
        XCTAssertTrue(app.descendants(matching: .any)["series.list"].waitForExistence(slow: 5), "No list")
        sleep(1)
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
