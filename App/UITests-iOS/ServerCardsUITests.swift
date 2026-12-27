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
        short.tap()
        let chip = app.buttons["category.short"]
        XCTAssertTrue(chip.waitForExistence(slow: 10), "The server's library didn't open")
        XCTAssertEqual(chip.value as? String, "selected", "It opened on another library")
    }
}
