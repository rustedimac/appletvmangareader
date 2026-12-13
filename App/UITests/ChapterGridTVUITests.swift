import XCTest

/// TV-CHAPTER-GRID: with Chapter Layout on Grid (`-demoChapterGrid`), a
/// series page's chapters are a grid of covers. Down from the buttons
/// reaches the first tile, Right the next one on its row, and the grid
/// fills left to right. Screenshots in Light and Dark.
final class ChapterGridTVUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!

    private func open(appearance: String? = nil) {
        continueAfterFailure = false
        app = XCUIApplication()
        var args = ["-uiTesting", "-demoServers", "-demoChapterGrid", "-uiTestingOpenLink", "series:Demo Kavita:7"]
        if let appearance { args += ["-uiTestingAppearance", appearance] }
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.buttons["series.continue"].waitForExistence(timeout: 15), "the series page didn't open")
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The chapter tile with focus, if any.
    private var focusedTile: XCUIElement? {
        let tile = app.buttons.matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'chapter.'")).firstMatch
        return tile.exists ? tile : nil
    }

    /// Presses Down until a tile has focus (tvOS enters the grid at the
    /// tile nearest the button above), then Left and Up to the first one.
    private func moveDown(to element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<8 where focusedTile == nil {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertNotNil(focusedTile, "Down never reached the grid", file: file, line: line)
        for _ in 0..<6 where !element.hasFocus && focusedTile != nil {
            remote.press(.left)
            Thread.sleep(forTimeInterval: 0.4)
        }
        for _ in 0..<3 where !element.hasFocus {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(element.hasFocus, "\(element.identifier) never took focus", file: file, line: line)
    }

    func testGridFocusAndLayout() {
        open(appearance: "light")
        let one = app.buttons["chapter.7-1"], two = app.buttons["chapter.7-2"]
        XCTAssertTrue(app.buttons["series.chapterLayout"].waitForExistence(timeout: 10), "No Chapter Layout button")
        XCTAssertEqual(app.buttons["series.chapterLayout"].value as? String, "Grid")
        moveDown(to: one)
        XCTAssertTrue(two.exists)
        XCTAssertEqual(one.frame.midY, two.frame.midY, accuracy: 40, "chapters 1 and 2 share a row")
        XCTAssertGreaterThan(two.frame.minX, one.frame.minX, "the grid fills left to right")
        snapshot("tv-chapter-grid-light")
        remote.press(.right)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(two.hasFocus, "Right goes to the next chapter")
    }

    func testGridInDark() {
        open(appearance: "dark")
        let one = app.buttons["chapter.7-1"]
        XCTAssertTrue(one.waitForExistence(timeout: 10))
        moveDown(to: one)
        snapshot("tv-chapter-grid-dark")
    }
}
