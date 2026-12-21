import XCTest

/// iPhone and iPad: Settings > Lists (docs/COLLECTION.md). Picking a
/// default sort applies at once, Order shows only for a sort with a
/// direction (not Random), and Start Reading Skips Finished Series is on
/// unless turned off. Screenshots in Light and Dark for the look check.
final class ListsSettingsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ appearance: String) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "settings", "-uiTestingAppearance", appearance]
        app.launch()
        XCTAssertTrue(element("settings.readerDefaults").waitForExistence(slow: 15),
                      "Settings never showed:\n\(app.debugDescription)")
        // Lists has its own page under Settings (#655).
        show("settings.lists").tap()
        XCTAssertTrue(element("settings.lists.sort").waitForExistence(slow: 10), "The Lists page didn't open")
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Scrolls Settings until `id` is on screen with room below it.
    private func show(_ id: String) -> XCUIElement {
        let row = element(id)
        var swipes = 0
        while !(row.exists && row.isHittable), swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "No \(id) in Settings:\n\(app.debugDescription)")
        return row
    }

    func testListsSettingsInLightAndDark() {
        for appearance in ["light", "dark"] {
            launch(appearance)
            let offers = show("settings.lists.offersFavorites")
            XCTAssertEqual(offers.value as? String, "1", "Ask to Add to Favorites is on by default")
            XCTAssertTrue(element("settings.lists.skipsFinished").exists)
            shot("settings-lists-\(appearance)")
        }
    }

    func testPickingADefaultSort() {
        launch("light")
        let toggle = show("settings.lists.skipsFinished")
        XCTAssertEqual(toggle.value as? String, "1", "Start Reading skips finished series by default")

        element("settings.lists.sort").tap()
        let random = app.buttons["Random"].firstMatch
        XCTAssertTrue(random.waitForExistence(slow: 5), "No Random in the Sort menu:\n\(app.debugDescription)")
        random.tap()
        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: element("settings.lists.order"))], timeout: 5 * ciSlow)

        element("settings.lists.sort").tap()
        let title = app.buttons["Title"].firstMatch
        XCTAssertTrue(title.waitForExistence(slow: 5))
        title.tap()
        XCTAssertTrue(element("settings.lists.order").waitForExistence(slow: 5), "Title has an order")
        XCTAssertEqual(element("settings.lists.order").value as? String, "A to Z")

        let skips = show("settings.lists.skipsFinished")
        skips.switches.firstMatch.exists ? skips.switches.firstMatch.tap() : skips.tap()
        let off = NSPredicate(format: "value == '0'")
        wait(for: [expectation(for: off, evaluatedWith: element("settings.lists.skipsFinished"))], timeout: 5 * ciSlow)
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
