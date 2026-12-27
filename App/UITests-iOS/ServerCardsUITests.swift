import XCTest

/// The Library with more than one server: a card for each, with its
/// libraries and the books last read there (docs/DESIGN_GUIDE.md, "Server
/// cards").
final class ServerCardsUITests: XCTestCase {
    /// The Library opens first here, so it asks for Home's rows itself.
    func testCardShowsBooksAndOpensALibrary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoContinueReading", "-uiTestingTab", "library"]
        app.launch()
        let card = app.descendants(matching: .any)["library.card.Demo Kavita"].firstMatch
        XCTAssertTrue(card.buttons["cover.1"].waitForExistence(slow: 15), "No last-read cover:\n\(app.debugDescription)")
        let short = app.buttons["library.card.Demo Kavita.short"]
        XCTAssertTrue(short.waitForExistence(slow: 10), "No library button")
        XCTAssertEqual(short.label, "Every Third, 30 series")
        // Side by side on a 13-inch iPad, under each other on an iPhone.
        let second = app.descendants(matching: .any)["library.card.Demo Suwayomi"].firstMatch
        XCTAssertTrue(second.waitForExistence(slow: 5))
        let width = app.windows.firstMatch.frame.width
        if width >= 1000 { XCTAssertEqual(second.frame.minY, card.frame.minY, accuracy: 1) }
        if width < 900 { XCTAssertGreaterThan(second.frame.minY, card.frame.maxY) }
        short.tap()
        let chip = app.buttons["category.short"]
        XCTAssertTrue(chip.waitForExistence(slow: 10), "The server's library didn't open")
        XCTAssertEqual(chip.value as? String, "selected", "It opened on another library")
    }

    /// The cards load with Home: once Home shows its rows from slow servers,
    /// the Library has its covers and libraries, even on the first launch.
    func testCardsAreReadyWithHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoContinueReading", "-demoLatency", "3000"]
        app.launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 30), "No posters on Home")
        app.buttons.matching(NSPredicate(format: "label == 'Library'")).firstMatch.tap()
        let start = Date()
        XCTAssertTrue(app.descendants(matching: .any)["library.card.Demo Kavita"].firstMatch.waitForExistence(slow: 10))
        let card = Date().timeIntervalSince(start)
        XCTAssertTrue(app.buttons["cover.1"].firstMatch.exists, "The covers weren't there with the card")
        XCTAssertTrue(app.buttons["library.card.Demo Kavita.short"].waitForExistence(slow: 10), "No library buttons")
        let timing = XCTAttachment(string: "card and covers after \(card) s, libraries after \(Date().timeIntervalSince(start)) s")
        timing.name = "timing"
        timing.lifetime = .keepAlways
        add(timing)
    }

    /// A long name, a server for one user, servers that need a login, and
    /// the largest text: the cards stay on the screen.
    func testHardCardsStayOnScreen() {
        for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityXXXL"] {
            let name = "Kavita in the Living Room Cupboard"
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-sharedDevice", "-uiTestingSeed", "onlyMe", "-demoServers", "-demoSignedOut",
                                   "-demoContinueReading", "-demoKavitaName", name, "-uiTestingTab", "library",
                                   "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            let card = app.descendants(matching: .any)["library.card.\(name)"].firstMatch
            XCTAssertTrue(card.waitForExistence(slow: 15), app.debugDescription)
            let window = app.windows.firstMatch.frame
            XCTAssertGreaterThanOrEqual(card.frame.minX, window.minX, size)
            XCTAssertLessThanOrEqual(card.frame.maxX, window.maxX, size)
            XCTAssertTrue(app.descendants(matching: .any)["serverScope.Test Kavita"].firstMatch.exists, "No Only badge")
            sleep(3)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "hard-cards-\(size.hasSuffix("XXXL") ? "largest" : "usual")"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
