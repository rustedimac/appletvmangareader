import XCTest

/// The first-run welcome. It only shows in UI tests with `-welcome`; with
/// no `-freeLibrary` the install starts empty and the offline Free Library
/// client is ready for "Start Reading".
final class WelcomeUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = [], tab: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-uiTesting", "-welcome"] + extra
        if let tab { args += ["-uiTestingTab", tab] }
        app.launchArguments = args
        app.launch()
        return app
    }

    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    private func value(_ element: XCUIElement) -> String { element.value as? String ?? "" }

    private func waitForFocus(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: element)
        return XCTWaiter().wait(for: [focused], timeout: timeout) == .completed
    }

    /// Empty install: the suggested collections are ticked, the picks
    /// change, and the Library then holds exactly what was ticked.
    func testEmptyInstallPicksCollectionsThenShowsThem() {
        let app = launch(tab: "library")
        let start = app.element("welcome.start")
        XCTAssertTrue(start.waitForExistence(timeout: 10), "no welcome on an empty install")
        let explanation = app.element("welcome.explanation")
        XCTAssertTrue(explanation.exists)
        XCTAssertEqual(explanation.elementType, .staticText, "the intro must be plain text, not a button")
        XCTAssertFalse(explanation.hasFocus, "the intro must not take focus")

        let comics = app.element("welcome.collection.comics")
        let pulps = app.element("welcome.collection.pulps")
        XCTAssertEqual(value(comics), "on")
        XCTAssertEqual(value(app.element("welcome.collection.webcomics")), "on")
        XCTAssertEqual(value(pulps), "off")
        XCTAssertEqual(value(app.element("welcome.collection.books")), "off")

        // Start Reading sits above the collections and takes the first
        // focus, so a first Select never turns a collection off.
        // A Form row's focus sits on its cell, not on the button inside.
        let startRow = app.cells.containing(.any, identifier: "welcome.start").firstMatch
        XCTAssertTrue(waitForFocus(startRow), "Start Reading doesn't take the first focus")
        XCTAssertEqual(value(comics), "on", "a collection changed before any press")

        select(pulps)
        XCTAssertTrue(waitFor(pulps, value: "on"), "pulps didn't tick")
        select(comics, .up)
        XCTAssertTrue(waitFor(comics, value: "off"), "comics didn't untick")

        select(start, .up)
        XCTAssertTrue(waitUntilGone(start), "welcome stayed after Start Reading")
        XCTAssertTrue(app.element("category.pulps").waitForExistence(timeout: 15), "picked collection missing")
        XCTAssertTrue(app.element("category.webcomics").exists)
        XCTAssertFalse(app.element("category.comics").exists, "unticked collection is listed")
    }

    /// The Free Library is there but this profile never picked: Start
    /// Reading lands on Home with the Free Library, and removing every
    /// library brings the welcome back.
    func testStartReadingShowsHomeAndWelcomeReturnsWhenEverythingIsRemoved() {
        let app = launch(["-freeLibrary"], tab: "settings")
        let start = app.element("welcome.start")
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        select(start)
        XCTAssertTrue(waitUntilGone(start))

        select(app.element("settings.server.Free Library"))
        select(app.element("freeLibrary.remove"))
        let confirm = app.buttons["freeLibrary.confirmRemove"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        select(confirm, .right)
        XCTAssertTrue(start.waitForExistence(timeout: 10), "welcome didn't come back with no libraries left")
        XCTAssertEqual(value(app.element("welcome.collection.comics")), "on")
    }

    /// Back on the welcome page never leaves the app (John 2026-12-09).
    /// Back from Add a Server and Restore still returns here
    /// (`testOtherWaysToStartOpenAndComeBack`).
    func testBackStaysInTheApp() {
        let app = launch()
        let start = app.element("welcome.start")
        XCTAssertTrue(start.waitForExistence(timeout: 10), "no welcome on an empty install")
        remote.press(.menu)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(app.state, .runningForeground, "Back left the app from the welcome")
        XCTAssertTrue(start.exists, "the welcome page went away")
    }

    func testNeverShownWhenServersExist() {
        let app = launch(["-uiTestingSeed", "servers"])
        // The seeded servers don't exist, so Home only shows error rows;
        // the tab bar is the reliable sign the tabs are up.
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15), "the tabs didn't show")
        XCTAssertFalse(app.element("welcome.start").exists)
    }

    func testFreeLibraryHomeAfterStartReading() {
        let app = launch(["-freeLibrary"])
        let start = app.element("welcome.start")
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        select(start)
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(timeout: 15), "Home has no Free Library row")
    }

    /// Adding a server from the welcome instead of pressing Start Reading
    /// is a "no" to the Free Library. `-freeLibrary` installs it first, as
    /// the app does at launch on a real device (the bug: it stayed).
    func testAddingAServerFromTheWelcomeLeavesOutTheFreeLibrary() {
        let app = launch(["-freeLibrary", "-serverEditorPrefill", "opds|http://opds.test/opds"], tab: "settings")
        let start = app.element("welcome.start")
        XCTAssertTrue(start.waitForExistence(timeout: 10))

        select(app.element("welcome.addServer"))
        let save = app.element("serverEditor.save")
        XCTAssertTrue(save.waitForExistence(timeout: 10), "server editor didn't open")
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(focus(save, maxPresses: 16))
        remote.press(.select)
        XCTAssertTrue(waitUntilGone(start), "welcome stayed after adding a server")

        XCTAssertTrue(app.element("settings.server.opds.test").waitForExistence(timeout: 10), "the new server is missing")
        XCTAssertTrue(app.element("settings.addFreeLibrary").waitForExistence(timeout: 5),
                      "Settings should offer to add the Free Library back")
        XCTAssertFalse(app.element("settings.server.Free Library").exists, "the Free Library was added anyway")
    }

    /// Same from an empty install (no Free Library at the start).
    func testAddingAServerFromAnEmptyWelcomeAddsOnlyThatServer() {
        let app = launch(["-serverEditorPrefill", "opds|http://opds.test/opds"], tab: "settings")
        XCTAssertTrue(app.element("welcome.start").waitForExistence(timeout: 10))
        select(app.element("welcome.addServer"))
        let save = app.element("serverEditor.save")
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(focus(save, maxPresses: 16))
        remote.press(.select)
        XCTAssertTrue(app.element("settings.server.opds.test").waitForExistence(timeout: 15))
        XCTAssertFalse(app.element("settings.server.Free Library").exists, "the Free Library was added anyway")
    }

    func testOtherWaysToStartOpenAndComeBack() {
        let app = launch()
        XCTAssertTrue(app.element("welcome.start").waitForExistence(timeout: 10))

        select(app.element("welcome.addServer"))
        XCTAssertTrue(app.element("serverEditor.address").waitForExistence(timeout: 10), "server editor didn't open")
        remote.press(.menu)
        XCTAssertTrue(app.element("welcome.restore").waitForExistence(timeout: 10))

        select(app.element("welcome.restore"))
        let address = app.element("backup.address"), problem = app.element("backup.problem")
        let opened = address.waitForExistence(timeout: 10) || problem.exists
        XCTAssertTrue(opened, "backup page didn't open")
        remote.press(.menu)
        XCTAssertTrue(app.element("welcome.start").waitForExistence(timeout: 10))
    }

    /// A-03: with a parental PIN ("blurred" seeds 1111 and no server, so
    /// the welcome shows), Add Server and Restore Backup ask for it, as
    /// they do in Settings. The right PIN opens the server editor.
    func testAddServerAndRestoreAskForTheParentalPIN() {
        let app = launch(["-uiTestingSeed", "blurred"])
        XCTAssertTrue(app.element("welcome.start").waitForExistence(timeout: 10), "no welcome")

        select(app.element("welcome.restore"))
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10), "Restore didn't ask for the PIN")
        XCTAssertFalse(app.element("backup.address").exists)
        remote.press(.menu)
        XCTAssertTrue(app.element("welcome.addServer").waitForExistence(timeout: 10))

        select(app.element("welcome.addServer"))
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10), "Add Server didn't ask for the PIN")
        XCTAssertFalse(app.element("serverEditor.address").exists)
        XCTAssertTrue(focus(app.element("pin.key.1"), .right))
        for _ in 0..<4 {
            remote.press(.select)
            usleep(300_000)
        }
        XCTAssertTrue(app.element("serverEditor.address").waitForExistence(timeout: 10),
                      "the right PIN didn't open the server editor")
    }

    private func waitFor(_ element: XCUIElement, value expected: String, timeout: TimeInterval = 5) -> Bool {
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: element)
        return XCTWaiter().wait(for: [match], timeout: timeout) == .completed
    }
}
