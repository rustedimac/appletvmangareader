import XCTest

/// Series counts under server names and on category buttons, against the
/// offline demo servers: "All Series" holds 90 series, "Every Third" 30
/// (a subset), and every fifth series is Horror.
final class LibraryStatsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ args: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "library"] + args
        app.launch()
        return app
    }

    func testServerRowsAndCategoriesShowCounts() {
        let app = launch()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        // Every Third is inside All Series, so the server holds 90, not 120.
        XCTAssertTrue(waitUntil(server, "value == 'Kavita · 90 series · 2 libraries'", timeout: 15),
                      "server row value: \(String(describing: server.value))")
        select(server)

        let stats = app.staticTexts["library.stats"]
        XCTAssertTrue(stats.waitForExistence(timeout: 15))
        XCTAssertEqual(stats.label, "90 series · 2 libraries")
        let all = app.buttons["category.all"]
        XCTAssertTrue(waitUntil(all, "label == 'All Series, 90 series'"), "label: \(all.label)")
        XCTAssertEqual(app.buttons["category.short"].label, "Every Third, 30 series")
    }

    /// A content filter's hidden series never count: 18 of the 90 are
    /// Horror, 6 of them in Every Third.
    func testContentFilterLeavesHiddenSeriesOutOfCounts() {
        let app = launch(["-uiTestingSeed", "filtered"])
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil(server, "value == 'Kavita · 72 series · 2 libraries'", timeout: 15),
                      "server row value: \(String(describing: server.value))")
        select(server)
        let all = app.buttons["category.all"]
        XCTAssertTrue(waitUntil(all, "label == 'All Series, 72 series'"), "label: \(all.label)")
        XCTAssertEqual(app.buttons["category.short"].label, "Every Third, 24 series")
        XCTAssertEqual(app.staticTexts["library.stats"].label, "72 series · 2 libraries")
    }
}
