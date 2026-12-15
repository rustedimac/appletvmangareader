import XCTest

/// Apple TV's always-on chapter progress bar (`ReaderProgressStripTV`): a
/// thin line in the page number's row with the chapter numbers, shown while
/// nothing else is up. What a tap shows (page number, title, hint) and the
/// options replace it; it never takes focus, stays inside the safe area and
/// clear of the page timer's ring. UI tests keep the page number up unless
/// `-readerHUDOnTap`, so every launch here passes it. The demo reads right
/// to left, so Left turns forward.
final class ReaderProgressStripUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerHUDOnTap", "-readerLayout", "single"] + extra
        app.launch()
        let reader = element(extra.contains("webtoon") ? "reader.webtoon" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Reader did not appear")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var strip: XCUIElement { element("reader.progressStrip") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 5,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    func testBarFollowsThePagesInsideTheSafeArea() {
        launch()
        XCTAssertTrue(strip.waitForExistence(timeout: 10), "No progress bar:\n\(app.debugDescription)")
        XCTAssertEqual(strip.label, "Chapter 1")
        wait(strip, "value == '17 percent'")
        XCTAssertFalse(strip.hasFocus, "The bar took focus")

        // 80 pt from the sides, 60 pt from the bottom (TV title-safe area).
        let screen = app.windows.firstMatch.frame
        let f = strip.frame
        XCTAssertGreaterThanOrEqual(f.minX, 80 - 1)
        XCTAssertLessThanOrEqual(f.maxX, screen.maxX - 80 + 1)
        XCTAssertLessThanOrEqual(f.maxY, screen.maxY - 60 + 1)
        XCTAssertGreaterThan(f.minY, screen.maxY - 160, "The bar is not at the bottom")

        // A turn moves it on.
        remote.press(.left)
        wait(strip, "value == '33 percent'")
    }

    func testPageNumberAndOptionsReplaceIt() {
        launch(["-readerHUDPinned"])
        XCTAssertTrue(element("reader.hud.hint").waitForExistence(timeout: 10))
        XCTAssertFalse(strip.exists, "The bar showed under the page number")
        // Menu takes the overlay away: the bar comes back.
        remote.press(.menu)
        wait(element("reader.hud.hint"), "exists == false")
        XCTAssertTrue(strip.waitForExistence(timeout: 3), "No bar after the overlay went")
        XCTAssertTrue(element("reader.paged").exists, "Menu closed the reader")

        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        wait(strip, "exists == false")
        remote.press(.menu)
        wait(element("reader.menu"), "exists == false")
        XCTAssertTrue(strip.waitForExistence(timeout: 3), "No bar after the options closed")
    }

    func testPageTimerRingKeepsClear() {
        launch()
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        remote.press(.playPause)
        let ring = element("reader.paged.pageTimer")
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "No page timer")
        XCTAssertTrue(strip.exists, "The bar went with the page timer")
        XCTAssertFalse(ring.frame.intersects(strip.frame), "Ring \(ring.frame) on the bar \(strip.frame)")
        remote.press(.playPause)
    }

    func testVerticalReaderShowsItToo() {
        launch(["-readerMode", "webtoon"])
        XCTAssertTrue(strip.waitForExistence(timeout: 10), "No bar in the vertical reader")
    }

    func testOffForTheSeriesAndTheOptionsTurnItOn() {
        launch(["-readerProgressStripOff", "1"])
        wait(element("reader.paged"), "exists == true")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(strip.exists, "Turned off, the bar still showed")

        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        let menu = MenuRowDriver(app: app, prefix: "reader.menu")
        // Page Display may still be closed.
        if !menu.item("progressStrip").exists { menu.press("section.display") }
        menu.expectValue("progressStrip", "Off")
        menu.setToggle("progressStrip", on: true)
        remote.press(.menu)
        wait(element("reader.menu"), "exists == false")
        XCTAssertTrue(strip.waitForExistence(timeout: 3), "Turned on, no bar")
    }

    /// Pictures for a look (docs/TESTING_GUIDE.md): right to left and left
    /// to right, over a white page, the last chapter and the vertical
    /// reader, with the page timer running, in Light and in Dark.
    func testScreenshots() {
        for appearance in ["light", "dark"] {
            for (name, extra) in [("rightToLeft", [String]()),
                                  ("leftToRight", ["-readerDirection", "leftToRight"]),
                                  ("whitePage", ["-readerDemoMargins", "1"]),
                                  ("lastChapter", ["-readerStartChapter", "99"]),
                                  ("vertical", ["-readerMode", "webtoon"])] {
                launch(["-uiTestingAppearance", appearance] + extra)
                XCTAssertTrue(strip.waitForExistence(timeout: 10), name)
                remote.press(extra.contains("leftToRight") ? .right : .left)
                sleep(1)
                shoot("\(appearance)-\(name)")
                if name == "rightToLeft" {
                    remote.press(.playPause)
                    sleep(2)
                    shoot("\(appearance)-\(name)-pageTimer")
                }
                app.terminate()
            }
        }
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
