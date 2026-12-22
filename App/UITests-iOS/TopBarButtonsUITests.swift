import XCTest

/// The tab roots' top-right buttons (John, 2026-12-01): no empty glass
/// circle; Library's opens the Servers page, Search's is the microphone.
final class TopBarButtonsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        return app
    }

    private func tabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func open(_ tab: String, in app: XCUIApplication) {
        let button = tabButton(tab, in: app)
        XCTAssertTrue(button.waitForExistence(slow: 15), "No \(tab) tab:\n\(app.debugDescription)")
        button.tap()
    }

    /// The bar's elements on one line, so the CI log keeps them.
    private func barTree(_ app: XCUIApplication) -> String {
        let bar = app.debugDescription.components(separatedBy: "NavigationBar,").last ?? ""
        return bar.prefix(3000).replacingOccurrences(of: "\n", with: " | ")
    }

    /// Every button in the top bar names what it does.
    private func assertBarButtonsLabelled(_ tab: String, in app: XCUIApplication) {
        for button in app.navigationBars.buttons.allElementsBoundByIndex where button.exists {
            XCTAssertFalse(button.label.isEmpty && button.identifier.isEmpty,
                           "\(tab): unlabelled bar button at \(button.frame): \(barTree(app))")
        }
    }

    func testLibraryServersButtonOpensServers() {
        let app = launch()
        open("Library", in: app)
        let servers = app.buttons["library.servers"]
        XCTAssertTrue(servers.waitForExistence(slow: 5), "No servers button:\n\(app.debugDescription)")
        XCTAssertTrue(servers.isHittable)
        XCTAssertEqual(servers.label, "Add or Remove Servers")
        assertBarButtonsLabelled("Library", in: app)
        servers.tap()
        XCTAssertTrue(app.buttons["settings.addServer"].waitForExistence(slow: 5),
                      "Servers page has no Add Server:\n\(app.debugDescription)")
    }

    func testSearchHasMicrophone() {
        let app = launch()
        open("Search", in: app)
        let mic = app.buttons["search.voice"]
        XCTAssertTrue(mic.waitForExistence(slow: 5), "No microphone button:\n\(app.debugDescription)")
        XCTAssertTrue(mic.isHittable)
        XCTAssertEqual(mic.label, "Search by Voice")
        assertBarButtonsLabelled("Search", in: app)
    }

    func testOtherTabsHaveNoEmptyBarButton() {
        let app = launch()
        for tab in ["Home", "Collection", "Settings"] {
            open(tab, in: app)
            assertBarButtonsLabelled(tab, in: app)
        }
    }
}
