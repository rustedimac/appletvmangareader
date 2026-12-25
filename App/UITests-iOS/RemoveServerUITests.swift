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
        let inBar = app.tabInBar(title)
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

    /// A library's "…" menu: Refresh keeps its series, Server Settings opens
    /// the server's page, and removing it there leaves its library.
    func testServerSettingsFromTheLibraryMenu() {
        tab("Library").tap()
        let server = element("library.server.Demo Kavita")
        XCTAssertTrue(server.waitForExistence(slow: 10), "No Demo Kavita:\n\(app.debugDescription)")
        server.tap()
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(slow: 10), "No series:\n\(app.debugDescription)")
        app.buttons["library.more"].tap()
        let refresh = app.buttons["library.refresh"]
        XCTAssertTrue(refresh.waitForExistence(slow: 5), "No Refresh in the menu:\n\(app.debugDescription)")
        refresh.tap()
        XCTAssertTrue(poster.waitForExistence(slow: 10), "Refresh lost the series:\n\(app.debugDescription)")

        removeFromLibraryMenu()
        let title = app.staticTexts["browseBar.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(slow: 5), "No Library page:\n\(app.debugDescription)")
        XCTAssertNotEqual(title.label, "Demo Kavita", "Still in the removed server's library")
    }

    /// The same from a library that a series page's library line opened:
    /// back to the series page, never an empty page.
    func testRemovingTheServerOfALibraryOpenedFromASeries() {
        tab("Home").tap()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home:\n\(app.debugDescription)")
        poster.tap()
        let location = app.buttons["series.location"]
        XCTAssertTrue(location.waitForExistence(slow: 10), "No library line:\n\(app.debugDescription)")
        // Once the app knows the series' library, the first tap only shows it.
        location.tap()
        let menu = app.buttons["library.more"]
        if !menu.waitForExistence(slow: 3) { location.tap() }
        XCTAssertTrue(menu.waitForExistence(slow: 10), "The library didn't open:\n\(app.debugDescription)")
        removeFromLibraryMenu()
        XCTAssertTrue(element("series.title").waitForExistence(slow: 10), "Not back on the series page:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["library.more"].waitForNonExistence(timeout: 5 * ciSlow), "The library stayed")
    }

    private func removeFromLibraryMenu() {
        app.buttons["library.more"].tap()
        let settings = app.buttons["library.serverSettings"]
        XCTAssertTrue(settings.waitForExistence(slow: 5), "No Server Settings in the menu")
        settings.tap()
        XCTAssertTrue(element("serverEditor.name").waitForExistence(slow: 5), "Server Settings didn't open")
        let remove = element("serverEditor.remove")
        XCTAssertTrue(remove.scrolledIntoView(in: app, swipes: 12), "No Remove Server:\n\(app.debugDescription)")
        remove.tap()
        app.alerts.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5 * ciSlow), "The removed server's settings stayed")
    }

    /// Downloads stop while the unpacked books are emptied, then go on by
    /// themselves.
    func testAnotherServersDownloadsGoOn() {
        app.terminate()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "bookmarks",
                               "-downloadsDemo", "-downloadsDemoPageDelay", "4000", "-downloadsDemoQueue", "10"]
        app.launch()
        app.openCollectionSection("downloads")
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
