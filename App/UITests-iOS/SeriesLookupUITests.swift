import XCTest

/// IOS-17: the series page's title, authors and tags look things up
/// (John, 2026-11-29). Demo servers: every series is by "Demo Author" and
/// tagged "Demo".
final class SeriesLookupUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(timeout: 10), "No series page")
    }

    private var results: XCUIElement { app.descendants(matching: .any)["seriesQuery"] }
    private var resultPosters: XCUIElementQuery {
        results.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    func testTagOpensEverySeriesWithIt() {
        let tag = app.buttons["series.tag.Demo"]
        XCTAssertTrue(tag.waitForExistence(timeout: 10), "No Demo tag chip")
        tag.tap()
        XCTAssertTrue(results.waitForExistence(timeout: 10), "Tag didn't open results")
        XCTAssertTrue(resultPosters.firstMatch.waitForExistence(timeout: 10), "No series for the tag")
    }

    func testTitleOffersAppAndWebSearch() {
        app.buttons["series.title"].tap()
        let inApp = app.buttons["Search in App"]
        XCTAssertTrue(inApp.waitForExistence(timeout: 5), "No lookup choices")
        XCTAssertTrue(app.buttons["Search the Web"].exists)
        inApp.tap()
        XCTAssertTrue(results.waitForExistence(timeout: 10), "Search in App didn't open results")
        XCTAssertTrue(resultPosters.firstMatch.waitForExistence(timeout: 10), "The title didn't find its own series")
    }

    func testAuthorIsALink() {
        // The author leads the meta line ("Demo Author · …"); XCUI doesn't
        // always expose links inside Text, so tap where the name is.
        let meta = app.staticTexts["series.meta"]
        XCTAssertTrue(meta.waitForExistence(timeout: 10), "No meta line")
        meta.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 12, dy: 0)).tap()
        XCTAssertTrue(app.buttons["Search in App"].waitForExistence(timeout: 5), "No lookup choices for the author")
    }
}
