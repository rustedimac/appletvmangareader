import XCTest

/// Group by Volume on the Apple TV series page. Demo Kavita's series 7
/// (`-demoVolumes`) has 10 chapters: volumes of two for chapters 1-9 and
/// chapter 10 in no volume. Volume headers are information text: focus
/// moves from one volume's last chapter straight to the next one's first.
final class VolumeGroupsUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ extra: [String] = []) {
        continueAfterFailure = false
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoVolumes",
                                               "-uiTestingOpenLink", "series:Demo Kavita:7"] + extra)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 15), "No series page")
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testChaptersListUnderTheirVolumes() {
        launch()
        let header = app.element("series.volume.volume-1-0")
        XCTAssertTrue(header.waitForExistence(timeout: 10), "No Volume 1 header")
        XCTAssertTrue(header.label.contains("Volume 1"), header.label)
        focus(app.buttons["chapter.7-2"])
        snapshot("tv-volumes-light")
        // Down from Volume 1's last chapter lands on Volume 2's first.
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(app.buttons["chapter.7-3"].hasFocus, "The header took focus or focus skipped a row")
        // The lazy list builds the last rows only as focus nears them.
        let last = app.buttons["chapter.7-10"]
        for _ in 0..<20 where !(last.exists && last.hasFocus) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(last.hasFocus, "Never reached chapter 10")
        XCTAssertTrue(app.element("series.volume.volume-none-5").exists, "Chapter 10 is in no volume")
        snapshot("tv-volumes-light-end")
    }

    func testVolumesInLight() {
        launch(["-uiTestingAppearance", "light"])
        focus(app.buttons["chapter.7-2"])
        snapshot("tv-volumes-light-pinned")
    }

    func testVolumesInDark() {
        launch(["-uiTestingAppearance", "dark"])
        focus(app.buttons["chapter.7-2"])
        snapshot("tv-volumes-dark")
    }

    func testSeriesWithoutVolumesStaysOneList() {
        continueAfterFailure = false
        app = XCUIApplication.launched(extra: ["-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"])
        XCTAssertTrue(app.buttons["chapter.7-1"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.element("series.volume.volume-1-0").exists)
    }
}
