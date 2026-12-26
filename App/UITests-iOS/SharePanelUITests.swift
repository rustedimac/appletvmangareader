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

    /// The sentence's long-press menu (Copy Sentence, Share Text).
    private func openSentenceMenu() {
        let sentence = element("lookup.sentence")
        XCTAssertTrue(sentence.waitForExistence(slow: 5), "No sentence:\n\(app.debugDescription)")
        sentence.press(forDuration: 1.2)
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Share Panel opens the crop screen around the bubble; Share opens the
    /// system share sheet with the card; Cancel goes back to the panel,
    /// which stays open.
    func testSharePanelCropsAroundTheBubbleAndShares() {
        launch()
        openPanel()
        attach("Look Up panel with Share Panel")
        let sharePanel = app.buttons["lookup.share.panel"]
        XCTAssertTrue(sharePanel.waitForExistence(slow: 5), "No Share Panel button:\n\(app.debugDescription)")
        XCTAssertEqual(sharePanel.frame.height, app.buttons["lookup.savePhrase"].frame.height, accuracy: 1,
                       "Share Panel isn't the height of Save Phrase")
        sharePanel.tap()

        let crop = element("sharePanel.crop")
        XCTAssertTrue(crop.waitForExistence(slow: 5), "Crop screen didn't open:\n\(app.debugDescription)")
        attach("Share Panel crop")
        let window = app.windows.firstMatch.frame
        // A frame around the bubble, not the whole page, and inside the screen.
        XCTAssertGreaterThan(crop.frame.width, 44)
        XCTAssertLessThan(crop.frame.width, window.width)
        XCTAssertTrue(window.contains(crop.frame), "Crop \(crop.frame) runs off the screen \(window)")
        XCTAssertTrue(element("sharePanel.sentence").exists, "No Sentence option:\n\(app.debugDescription)")

        // Moving the frame keeps it on screen.
        crop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: crop.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.1)))
        XCTAssertTrue(window.contains(element("sharePanel.crop").frame), "A moved crop ran off the screen")
        element("sharePanel.word").tap()
        attach("Share Panel crop moved, Word on")

        app.buttons["sharePanel.share"].tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let shown = sheet.waitForExistence(slow: 10) || app.navigationBars["UIActivityContentView"].waitForExistence(slow: 2)
        XCTAssertTrue(shown || app.buttons["Copy"].exists, "Share didn't open the share sheet:\n\(app.debugDescription)")
        sleep(1)
        dismissShareSheet()

        let cancel = app.buttons["sharePanel.cancel"]
        XCTAssertTrue(cancel.waitForExistence(slow: 5), "Back on the crop screen:\n\(app.debugDescription)")
        cancel.tap()
        XCTAssertTrue(element("sharePanel.crop").waitForNonExistence(timeout: 5 * ciSlow), "Cancel didn't close the crop screen")
        XCTAssertTrue(element("lookup.panel").exists, "The Look Up panel closed with the crop screen")
    }

    /// Share Text is in the sentence's long-press menu, beside Copy Sentence.
    /// With the feature gate locked (`-featureGate locked`, a test-only switch:
    /// every build is unlocked) Share Panel's button is gone and that menu
    /// says so in one quiet line; Share Text stays.
    func testLockedGateShowsOneQuietLine() {
        launch(["-featureGate", "locked"])
        openPanel()
        XCTAssertFalse(app.buttons["lookup.share.panel"].exists, "Share Panel offered while locked")
        openSentenceMenu()
        XCTAssertTrue(app.buttons["lookup.share.text"].waitForExistence(slow: 5), "No Share Text:\n\(app.debugDescription)")
        XCTAssertTrue(element("lookup.share.locked").exists, "No locked line:\n\(app.debugDescription)")
        attach("Sentence menu, gate locked")
    }

    /// The card itself (`-sharePanelCardPreview` shows it on screen in
    /// place of the share sheet, which screenshots can't capture): the
    /// crop, the sentence and word lines, the source and the ato。 mark.
    func testCardShowsTheCropAndText() {
        launch(["-sharePanelCardPreview"])
        openPanel()
        app.buttons["lookup.share.panel"].tap()
        XCTAssertTrue(element("sharePanel.crop").waitForExistence(slow: 10), "No crop screen:\n\(app.debugDescription)")
        element("sharePanel.word").tap()
        app.buttons["sharePanel.share"].tap()
        let card = element("sharePanel.cardPreview")
        XCTAssertTrue(card.waitForExistence(slow: 10), "No card:\n\(app.debugDescription)")
        XCTAssertGreaterThan(card.frame.width, 100)
        attach("Share card, Sentence and Word on")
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
