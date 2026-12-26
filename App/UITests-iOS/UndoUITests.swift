import XCTest

/// Undo for actions that change many things at once (audit 2026-12-04):
/// Mark Series as Unread happens right away on iPhone and iPad, and a
/// notice with Undo shows at the bottom, above the tab bar; Undo puts every
/// chapter back as it was. Demo servers with `-demoProgress`: chapters 1
/// and 2 read, chapter 3 at page 6.
final class UndoUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func waitFor(_ element: XCUIElement, _ predicate: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Opens the first series on Home and returns its id.
    private func openFirstSeries() -> String {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters:\n\(app.debugDescription)")
        let id = String(poster.identifier.dropFirst("poster.".count))
        poster.tap()
        XCTAssertTrue(app.buttons["chapter.\(id)-1"].waitForExistence(timeout: 10), "Series didn't open")
        return id
    }

    func testMarkSeriesUnreadCanBeUndone() {
        let id = openFirstSeries()
        let first = app.buttons["chapter.\(id)-1"]
        XCTAssertTrue(waitFor(first, "value == 'read'"), "Chapter 1 should start read: \(String(describing: first.value))")

        let more = app.buttons["series.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let item = app.buttons["series.more.unread"].exists
            ? app.buttons["series.more.unread"] : app.buttons["Mark Series as Unread"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "No Mark Series as Unread:\n\(app.debugDescription)")
        item.tap()

        // Done at once, no question.
        XCTAssertFalse(app.alerts.firstMatch.exists, "iPhone and iPad shouldn't ask first")
        XCTAssertTrue(waitFor(first, "value == 'unread'"), "The series wasn't marked unread")
        let bar = element("undo.bar")
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "No Undo notice:\n\(app.debugDescription)")
        XCTAssertEqual(element("undo.text").label, "Marked the series unread")
        let button = app.buttons["undo.button"]
        XCTAssertGreaterThanOrEqual(button.frame.height, 44, "Undo is too small to hit: \(button.frame)")
        let tabBar = app.tabBars.firstMatch
        if tabBar.exists {
            XCTAssertLessThanOrEqual(bar.frame.maxY, tabBar.frame.minY + 1, "The notice covers the tab bar")
        }
        // iPad: the floating menu row must not cover the notice (or Undo).
        let menu = element("ipadMenu.tabs")
        if menu.exists {
            XCTAssertLessThanOrEqual(bar.frame.maxY, menu.frame.minY, "The iPad menu covers the notice")
            XCTAssertTrue(button.isHittable, "Undo is under the iPad menu")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "undo-notice"
        shot.lifetime = .keepAlways
        add(shot)

        button.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 3), "The notice stayed after Undo")
        XCTAssertTrue(waitFor(first, "value == 'read'"), "Undo didn't bring back chapter 1")
        XCTAssertTrue(waitFor(app.buttons["chapter.\(id)-2"], "value == 'read'"), "Undo didn't bring back chapter 2")
        XCTAssertTrue(waitFor(app.buttons["chapter.\(id)-3"], "value == 'in progress'"),
                      "Undo didn't bring back chapter 3's page")
    }
}
