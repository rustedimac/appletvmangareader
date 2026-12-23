import XCTest

/// SRV-03 on iPhone and iPad: Remove Server says what goes with a server,
/// and what was saved from it leaves the app (docs/SERVERS.md, "Removing a
/// server"). `-demoHighlights` marks a passage on each demo server.
final class RemoveServerUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHighlights", "-uiTestingTab", "bookmarks"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        return inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// The highlight's row in Collection > Bookmarks.
    private func highlight(on server: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'highlight.' AND label CONTAINS %@",
                                         "Marked on \(server)")).firstMatch
    }

    /// Settings > Servers > Demo Kavita > Remove Server; returns its alert.
    private func askToRemoveDemoKavita() -> XCUIElement {
        tab("Settings").tap()
        let servers = element("settings.servers")
        XCTAssertTrue(servers.scrolledIntoView(in: app), "No Servers row:\n\(app.debugDescription)")
        servers.tap()
        let kavita = element("settings.server.Demo Kavita")
        XCTAssertTrue(kavita.waitForExistence(slow: 5), "Demo Kavita isn't in Servers:\n\(app.debugDescription)")
        kavita.tap()
        XCTAssertTrue(element("serverEditor.name").waitForExistence(slow: 5), "The server didn't open")
        let remove = element("serverEditor.remove")
        XCTAssertTrue(remove.scrolledIntoView(in: app, swipes: 12), "No Remove Server:\n\(app.debugDescription)")
        remove.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(slow: 5), "Remove Server didn't ask first")
        return alert
    }

    func testRemoveServerSaysWhatGoes() {
        XCTAssertTrue(tab("Settings").waitForExistence(slow: 15), "The app didn't start:\n\(app.debugDescription)")
        let alert = askToRemoveDemoKavita()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Remove Server asks"
        shot.lifetime = .keepAlways
        add(shot)
        let message = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        for what in ["highlights", "drawings", "tracker links", "Saved words stay"] {
            XCTAssertTrue(message.contains(what), "\(what) isn't in \"\(message)\"")
        }
    }

    func testHighlightsOfARemovedServerLeaveCollection() {
        let gone = highlight(on: "Demo Kavita"), stays = highlight(on: "Demo Suwayomi")
        XCTAssertTrue(gone.waitForExistence(slow: 15), "No highlight to start with:\n\(app.debugDescription)")
        XCTAssertTrue(stays.exists)

        _ = askToRemoveDemoKavita()
        app.alerts.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(element("settings.server.Demo Kavita").waitForNonExistence(timeout: 5 * ciSlow), "Demo Kavita is still in Servers")

        tab("Collection").tap()
        XCTAssertTrue(stays.waitForExistence(slow: 10), "The other server's highlight went too:\n\(app.debugDescription)")
        XCTAssertFalse(gone.exists, "The removed server's highlight is still listed")
    }
}
