import XCTest

/// Apple TV: Collection > Updates (docs/COLLECTION.md, "New chapters of
/// favorites"): the rows take focus from the section tabs, and Select opens
/// the reader. Screenshots in Light and Dark.
final class UpdatesTVUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testRowsTakeFocusAndOpenTheReader() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication.launched(tab: "updates", extra: ["-demoServers", "-demoFavorites", "-demoUpdates",
                                                                        "-uiTestingAppearance", appearance])
            XCTAssertTrue(app.element("updates.count").waitForExistence(timeout: 30), app.debugDescription)
            XCTAssertEqual(app.element("updates.count").label, "8 new chapters in 4 series")
            focus(app.buttons["updates.1"], .down)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "tv-updates-\(appearance)"
            shot.lifetime = .keepAlways
            add(shot)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 20), app.debugDescription)
        }
    }
}
