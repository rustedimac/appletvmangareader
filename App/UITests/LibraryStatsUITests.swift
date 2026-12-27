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

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testServerRowsAndCategoriesShowCounts() {
        let app = launch()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        // Every Third is inside All Series, so the server holds 90, not 120.
        XCTAssertTrue(waitUntil(server, "value == 'Kavita · 90 series'", timeout: 15),
                      "server row value: \(String(describing: server.value))")
        selectServer("Demo Kavita")

        let stats = app.staticTexts["library.stats"]
        XCTAssertTrue(stats.waitForExistence(timeout: 15))
        XCTAssertEqual(stats.label, "90 series · 2 libraries")
        let all = app.buttons["category.all"]
        XCTAssertTrue(waitUntil(all, "label == 'All Series, 90 series'"), "label: \(all.label)")
        XCTAssertEqual(app.buttons["category.short"].label, "Every Third, 30 series")
    }

    /// A server's card: its libraries, and covers from Home's rows, which the
    /// Library asks for itself when it opens first. A library's button opens it.
    func testServerCardOpensALibrary() {
        let dark = launch(["-demoContinueReading", "-uiTestingAppearance", "dark"])
        XCTAssertTrue(dark.element("library.card.Demo Kavita").buttons["cover.1"].waitForExistence(timeout: 15))
        attachScreenshot(dark, name: "Server cards, dark")
        let app = launch(["-demoContinueReading", "-uiTestingAppearance", "light"])
        let cover = app.element("library.card.Demo Kavita").buttons["cover.1"]
        XCTAssertTrue(cover.waitForExistence(timeout: 15), "no last-read cover on the card")
        let short = app.buttons["library.card.Demo Kavita.short"]
        XCTAssertTrue(waitUntil(short, "label == 'Every Third, 30 series'"), "label: \(short.label)")
        attachScreenshot(app, name: "Server cards")
        // Down from the tab bar: the nearest library, then the cover under it.
        let all = app.buttons["library.card.Demo Kavita.all"]
        focus(all)
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(focusedDescription().hasPrefix("cover."), "focus: \(focusedDescription())")
        attachScreenshot(app, name: "Server cards, a cover focused")
        focus(all, .up)
        focus(app.buttons["library.server.Demo Kavita"], .left)
        attachScreenshot(app, name: "Server cards, the server focused")
        select(short, .right)
        XCTAssertTrue(app.buttons["category.short"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["category.short"].value as? String, "selected")
    }

    /// A long name, a server for one user, and servers that need a login.
    func testServerCardsWithLongNameBadgeAndIssue() {
        let app = launch(["-uiTestingSeed", "onlyMe", "-demoSignedOut", "-demoContinueReading",
                          "-demoKavitaName", "Kavita in the Living Room Cupboard"])
        let name = app.buttons["library.server.Kavita in the Living Room Cupboard"]
        XCTAssertTrue(waitUntil(name, "value BEGINSWITH 'Sign-in needed'"), "value: \(String(describing: name.value))")
        XCTAssertTrue(app.element("serverScope.Test Kavita").exists, "no Only badge")
        XCTAssertFalse(app.element("library.card.Kavita in the Living Room Cupboard").buttons["cover.1"].exists)
        attachScreenshot(app, name: "Server cards, long name, badge and issue")
    }

    /// A content filter's hidden series never count: 18 of the 90 are
    /// Horror, 6 of them in Every Third.
    func testContentFilterLeavesHiddenSeriesOutOfCounts() {
        let app = launch(["-uiTestingSeed", "filtered"])
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil(server, "value == 'Kavita · 72 series'", timeout: 15),
                      "server row value: \(String(describing: server.value))")
        selectServer("Demo Kavita")
        let all = app.buttons["category.all"]
        XCTAssertTrue(waitUntil(all, "label == 'All Series, 72 series'"), "label: \(all.label)")
        XCTAssertEqual(app.buttons["category.short"].label, "Every Third, 24 series")
        XCTAssertEqual(app.staticTexts["library.stats"].label, "72 series · 2 libraries")
    }
}
