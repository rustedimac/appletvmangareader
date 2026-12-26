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

    /// A folding iPhone held open wide: the series on the left of the fold,
    /// its chapters on the right (`SeriesDetailView`).
    func testTwoPanesAtTheFold() {
        launch(["-uiTestingFold", "flat"])
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(layoutSwitch.waitForExistence(slow: 10), "No Chapters line")
        sleep(1)
        snapshot("series-two-panes")
        let fold = app.windows.firstMatch.frame.midX
        XCTAssertLessThanOrEqual(app.buttons["series.title"].frame.maxX, fold)
        XCTAssertLessThanOrEqual(app.buttons["series.continue"].frame.maxX, fold)
        let chapter = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.7-'")).firstMatch
        XCTAssertTrue(chapter.waitForExistence(slow: 5), "No chapters beside the header")
        XCTAssertGreaterThanOrEqual(chapter.frame.minX, fold)
    }

    /// Turning a folding iPhone swaps one column for two panes: the chapters
    /// stay where they were, as rows and as a grid.
    func testTurningKeepsTheChapter() {
        defer { XCUIDevice.shared.orientation = .portrait }
        for layout in [[], ["-demoChapterGrid"]] {
            launch(["-uiTestingFold", "flat", "-demoLongSeries", "60"] + layout)
            XCTAssertTrue(layoutSwitch.waitForExistence(slow: 10), "No Chapters line")
            for _ in 0..<3 { app.swipeUp() }
            sleep(1)
            let bar = app.navigationBars.firstMatch.frame.maxY
            let chapters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.7-'")).allElementsBoundByIndex
            guard let id = chapters.first(where: { $0.frame.minY >= bar })?.identifier else { return XCTFail("No chapters") }
            XCTAssertNotEqual(id, "chapter.7-1", "The page didn't scroll")
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            snapshot("series-turned \(layout)")
            let chapter = app.buttons[id]
            XCTAssertTrue(chapter.exists && chapter.isHittable, "\(id) isn't on screen after the turn")
            XCTAssertGreaterThanOrEqual(chapter.frame.minX, app.windows.firstMatch.frame.midX)
        }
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
