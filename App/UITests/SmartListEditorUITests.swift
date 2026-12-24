import XCTest

/// Apple TV: a smart list's rules page and a rule's page
/// (docs/COLLECTION.md, "Making and editing smart lists"), against the demo
/// smart list "Long Unread" (`-demoLists`: favorites with 5 or more unread
/// chapters). Screenshots in Light and Dark for the look check.
final class SmartListEditorUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    func testRulesPagesInLightAndDark() {
        for appearance in ["light", "dark"] {
            app?.terminate()
            app = XCUIApplication.launched(tab: "lists", extra: ["-demoServers", "-demoFavorites", "-demoLists",
                                                                 "-uiTestingAppearance", appearance])
            let row = app.buttons["lists.list.Long Unread"]
            XCTAssertTrue(row.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
            shot("lists-\(appearance)")
            select(row)
            XCTAssertTrue(app.element("list.rules").waitForExistence(timeout: 8), "The smart list's page didn't open")
            shot("smart-list-page-\(appearance)")

            select(app.buttons["list.more"], .up)
            // A tvOS menu's items aren't buttons to the test; find it by id.
            select(app.element("list.more.rules"), .down)
            let unread = app.buttons["smartList.rule.unread"]
            XCTAssertTrue(unread.waitForExistence(timeout: 8), "The rules page didn't open")
            XCTAssertEqual(unread.value as? String, "At Least 5")
            shot("rules-\(appearance)")

            select(unread)
            XCTAssertTrue(app.buttons["smartRule.delete"].waitForExistence(timeout: 8), "The rule's page didn't open")
            shot("rule-unread-\(appearance)")

            // Only Favorites off: the count comes from the servers.
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(unread.waitForExistence(timeout: 8))
            select(app.element("smartList.onlyFavorites"), .up)
            let counted = NSPredicate(format: "value BEGINSWITH '100 of '")
            let matches = app.element("smartList.matches")
            wait(for: [expectation(for: counted, evaluatedWith: matches)], timeout: 15)
            shot("rules-whole-library-\(appearance)")

            // Add Rule: the field comes from the side panel, then the
            // rule's own page opens with focus on it.
            select(app.buttons["smartList.add"])
            let lastRead = app.element("settingsPicker.option.Last Read")
            XCTAssertTrue(lastRead.waitForExistence(timeout: 8), "Add Rule didn't open its panel")
            shot("rule-fields-\(appearance)")
            select(lastRead)
            XCTAssertTrue(app.buttons["smartRule.number"].waitForExistence(timeout: 8), "The new rule's page didn't open")
            // The form's cell has the focus, not the button in it.
            let field = app.cells.matching(NSPredicate(format: "label == 'Field' AND hasFocus == true")).firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 8), "No focus on the new rule's first row")
            shot("rule-lastRead-\(appearance)")
            select(app.buttons["smartRule.number"])
            XCTAssertTrue(app.element("settingsPicker.option.30 days").waitForExistence(timeout: 8), "No focus on the new rule's page")
        }
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
