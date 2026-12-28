import XCTest

/// Home and Library's Look (job 5): Home with Continue Reading as posters
/// and as a card, the server list, a server's grid and the Filter & Display
/// sheet, in Light and Dark, both orientations, for the look check on
/// iPhone and iPads (screenshots.yml).
final class HomeLibraryLookUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ appearance: String, _ extra: [String] = []) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoContinueReading", "-demoProgress",
                               "-uiTestingAppearance", appearance] + extra
        app.launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
    }

    private func snapshot(_ name: String) {
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func shoot(_ orientation: UIDeviceOrientation, _ name: String) {
        XCUIDevice.shared.orientation = orientation
        defer { XCUIDevice.shared.orientation = .portrait }
        for appearance in ["light", "dark"] {
            launch(appearance, ["-continueReadingStyle", "card"])
            snapshot("home-\(name)-\(appearance)-card")
            launch(appearance)
            snapshot("home-\(name)-\(appearance)-posters")
            tab("Library").tap()
            let server = app.buttons["library.server.Demo Kavita"]
            XCTAssertTrue(server.waitForExistence(slow: 10), "No server list")
            snapshot("library-\(name)-\(appearance)-servers")
            server.tap()
            XCTAssertTrue(app.buttons["category.all"].waitForExistence(slow: 10), "Library didn't open")
            snapshot("library-\(name)-\(appearance)-grid")
            app.buttons["library.sort.menu"].tap()
            XCTAssertTrue(app.buttons["library.sort.random"].waitForExistence(slow: 5), "The sort panel didn't open")
            app.buttons["library.sort.authorAscending"].tap()
            snapshot("library-\(name)-\(appearance)-sort")
            app.closePopover(app.buttons["library.sort.random"])
            let options = app.buttons["library.options"]
            XCTAssertTrue(options.waitForExistence(slow: 10))
            options.tap()
            let tabs = app.segmentedControls["libraryOptions.tabs"]
            XCTAssertTrue(tabs.waitForExistence(slow: 5), "Filter & Display didn't open")
            for sheetTab in ["Filter", "Display"] {
                tabs.buttons[sheetTab].tap()
                snapshot("library-\(name)-\(appearance)-sheet-\(sheetTab.lowercased())")
            }
        }
    }

    func testHomeAndLibraryPortrait() { shoot(.portrait, "portrait") }

    func testHomeAndLibraryLandscape() { shoot(.landscapeLeft, "landscape") }
}
