import XCTest

/// The Collection tab's Look (job 3): every section and the Downloads sheet,
/// in Light and Dark, both orientations, for the look check on iPhone and
/// iPads (screenshots.yml). Demo favorites, bookmarks (one with a note),
/// lists, history and downloads.
final class CollectionLookUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ appearance: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoBookmarkNote", "-demoLists",
                               "-demoHistory", "-downloadsDemoStates", "-uiTestingTab", "bookmarks",
                               "-uiTestingAppearance", appearance]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["collection.pages"].waitForExistence(slow: 15), "No Collection")
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func shoot(_ orientation: UIDeviceOrientation, _ name: String) {
        XCUIDevice.shared.orientation = orientation
        defer { XCUIDevice.shared.orientation = .portrait }
        for appearance in ["light", "dark"] {
            launch(appearance)
            for section in ["bookmarks", "favorites", "lists", "wordList", "history", "stats"] {
                let tab = app.descendants(matching: .any)["collection.section.\(section)"].firstMatch
                XCTAssertTrue(tab.waitForExistence(slow: 5), "No \(section) tab")
                tab.tap()
                sleep(1)
                snapshot("collection-\(name)-\(appearance)-\(section)")
            }
            let downloads = app.buttons["collection.downloads"]
            XCTAssertTrue(downloads.waitForExistence(slow: 5), "No Downloads button")
            downloads.tap()
            XCTAssertTrue(app.descendants(matching: .any)["downloads.storage"].waitForExistence(slow: 10))
            snapshot("collection-\(name)-\(appearance)-downloads")
        }
    }

    func testCollectionPortrait() { shoot(.portrait, "portrait") }

    func testCollectionLandscape() { shoot(.landscapeLeft, "landscape") }
}
