import XCTest

/// Release groups on the series page (docs/RELEASE_GROUPS.md). Demo
/// Suwayomi's series 1 (`-demoReleases`) has Lantern Scans (chapters 1-3,
/// 5, 6) and Harbor Team (1, 2, 4): rows name their team, the Release menu
/// lists both with counts, and picking one keeps its chapters with Harbor's
/// chapter 4 filling the gap until Fill Gaps is turned off.
final class ReleaseGroupsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoReleases",
                               "-uiTestingOpenLink", "series:Demo Suwayomi:1"]
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(timeout: 15), "No series page")
    }

    private var chapterIDs: [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.1-'"))
            .allElementsBoundByIndex.map(\.identifier)
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func scrollToChapters() {
        let release = app.buttons["series.release"]
        for _ in 0..<4 where !release.isHittable { app.swipeUp() }
    }

    func testPickReleaseFillsGapsThenOnlyItsOwn() {
        let release = app.buttons["series.release"]
        XCTAssertTrue(release.waitForExistence(timeout: 10), "No Release menu")
        scrollToChapters()
        XCTAssertEqual(release.value as? String, "All Releases")
        XCTAssertEqual(chapterIDs.count, 8, "All Releases lists every release")
        XCTAssertTrue(app.buttons["chapter.1-1H"].label.contains("Harbor Team"), "Rows name their team")
        snapshot("release-all")

        release.tap()
        let lantern = app.buttons["Lantern Scans (5)"]
        XCTAssertTrue(lantern.waitForExistence(timeout: 5), "Menu lists the team with its count")
        XCTAssertTrue(app.buttons["Harbor Team (3)"].exists)
        snapshot("release-menu")
        lantern.tap()

        XCTAssertTrue(release.waitForValue("Lantern Scans", timeout: 5))
        XCTAssertEqual(Set(chapterIDs), ["chapter.1-1L", "chapter.1-2L", "chapter.1-3L", "chapter.1-4H",
                                         "chapter.1-5L", "chapter.1-6L"], "Lantern's chapters, Harbor's 4 fills the gap")
        snapshot("release-lantern")

        release.tap()
        let fill = app.buttons["series.release.fillGaps"]
        XCTAssertTrue(fill.waitForExistence(timeout: 5))
        fill.tap()
        let deadline = Date().addingTimeInterval(5)
        while chapterIDs.contains("chapter.1-4H") && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        XCTAssertEqual(Set(chapterIDs), ["chapter.1-1L", "chapter.1-2L", "chapter.1-3L", "chapter.1-5L", "chapter.1-6L"],
                       "Fill Gaps off: only Lantern's")
    }

    func testSingleTeamSeriesHasNoReleaseMenu() {
        app.terminate()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoReleases",
                               "-uiTestingOpenLink", "series:Demo Suwayomi:2"]
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.2-'")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["series.release"].exists)
    }
}

private extension XCUIElement {
    func waitForValue(_ value: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if (self.value as? String) == value { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }
}
