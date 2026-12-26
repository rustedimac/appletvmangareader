import XCTest

/// SER-08 Chapter Layout: the button on a series page's Chapters line
/// switches its chapters between rows and a grid of covers, and switching
/// back forgets the series' own choice. Demo Kavita's series 7 has 10
/// chapters; with `-demoVolumes` they come in volumes of two, each volume
/// its own grid under its header. Screenshots in portrait and sideways,
/// Light and Dark, for the iPhone, iPad and iPad mini checks.
final class ChapterGridUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ extra: [String] = []) {
        continueAfterFailure = false
        // A landscape test before this one can leave the simulator turned.
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers",
                               "-uiTestingOpenLink", "series:Demo Kavita:7"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
    }

    private var layoutSwitch: XCUIElement { app.buttons["series.chapterLayout"] }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Scrolls until chapter 1 is on screen, a little below the Chapters line.
    private func scrollToChapters() {
        let first = app.buttons["chapter.7-1"]
        XCTAssertTrue(first.scrolledIntoView(in: app), "No chapter 1")
    }

    /// Tiles sit side by side: chapter 2 starts to the right of chapter 1,
    /// on the same row; rows sit one under the other.
    private func assertGrid(_ file: StaticString = #filePath, line: UInt = #line) {
        let one = app.buttons["chapter.7-1"], two = app.buttons["chapter.7-2"]
        XCTAssertTrue(two.waitForExistence(slow: 5), file: file, line: line)
        XCTAssertEqual(one.frame.minY, two.frame.minY, accuracy: 1, "chapters 1 and 2 share a row", file: file, line: line)
        XCTAssertGreaterThan(two.frame.minX, one.frame.maxX, "the grid fills left to right", file: file, line: line)
    }

    func testSwitchShowsGridAndBack() {
        launch()
        XCTAssertTrue(layoutSwitch.waitForExistence(slow: 10), "No Chapter Layout button")
        XCTAssertEqual(layoutSwitch.value as? String, "List")
        scrollToChapters()
        layoutSwitch.tap()
        XCTAssertEqual(layoutSwitch.value as? String, "Grid")
        assertGrid()
        snapshot("chapter-grid-light")

        layoutSwitch.tap()
        XCTAssertEqual(layoutSwitch.value as? String, "List")
        let one = app.buttons["chapter.7-1"], two = app.buttons["chapter.7-2"]
        XCTAssertGreaterThan(two.frame.minY, one.frame.minY, "back to one row per chapter")
    }

    /// Volumes: a grid under each volume header.
    func testGridUnderVolumes() {
        launch(["-demoVolumes", "-demoChapterGrid"])
        scrollToChapters()
        XCTAssertTrue(app.descendants(matching: .any)["series.volume.volume-1-0"].exists, "No Volume 1 header")
        assertGrid()
        snapshot("chapter-grid-volumes")
    }

    func testGridInDark() {
        launch(["-demoChapterGrid", "-uiTestingAppearance", "dark"])
        scrollToChapters()
        assertGrid()
        snapshot("chapter-grid-dark")
    }

    /// Sideways (iPad shows the page in its reading column).
    func testGridLandscape() {
        defer { XCUIDevice.shared.orientation = .portrait }
        // Turn after launch: a launch resets the window to portrait, and the
        // screenshot then comes out sideways.
        func turn() {
            XCUIDevice.shared.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: 1)
        }
        launch(["-demoChapterGrid"])
        turn()
        scrollToChapters()
        assertGrid()
        snapshot("chapter-grid-landscape")
        launch(["-demoChapterGrid", "-uiTestingAppearance", "dark"])
        turn()
        scrollToChapters()
        snapshot("chapter-grid-landscape-dark")
    }
}
