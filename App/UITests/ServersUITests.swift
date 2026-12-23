import XCTest

final class ServersUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testEmptySettingsOffersAddServer() {
        let app = XCUIApplication.launched(tab: "settings")
        XCTAssertTrue(app.element("settings.addServer").waitForExistence(timeout: 10))
        select(app.element("settings.addServer"))
        XCTAssertTrue(app.element("serverEditor.address").waitForExistence(timeout: 5))
        // Kavita signs in with a username and password by default.
        XCTAssertTrue(app.element("serverEditor.kavitaMethod").exists)
        XCTAssertTrue(app.element("serverEditor.username").exists)
        XCTAssertTrue(app.element("serverEditor.password").exists)
        // Nothing typed yet, so it can't be saved or tested.
        XCTAssertFalse(app.element("serverEditor.save").isEnabled)
        XCTAssertFalse(app.element("serverEditor.test").isEnabled)
    }

    /// The Kavita "Sign In With" row opens its choices (it used to open a
    /// blank page on Apple TV) and switching swaps the login fields.
    func testKavitaSignInChoicesOpenAndSwitch() {
        let app = XCUIApplication.launched(tab: "settings")
        XCTAssertTrue(app.element("settings.addServer").waitForExistence(timeout: 10))
        select(app.element("settings.addServer"))
        let method = app.element("serverEditor.kavitaMethod")
        XCTAssertTrue(method.waitForExistence(timeout: 5))
        XCTAssertEqual(method.value as? String, "Username & Password")
        select(method)

        let apiKey = app.element("settingsPicker.option.API Key")
        XCTAssertTrue(apiKey.waitForExistence(timeout: 5), "the choices page isn't blank")
        XCTAssertTrue(app.element("settingsPicker.option.Username & Password").exists)
        select(apiKey)

        XCTAssertTrue(app.element("serverEditor.apiKey").waitForExistence(timeout: 5))
        XCTAssertFalse(app.element("serverEditor.username").exists)
        XCTAssertEqual(app.element("serverEditor.kavitaMethod").value as? String, "API Key")
    }

    /// Picking another server type empties what was typed for the old one,
    /// but a prefilled form (standing in for a paste) keeps its fields on load.
    func testChangingServerTypeClearsTheForm() {
        let address = "http://kavita.test:5000"
        let app = XCUIApplication.launched(tab: "settings", extra: ["-serverEditorPrefill", "kavita|\(address)|fake-key"])
        XCTAssertTrue(app.element("settings.addServer").waitForExistence(timeout: 10))
        select(app.element("settings.addServer"))
        let field = app.element("serverEditor.address")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, address, "the prefill survives the first load")
        XCTAssertTrue(app.element("serverEditor.save").isEnabled)

        // The type segments sit in one row: up reaches the row (further up
        // is the tab bar), then right walks Kavita → Komga → Suwayomi.
        XCTAssertTrue(focus(app.buttons["Kavita"], .up, maxPresses: 6))
        let suwayomi = app.buttons["Suwayomi"]
        XCTAssertTrue(focus(suwayomi, .right, maxPresses: 4))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(app.element("serverEditor.kavitaMethod"), "exists == false"), "still on Kavita")
        XCTAssertNotEqual(app.element("serverEditor.address").value as? String, address, "address kept")
        XCTAssertFalse(app.element("serverEditor.apiKey").exists)
        XCTAssertFalse(app.element("serverEditor.save").isEnabled, "nothing typed for Suwayomi yet")
    }

    /// A pasted full OPDS URL stays as typed in the field (it used to be cut
    /// to the host on every change) and is enough to test and save.
    func testPastedOPDSURLIsKeptAndAccepted() {
        let opds = "http://kavita.test:5000/api/opds/fake-key-0000"
        let app = XCUIApplication.launched(tab: "settings", extra: ["-serverEditorPrefill", "kavita|\(opds)"])
        XCTAssertTrue(app.element("settings.addServer").waitForExistence(timeout: 10))
        select(app.element("settings.addServer"))
        let address = app.element("serverEditor.address")
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertEqual(address.value as? String, opds)
        XCTAssertTrue(app.element("serverEditor.save").isEnabled)
        XCTAssertTrue(app.element("serverEditor.test").isEnabled)
        let help = app.element("serverEditor.addressHelp")
        XCTAssertTrue(help.exists)
        XCTAssertTrue(help.label.contains("for example http://kavita.local:5000"), help.label)
    }

    func testEditAndRemoveSeededServer() {
        let app = XCUIApplication.launched(seed: "servers", tab: "settings")
        let kavita = app.element("settings.server.Test Kavita")
        XCTAssertTrue(kavita.waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("settings.server.Test Suwayomi").exists)

        select(app.element("settings.server.Test Suwayomi"))
        XCTAssertTrue(app.element("serverEditor.username").waitForExistence(timeout: 5))
        // One progress per Suwayomi server: one profile owns it (a picker).
        XCTAssertTrue(app.element("serverEditor.syncOwner").exists)
        XCTAssertFalse(app.element("serverEditor.sync").exists)
        XCTAssertTrue(app.element("serverEditor.save").isEnabled)
        XCTAssertTrue(focus(app.element("serverEditor.remove"), maxPresses: 22))
        XCUIRemote.shared.press(.select)
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'highlights, drawings, tracker links'")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), "Remove Server doesn't say what goes with it")
        select(app.element("serverEditor.confirmRemove"), .right)

        XCTAssertTrue(app.element("settings.server.Test Kavita").waitForExistence(timeout: 5))
        XCTAssertFalse(app.element("settings.server.Test Suwayomi").exists)
    }

    /// Add Server asks who can use the server, All Users first.
    func testAddServerAsksWhoCanUseIt() {
        let app = XCUIApplication.launched(tab: "settings", extra: ["-serverEditorPrefill", "kavita|http://kavita.test:5000|fake-key"])
        XCTAssertTrue(app.element("settings.addServer").waitForExistence(timeout: 10))
        select(app.element("settings.addServer"))
        let scope = app.element("serverEditor.scope")
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        XCTAssertEqual(scope.value as? String, "All Users")
        XCTAssertFalse(app.element("serverEditor.turnedOn").exists, "a new server is on")
        XCTAssertTrue(focus(scope, maxPresses: 22))
        XCUIRemote.shared.press(.select)
        let onlyMe = app.element("settingsPicker.option.Only Me")
        XCTAssertTrue(onlyMe.waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("settingsPicker.option.All Users").exists)
        select(onlyMe)
        XCTAssertTrue(waitUntil(app.element("serverEditor.scope"), "value == 'Only Me'"))
    }

    /// A server for one profile says so in Settings and in its editor; a
    /// server that profile turned off is still listed there, marked.
    func testServerForOneProfileShowsItsBadge() {
        let app = XCUIApplication.launched(seed: "onlyMe", tab: "settings")
        XCTAssertTrue(app.element("settings.server.Test Kavita").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("serverScope.Test Kavita").exists)
        XCTAssertTrue(app.element("settings.server.Test Suwayomi").exists, "turned off, still in Settings")
        XCTAssertFalse(app.element("serverScope.Test Suwayomi").exists)

        select(app.element("settings.server.Test Kavita"))
        let scope = app.element("serverEditor.scope")
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        XCTAssertEqual(scope.value as? String, "Only Me")
        XCTAssertTrue(app.element("serverEditor.turnedOn").exists)
    }

    func testReaderDefaultsOpens() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.readerDefaults"))
        XCTAssertTrue(app.element("readerDefaults.manga").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("readerDefaults.reset").exists)
    }
}
