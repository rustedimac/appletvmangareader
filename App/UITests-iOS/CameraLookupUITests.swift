import XCTest

/// Camera Look Up (docs/LOOKUP.md "Camera Look Up"): Collection > Word List's
/// Look Up a Photo button opens the camera screen; a tap on Japanese text
/// in the photo opens the Look Up panel. The simulator has no camera, so
/// `-cameraLookUpSample` puts the demo reader's code-drawn Japanese page in
/// place of a photo, and the fixture dictionary stands in, as in `LookupUITests`.
final class CameraLookupUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let fixture: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path
    private static let scanTimeout: TimeInterval = 40

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingTab", "wordList", "-lookupDictionaryFixture", Self.fixture] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openCamera() {
        let button = app.buttons["collection.cameraLookUp"]
        XCTAssertTrue(button.waitForExistence(slow: 15), "No Look Up a Photo:\n\(app.debugDescription)")
        button.tap()
        XCTAssertTrue(app.buttons["cameraLookup.close"].waitForExistence(slow: 5), "No camera screen:\n\(app.debugDescription)")
    }

    /// 猫が魚を食べている on the sample page (`DemoJapanesePage`, page 1).
    private func horizontalText(_ photo: XCUIElement) -> XCUICoordinate {
        let frame = photo.frame
        let aspect = frame.height > 0 ? frame.width / frame.height : 0.67
        let cell = 0.062 * 1.25, padding = 0.062 * 0.7
        return photo.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62 + (cell / 2 + padding) * aspect))
    }

    /// A tap on the photo's text opens the panel on that sentence.
    func testTapOnTextInThePhotoOpensLookUp() {
        launch(["-cameraLookUpSample"])
        openCamera()
        let photo = element("cameraLookup.photo")
        XCTAssertTrue(photo.waitForExistence(slow: 5), "No photo:\n\(app.debugDescription)")
        XCTAssertTrue(element("cameraLookup.note").exists, "No hint under the photo")
        attach("Camera Look Up photo")
        let deadline = Date().addingTimeInterval(Self.scanTimeout * ciSlow)
        while Date() < deadline, !element("lookup.panel").exists {
            horizontalText(photo).tap()
            _ = element("lookup.panel").waitForExistence(slow: 5)
        }
        XCTAssertTrue(element("lookup.panel").exists, "Look Up didn't open:\n\(app.debugDescription)")
        XCTAssertTrue(element("lookup.card.word").waitForExistence(slow: 5), "No word card:\n\(app.debugDescription)")
        XCTAssertFalse(element("cameraLookup.note").exists, "The hint stayed over the panel")
        XCTAssertFalse(app.buttons["cameraLookup.newPhoto"].exists, "New Photo stayed over the panel")
        attach("Camera Look Up panel")
    }

    /// Without a photo: what it is, and Choose Photo. Close goes back.
    func testStartScreenOffersChoosePhoto() {
        launch()
        openCamera()
        XCTAssertTrue(app.buttons["cameraLookup.choosePhoto"].waitForExistence(slow: 5), "No Choose Photo:\n\(app.debugDescription)")
        attach("Camera Look Up start")
        app.buttons["cameraLookup.close"].tap()
        XCTAssertTrue(app.buttons["cameraLookup.close"].waitForNonExistence(timeout: 5 * ciSlow), "The camera screen stayed")
    }

    /// Locked by the feature gate: no button.
    func testLockedGateHidesTheButton() {
        launch(["-featureGate", "locked"])
        XCTAssertTrue(app.staticTexts["No saved words yet"].waitForExistence(slow: 15), "No Word List:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["collection.cameraLookUp"].exists, "Look Up a Photo shows while locked")
    }

    /// The Undo notice doesn't run over the button.
    func testButtonMakesRoomForTheUndoNotice() {
        launch(["-demoServers", "-demoWords"])
        let word = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|'")).firstMatch
        XCTAssertTrue(word.waitForExistence(slow: 15), "No word:\n\(app.debugDescription)")
        word.press(forDuration: 1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Status'")).firstMatch.tap()
        app.buttons["Known"].firstMatch.tap()
        let notice = element("undo.bar")
        XCTAssertTrue(notice.waitForExistence(slow: 5), "No Undo notice:\n\(app.debugDescription)")
        sleep(1) // Both have settled.
        attach("Word List undo")
        XCTAssertFalse(app.buttons["collection.cameraLookUp"].frame.intersects(notice.frame), "The notice covers the button")
    }
}
