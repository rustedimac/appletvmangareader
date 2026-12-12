import XCTest

/// Look Up's Share Panel (LKP-25, docs/LOOKUP.md "Share Panel"): from the
/// Look Up panel's Share menu, a crop screen around the held bubble, then
/// the card in the system share sheet. Uses the demo reader's code-drawn
/// Japanese page (`-readerDemoJapanese 1`) and the fixture dictionary, as
/// `LookupUITests` does.
final class SharePanelUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let fixture: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path
    private static let scanTimeout: TimeInterval = 40
    private static let hold: TimeInterval = 1.3

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoJapanese", "1",
                               "-lookupDictionaryFixture", Self.fixture] + extra
        app.launch()
        XCTAssertTrue(element("reader.page.0").waitForExistence(slow: 15), "No first page:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// 猫が魚を食べている on the demo's first page (`LookupUITests.Text.horizontal`).
    private var horizontalText: XCUICoordinate {
        let page = element("reader.page.0")
        let frame = page.frame
        let aspect = frame.height > 0 ? frame.width / frame.height : 0.7
        let cell = 0.062 * 1.25, padding = 0.062 * 0.7
        return page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62 + (cell / 2 + padding) * aspect))
    }

    private func openPanel() {
        let deadline = Date().addingTimeInterval(Self.scanTimeout * ciSlow)
        while Date() < deadline {
            horizontalText.press(forDuration: Self.hold)
            if element("lookup.panel").waitForExistence(slow: 3) { return }
        }
        XCTFail("Look Up panel didn't open:\n\(app.debugDescription)")
    }

    private func openShareMenu() {
        let share = app.buttons["lookup.share"]
        XCTAssertTrue(share.waitForExistence(slow: 5), "No Share button in the panel:\n\(app.debugDescription)")
        share.tap()
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Share > Share Panel opens the crop screen around the bubble; Share
    /// opens the system share sheet with the card; Cancel goes back to the
    /// panel, which stays open.
    func testSharePanelCropsAroundTheBubbleAndShares() {
        launch()
        openPanel()
        openShareMenu()
        let panelItem = app.buttons["lookup.share.panel"]
        XCTAssertTrue(panelItem.waitForExistence(slow: 5), "No Share Panel in the menu:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["lookup.share.text"].exists, "No Share Text in the menu")
        panelItem.tap()

        let crop = element("sharePanel.crop")
        XCTAssertTrue(crop.waitForExistence(slow: 5), "Crop screen didn't open:\n\(app.debugDescription)")
        let window = app.windows.firstMatch.frame
        // A frame around the bubble, not the whole page, and inside the screen.
        XCTAssertGreaterThan(crop.frame.width, 44)
        XCTAssertLessThan(crop.frame.width, window.width)
        XCTAssertTrue(window.contains(crop.frame), "Crop \(crop.frame) runs off the screen \(window)")
        XCTAssertTrue(app.buttons["sharePanel.sentence"].exists, "No Sentence option")
        attach("Share Panel crop")

        // Moving the frame keeps it on screen.
        crop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: crop.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.1)))
        XCTAssertTrue(window.contains(element("sharePanel.crop").frame), "A moved crop ran off the screen")

        app.buttons["sharePanel.share"].tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let shown = sheet.waitForExistence(slow: 10) || app.navigationBars["UIActivityContentView"].waitForExistence(slow: 2)
        XCTAssertTrue(shown || app.buttons["Copy"].exists, "Share didn't open the share sheet:\n\(app.debugDescription)")
        attach("Share Panel share sheet")
        dismissShareSheet()

        let cancel = app.buttons["sharePanel.cancel"]
        XCTAssertTrue(cancel.waitForExistence(slow: 5), "Back on the crop screen:\n\(app.debugDescription)")
        cancel.tap()
        XCTAssertTrue(element("sharePanel.crop").waitForNonExistence(timeout: 5 * ciSlow), "Cancel didn't close the crop screen")
        XCTAssertTrue(element("lookup.panel").exists, "The Look Up panel closed with the crop screen")
    }

    /// With the feature gate locked (`-paidTier locked`, a test-only switch:
    /// every build is unlocked), the menu says so in one quiet line instead
    /// of offering Share Panel; Share Text stays.
    func testLockedGateShowsOneQuietLine() {
        launch(["-paidTier", "locked"])
        openPanel()
        openShareMenu()
        XCTAssertTrue(app.buttons["lookup.share.text"].waitForExistence(slow: 5), "No Share Text:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["lookup.share.panel"].exists, "Share Panel offered while locked")
        XCTAssertTrue(element("lookup.share.locked").exists, "No locked line:\n\(app.debugDescription)")
    }

    private func dismissShareSheet() {
        let header = app.buttons["header.closeButton"].firstMatch
        let close = header.waitForExistence(slow: 2) ? header : app.buttons["Close"].firstMatch
        if close.waitForExistence(slow: 2) {
            close.tap()
        } else {
            app.otherElements["ActivityListView"].firstMatch.swipeDown(velocity: .fast)
        }
        sleep(1)
    }
}
