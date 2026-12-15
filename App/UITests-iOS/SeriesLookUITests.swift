import XCTest

/// The series page's Look (job 4): chapter marks (an orange dot on unread
/// chapters, the 。 ring filled to your page on the one you are in, a
/// quiet check on read ones) and the brand title. `-demoProgress` reads
/// chapters 1 and 2 and leaves chapter 3 on page 6. Screenshots in Light
/// and Dark, both orientations, for the look check on iPhone and iPads.
final class SeriesLookUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ appearance: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-uiTestingAppearance", appearance,
                               "-uiTestingOpenLink", "series:Demo Kavita:1"]
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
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
            snapshot("series-\(name)-\(appearance)")
            // A List builds only the rows on screen: scroll to it first.
            let here = app.buttons["chapter.1-3"]
            XCTAssertTrue(here.scrolledIntoView(in: app), "Chapter 3 never came on screen")
            XCTAssertEqual(here.value as? String, "in progress")
            let next = app.buttons["chapter.1-4"]
            XCTAssertTrue(next.scrolledIntoView(in: app), "Chapter 4 never came on screen")
            XCTAssertEqual(next.value as? String, "unread")
            snapshot("series-\(name)-\(appearance)-chapters")
        }
    }

    func testSeriesPagePortrait() { shoot(.portrait, "portrait") }

    func testSeriesPageLandscape() { shoot(.landscapeLeft, "landscape") }
}
