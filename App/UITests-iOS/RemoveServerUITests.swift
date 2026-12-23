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

    /// Settings > Servers > the server > Remove Server; returns its alert.
    private func askToRemove(_ name: String = "Demo Kavita") -> XCUIElement {
        tab("Settings").tap()
        let servers = element("settings.servers")
        XCTAssertTrue(servers.scrolledIntoView(in: app), "No Servers row:\n\(app.debugDescription)")
        servers.tap()
        let server = element("settings.server.\(name)")
        XCTAssertTrue(server.waitForExistence(slow: 5), "\(name) isn't in Servers:\n\(app.debugDescription)")
        server.tap()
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
        let alert = askToRemove()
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

        _ = askToRemove()
        app.alerts.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(element("settings.server.Demo Kavita").waitForNonExistence(timeout: 5 * ciSlow), "Demo Kavita is still in Servers")

        tab("Collection").tap()
        XCTAssertTrue(stays.waitForExistence(slow: 10), "The other server's highlight went too:\n\(app.debugDescription)")
        XCTAssertFalse(gone.exists, "The removed server's highlight is still listed")
    }

    /// Downloads stop while the unpacked books are emptied, then go on by
    /// themselves.
    func testAnotherServersDownloadsGoOn() {
        app.terminate()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "bookmarks",
                               "-downloadsDemo", "-downloadsDemoPageDelay", "4000", "-downloadsDemoQueue", "10"]
        app.launch()
        let pill = element("collection.section.downloads")
        XCTAssertTrue(pill.waitForExistence(slow: 15), "No Downloads section in Collection:\n\(app.debugDescription)")
        // The last pill: on an iPhone the row scrolls to show it.
        if pill.frame.maxX > app.windows.firstMatch.frame.maxX { element("collection.sections").swipeLeft() }
        pill.tap()
        let running = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'downloads.queue.' AND value BEGINSWITH 'downloading'")).firstMatch
        XCTAssertTrue(running.waitForExistence(slow: 10), "Nothing downloads:\n\(app.debugDescription)")

        _ = askToRemove("Demo Suwayomi")
        app.alerts.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(element("settings.server.Demo Suwayomi").waitForNonExistence(timeout: 5 * ciSlow), "Demo Suwayomi is still in Servers")

        tab("Collection").tap()
        XCTAssertTrue(running.waitForExistence(slow: 10), "The downloads didn't go on:\n\(app.debugDescription)")
    }
}
