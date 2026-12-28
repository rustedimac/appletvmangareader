import XCTest

/// Komga flows against `MockKomgaTransport` (launch flag `-mockKomga`), so
/// the real `KomgaClient` runs without a server.
final class KomgaUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(tab: String? = nil, look: String = "light") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-mockKomga", "-uiTestingAppearance", look]
            + (tab.map { ["-uiTestingTab", $0] } ?? [])
        app.launch()
        return app
    }

    func testHomeShowsKomgaRowsAndOpensASeries() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(timeout: 20))

        // The same series can sit in several rows, so open whichever poster
        // takes focus first and check that series.
        let id = openFocusedPoster(app)
        let expected: [String: (String, [String])] = [
            "s-lantern": ("Lantern Courier", ["b-lantern-1", "b-lantern-2"]),
            "s-paper": ("Paper Moon Post", ["b-paper-1"]),
            "s-harbor": ("Harbor Lights", ["b-harbor-1"]),
        ]
        let (name, books) = try XCTUnwrap(expected[id], "unexpected poster \(id)")
        XCTAssertEqual(app.element("series.title").label, name)
        for book in books {
            XCTAssertTrue(app.element("chapter.\(book)").waitForExistence(timeout: 10), book)
        }
    }

    func testConnectionTestSignsIn() {
        let app = launch(tab: "settings")
        let row = app.element("settings.server.Test Komga")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        select(row)

        // Signed in with an API key: only that field, no email and password.
        XCTAssertTrue(app.element("serverEditor.apiKey").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("serverEditor.komgaMethod").exists)
        XCTAssertFalse(app.element("serverEditor.username").exists, "email field hidden")
        XCTAssertFalse(app.element("serverEditor.password").exists)
        XCTAssertTrue(app.element("serverEditor.save").isEnabled)

        XCTAssertTrue(focus(app.element("serverEditor.test"), maxPresses: 22))
        XCUIRemote.shared.press(.select)
        let signedIn = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Signed in to Komga'")).firstMatch
        XCTAssertTrue(signedIn.waitForExistence(timeout: 10))
        // Editing a server lists its libraries to import.
        XCTAssertTrue(app.element("categories.item.lib-manga").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("categories.item.lib-comics").exists)
    }

    func testAddServerOffersKomga() {
        for look in ["light", "dark"] {
            let app = launch(tab: "settings", look: look)
            select(app.element("settings.addServer"))
            let komga = app.buttons["Komga"]
            XCTAssertTrue(komga.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Kavita"].exists)
            XCTAssertTrue(app.buttons["Stump"].exists)
            XCTAssertTrue(app.buttons["Suwayomi"].exists)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "add-server-\(look)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
