import XCTest

/// John 2026-12-20: Ask Siri shows in every long-press menu (iOS 27 adds
/// it; the app doesn't). One report says iOS adds it to menus that have an
/// item titled "Copy". This holds the same poster with Copy and with it
/// renamed, and prints whether Ask Siri showed each time ("ASKSIRI ...").
final class AskSiriTriggerUITests: XCTestCase {
    func testDoesCopyBringAskSiri() {
        continueAfterFailure = false
        let withCopy = askSiriShows([])
        let renamed = askSiriShows(["-uiTestingCopyLabel", "Copy Text"])
        print("ASKSIRI withCopy=\(withCopy) renamed=\(renamed)")
        XCTContext.runActivity(named: "ASKSIRI withCopy=\(withCopy) renamed=\(renamed)") { _ in }
    }

    private func askSiriShows(_ extra: [String]) -> Bool {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "library"] + extra
        app.launch()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 15), "No server list:\n\(app.debugDescription)")
        server.tap()
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(slow: 10), "No posters")
        sleep(1)
        poster.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'poster.menu.favorite' OR label == 'Favorite'"))
            .firstMatch.waitForExistence(slow: 5), "The menu didn't open")
        sleep(1)
        let shows = app.buttons["Ask Siri"].exists || app.staticTexts["Ask Siri"].exists
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "menu-\(extra.isEmpty ? "copy" : "renamed")"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
        return shows
    }
}
