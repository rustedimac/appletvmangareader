import XCTest

/// The blind button PIN: a parental PIN made of remote presses, entered
/// with nothing on screen to follow (docs/PIN_AND_AGE_GATING.md, "Button
/// PIN"). The "buttonPIN" seed has the parental PIN Up, Left, Down, Right,
/// center, center; Me asks for it on open and Kid doesn't.
final class BlindPINUITests: XCTestCase {
    let remote = XCUIRemote.shared
    static let right: [XCUIRemote.Button] = [.up, .left, .down, .right, .select, .select]
    static let wrong: [XCUIRemote.Button] = [.up, .up, .up, .up, .up, .up]

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + args
        app.launch()
        return app
    }

    /// Waits for the blind screen to have the remote, so no press is lost.
    private func waitForBlindEntry(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.element("pin.blind.hint").waitForExistence(timeout: 10), "not the blind entry screen",
                      file: file, line: line)
        XCTAssertTrue(waitUntil(app.element("pin.blind.input"), "value == 'focused'"),
                      "the blind entry screen doesn't have the remote", file: file, line: line)
    }

    private func press(_ buttons: [XCUIRemote.Button]) {
        for button in buttons {
            remote.press(button)
            usleep(300_000)
        }
    }

    private func dots(_ app: XCUIApplication) -> String? {
        app.element("pin.dots").value as? String
    }

    /// The seeded button PIN opens a profile; a wrong sequence doesn't. The
    /// screen has no keypad, and presses fill dots without moving focus.
    func testButtonPINOpensProfile() {
        let app = launch(["-uiTestingSeed", "buttonPIN", "-uiTestingTab", "settings"])
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 10))
        select(app.element("profilePicker.Me"), .left)
        waitForBlindEntry(app)
        XCTAssertEqual(app.element("pin.title").label, "Enter the Parental PIN")
        XCTAssertFalse(app.element("pin.key.1").exists, "the number pad shows for a button PIN")
        XCTAssertFalse(app.element("pin.delete").exists)
        XCTAssertEqual(dots(app), "0")

        // Every button fills one dot and focus stays on the entry screen.
        press([.up, .left, .right])
        XCTAssertEqual(dots(app), "3")
        XCTAssertEqual(app.element("pin.blind.input").value as? String, "focused", "a press moved focus")
        XCTAssertFalse(app.tabBars.buttons["Settings"].exists)

        // Play/Pause starts over.
        remote.press(.playPause)
        XCTAssertTrue(waitUntil(app.element("pin.dots"), "value == '0'"), "Play/Pause didn't start over")

        press(Self.wrong)
        XCTAssertTrue(waitUntil(app.element("pin.message"), "label BEGINSWITH 'Wrong PIN'"), "a wrong sequence wasn't rejected")
        XCTAssertEqual(dots(app), "0")
        XCTAssertFalse(app.tabBars.buttons["Settings"].exists)

        press(Self.right)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "the right sequence didn't open the profile")
        XCTAssertTrue(app.staticTexts["Me"].waitForExistence(timeout: 5))
    }

    /// Settings gates use the same blind entry, and Menu leaves it.
    func testSettingsGateUsesBlindEntryAndMenuCancels() {
        let app = launch(["-uiTestingSeed", "buttonPIN", "-uiTestingTab", "settings"])
        select(app.element("profilePicker.Kid"), .right)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "Kid should open without a PIN")

        select(app.element("settings.content"))
        waitForBlindEntry(app)
        press([.down, .down])
        XCTAssertEqual(dots(app), "2")
        remote.press(.menu)
        let row = app.element("settings.content")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Menu didn't leave the entry screen")
        XCTAssertFalse(app.element("content.changePIN").exists)

        select(row)
        waitForBlindEntry(app)
        XCTAssertEqual(dots(app), "0", "a cancelled entry was kept")
        press(Self.right)
        XCTAssertTrue(app.element("content.changePIN").waitForExistence(timeout: 10), "the button PIN didn't open Content & PIN")
    }

    /// Setting a PIN offers Remote Buttons next to the number pad (the
    /// default), with a length; the chosen sequence is asked for after.
    func testSetButtonPIN() {
        let app = launch(["-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        select(app.element("content.setPIN"))

        let type = app.element("pinSetup.type")
        XCTAssertTrue(type.waitForExistence(timeout: 10))
        XCTAssertEqual(type.value as? String, "Number Pad", "the number pad is the default")
        XCTAssertFalse(app.element("pinSetup.length").exists)
        select(type, .up)
        select(app.element("settingsPicker.option.Remote Buttons"))
        XCTAssertTrue(waitUntil(type, "value == 'Remote Buttons'"))
        let length = app.element("pinSetup.length")
        XCTAssertTrue(length.waitForExistence(timeout: 5))
        XCTAssertEqual(length.value as? String, "6 Presses")
        XCTAssertTrue(waitUntil(app.element("pinSetup.explanation"), "label CONTAINS '15,625'"))

        select(app.element("pinSetup.continue"))
        waitForBlindEntry(app)
        XCTAssertEqual(app.element("pin.title").label, "Choose a Parental PIN")
        press(Self.right)
        XCTAssertTrue(waitUntil(app.element("pin.title"), "label == 'Enter it again'"))
        waitForBlindEntry(app)
        press(Self.right)
        XCTAssertTrue(app.element("content.changePIN").waitForExistence(timeout: 10), "the button PIN wasn't saved")

        // The next visit asks for it on the blind screen.
        remote.press(.menu)
        let row = app.element("settings.content")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        select(row)
        waitForBlindEntry(app)
        press(Self.wrong)
        XCTAssertTrue(waitUntil(app.element("pin.message"), "label BEGINSWITH 'Wrong PIN'"))
        press(Self.right)
        XCTAssertTrue(app.element("content.changePIN").waitForExistence(timeout: 10))
    }
}
