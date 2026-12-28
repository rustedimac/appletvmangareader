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

    /// Every button in the top bar names what it does. A menu with a drawn
    /// label (Collection's section button) is a named button with the
    /// system's own unnamed one inside it, which VoiceOver never reaches: the
    /// audit in `testOtherTabsHaveNoEmptyBarButton` checks that.
    private func assertBarButtonsLabelled(_ tab: String, in app: XCUIApplication) {
        let buttons = app.navigationBars.buttons.allElementsBoundByIndex.filter { $0.exists }
        let named = buttons.filter { !$0.label.isEmpty || !$0.identifier.isEmpty }
        for button in buttons where !named.contains(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(button.frame) }) {
            XCTFail("\(tab): unlabelled bar button at \(button.frame):\n\(app.debugDescription)")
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

    func testOtherTabsHaveNoEmptyBarButton() throws {
        let app = launch()
        for tab in ["Home", "Collection", "Settings"] {
            open(tab, in: app)
            assertBarButtonsLabelled(tab, in: app)
            // Apple's audit sees what VoiceOver does. Only the bar counts here.
            guard app.navigationBars.firstMatch.exists else { continue }
            let bar = app.navigationBars.firstMatch.frame
            try app.performAccessibilityAudit(for: .sufficientElementDescription) { issue in
                guard let element = issue.element else { return true }
                return !bar.intersects(element.frame)
            }
        }
    }
}
