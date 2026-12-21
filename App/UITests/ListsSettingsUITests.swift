import XCTest

/// Apple TV: Settings > Lists (docs/COLLECTION.md), the default sort and
/// Start Reading's default for lists that don't pick their own, and Ask to
/// Add to Favorites.
/// Screenshots in Light and Dark for the look check.
final class ListsSettingsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    func testListsSettingsInLightAndDark() {
        for appearance in ["light", "dark"] {
            app?.terminate()
            app = XCUIApplication.launched(tab: "settings", extra: ["-demoServers", "-uiTestingAppearance", appearance])
            XCTAssertTrue(app.element("settings.readerDefaults").waitForExistence(timeout: 15),
                          "Settings never showed:\n\(app.debugDescription)")
            // The section is below the first screen and its rows are built
            // as they scroll in: move down until the Sort row has focus.
            let sort = app.element("settings.lists.sort")
            var presses = 0
            while !(sort.exists && isFocused(sort)), presses < 40 {
                XCUIRemote.shared.press(.down)
                Thread.sleep(forTimeInterval: 0.3)
                presses += 1
            }
            XCTAssertTrue(sort.exists && isFocused(sort), "No Lists section in Settings:\n\(app.debugDescription)")
            XCTAssertTrue(app.element("settings.lists.order").exists, "Added to List has an order")
            XCTAssertTrue(app.element("settings.lists.skipsFinished").exists)
            focus(app.element("settings.lists.offersFavorites"), .down)
            shot("settings-lists-\(appearance)")
        }
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
