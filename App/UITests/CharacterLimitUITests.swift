import XCTest

/// Text fields stop at their character limit (`TextLimit`, John
/// 2026-11-29): the server alias at 32 with a counter near the end.
final class CharacterLimitUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testServerNameStopsAt32WithACounter() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.addServer"))
        let name = app.element("serverEditor.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        select(name)
        Thread.sleep(forTimeInterval: 0.8)
        app.typeText(String(repeating: "Lantern Harbor ", count: 3)) // 45 characters
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 0.8)
        let value = name.value as? String ?? ""
        XCTAssertEqual(value.count, 32, "name not capped at 32: \"\(value)\"")
        XCTAssertTrue(value.hasPrefix("Lantern Harbor Lantern Harbor"), "the start of the name was changed: \"\(value)\"")
        let counter = app.element("serverEditor.name.count")
        XCTAssertTrue(counter.waitForExistence(timeout: 3), "no counter at the limit")
        XCTAssertEqual(counter.label, "32 of 32 characters")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "server name at the limit"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
