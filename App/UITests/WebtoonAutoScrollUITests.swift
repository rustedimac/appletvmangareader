import XCTest

/// Webtoon auto-scroll on the demo series (`-readerDemo -readerMode
/// webtoon`): Play/Pause starts and stops it (Menu stops it too), up/down
/// change its named speed while it runs, and the speed is in the reader
/// options, which a Play/Pause hold opens.
/// Game controller buttons can't be pressed from XCUITest; their mapping is
/// covered by `GamepadMappingTests` in MangaCore.
final class WebtoonAutoScrollUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", "webtoon"]
        app.launch()
        XCTAssertTrue(indicator.waitForExistence(timeout: 15), "webtoon reader didn't open")
        wait(strip, "value BEGINSWITH 'focused'")
    }

    private var indicator: XCUIElement { app.staticTexts["reader.webtoon.indicator"] }
    private var strip: XCUIElement { element("reader.webtoon.strip") }
    private var badge: XCUIElement { element("reader.webtoon.autoScroll") }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private func menuItem(_ id: String) -> XCUIElement { element("reader.menu.\(id)") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 5,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format); value=\(String(describing: element.exists ? element.value : nil)) label=\(element.exists ? element.label : "<missing>")",
                       file: file, line: line)
    }

    /// The strip's scroll offset, from its accessibility value.
    private var offset: Int {
        let value = strip.value as? String ?? ""
        guard let range = value.range(of: "offset=") else { return -1 }
        return Int(value[range.upperBound...].prefix { $0.isNumber || $0 == "-" }) ?? -1
    }

    // MARK: Tests

    func testPlayPauseStartsAndStopsAutoScroll() {
        XCTAssertFalse(badge.exists)
        let start = offset
        XCTAssertEqual(start, 0)
        remote.press(.playPause)
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "auto-scroll badge should show")
        XCTAssertEqual(badge.label, "Auto-scroll · Slow")
        XCTAssertFalse(element("reader.menu").exists, "a press plays; only a hold opens the options")
        Thread.sleep(forTimeInterval: 2)
        let moved = offset
        XCTAssertGreaterThan(moved, start + 40, "the strip should move on its own")

        // A click doesn't stop it (Play/Pause does) and doesn't open the menu.
        remote.press(.select)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(badge.exists, "a click leaves auto-scroll running")
        XCTAssertFalse(element("reader.menu").exists)

        remote.press(.playPause)
        wait(badge, "exists == false")
        let stopped = offset
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertLessThanOrEqual(abs(offset - stopped), 1, "the strip stays put once stopped")

        // Menu (Back) stops it too, without closing the reader.
        remote.press(.playPause)
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        remote.press(.menu)
        wait(badge, "exists == false")
        XCTAssertTrue(element("reader.webtoon").exists)
    }

    func testUpAndDownChangeTheSpeedWhileItRuns() {
        remote.press(.playPause)
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        let before = offset
        remote.press(.down)
        wait(badge, "label == 'Auto-scroll · Medium'")
        remote.press(.up)
        Thread.sleep(forTimeInterval: 0.4)
        remote.press(.up)
        wait(badge, "label == 'Auto-scroll · Very Slow'")
        // Speed clicks change the speed; they don't step a screen at a time.
        XCTAssertLessThan(offset - before, 700, "clicks while auto-scrolling should not jump a screen")
    }

    func testMenuShowsAndChangesTheSpeedThenPlayPauseStartsIt() {
        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        let menu = MenuRowDriver(app: app, prefix: "reader.menu")
        menu.expectValue("autoScroll", "Slow")
        menu.pick("autoScroll.5")
        menu.expectValue("autoScroll", "Medium")

        XCTAssertFalse(menuItem("autoScroll.start").exists, "no Start button: Play/Pause starts it")
        remote.press(.menu)
        wait(element("reader.menu"), "exists == false")
        let before = offset
        remote.press(.playPause)
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "Play/Pause starts auto-scroll")
        XCTAssertEqual(badge.label, "Auto-scroll · Medium", "the menu's speed is used")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertGreaterThan(offset, before + 40)
    }

    func testSpeedSetWithTheRemoteShowsInTheMenu() {
        remote.press(.playPause)
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        remote.press(.down)
        wait(badge, "label == 'Auto-scroll · Medium'")
        // Opening the options stops auto-scroll.
        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        wait(badge, "exists == false")
        // The menu shows the speed just set, for this reading (a remote
        // press isn't saved for the profile; the menu's row is).
        XCTAssertEqual(menuItem("autoScroll").value as? String, "Medium")
    }
}
