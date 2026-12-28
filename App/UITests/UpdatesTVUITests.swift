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

    /// FAV-34: Down goes on from the new chapters to Likely Next.
    func testLikelyNextTakesFocus() {
        let app = XCUIApplication.launched(tab: "updates", extra: ["-demoServers", "-demoFavorites", "-demoUpdates",
                                                                    "-demoUpcoming", "-demoLongSeries", "12"])
        XCTAssertTrue(app.element("updates.count").waitForExistence(timeout: 30), app.debugDescription)
        // In the morning the new chapters are in two days, Today and
        // Yesterday, and Likely Next is below the screen, not made yet.
        let next = app.buttons["updates.upcoming.4"]
        for _ in 0..<12 where !next.exists {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        focus(next, .down)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "tv-updates-likely-next"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
