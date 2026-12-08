import XCTest

/// While annotating, nothing turns the page (John, 2026-12-07;
/// `ReaderSession.pageTurnsLocked`): not the tap zones, a swipe, a key or
/// page turner, or the page-turn timer. These launch without
/// `-annotationFingerDraws`, so on iPad a finger reads as it does next to a
/// real Pencil (it passes through the ink to the reader) and on iPhone it
/// draws. The demo series reads right to left, so a tap on the left or the
/// left arrow goes forward. While annotating the page bar steps aside, so
/// each test turns Annotate off before it reads the page number: a turn
/// that slipped through would show there.
final class AnnotatingHoldsPageUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
        expectPage("1 / 6")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    private func setAnnotating(_ on: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(timeout: 5), "No Annotate button:\n\(app.debugDescription)",
                      file: file, line: line)
        if (annotate.label == "Stop Annotating") != on { annotate.tap() }
        let want = on ? "Stop Annotating" : "Annotate"
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", want), object: annotate)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed, "Annotate didn't turn \(on ? "on" : "off")",
                       file: file, line: line)
    }

    /// Taps in both side zones and swipes both ways, spaced so no two make
    /// a double tap.
    private func tapsAndSwipes() {
        for x in [0.1, 0.9, 0.1, 0.9] as [CGFloat] {
            point(x, 0.5).tap()
            usleep(500_000)
        }
        point(0.85, 0.5).press(forDuration: 0.05, thenDragTo: point(0.15, 0.5))
        usleep(500_000)
        point(0.15, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.5))
        usleep(500_000)
        // A fast flick, the way a page is usually swiped.
        point(0.8, 0.45).press(forDuration: 0.01, thenDragTo: point(0.3, 0.45),
                               withVelocity: .fast, thenHoldForDuration: 0)
        sleep(1)
    }

    private func checkTapsAndSwipesHoldThePage() {
        setAnnotating(true)
        tapsAndSwipes()
        setAnnotating(false)
        expectPage("1 / 6")
        // Annotate off: no ink touch is left down (it would keep the
        // reader's taps and swipes off), and the same tap turns again.
        let status = element("reader.annotations.status")
        let up = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'ink touch up'"), object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [up], timeout: 5), .completed,
                       "An ink touch stayed down: \(status.exists ? (status.value as? String ?? "") : "<no status>")")
        sleep(1)
        point(0.1, 0.5).tap()
        expectPage("2 / 6")
    }

    func testTapZonesAndSwipesDontTurnWhileAnnotating() {
        launch()
        checkTapsAndSwipesHoldThePage()
    }

    func testTapZonesAndSwipesDontTurnWhileAnnotatingSideways() {
        launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        checkTapsAndSwipesHoldThePage()
    }

    /// Arrows, Space and Page Down (keyboards, page turners and pedals).
    func testKeysDontTurnWhileAnnotating() {
        launch()
        setAnnotating(true)
        for key in [XCUIKeyboardKey.leftArrow.rawValue, XCUIKeyboardKey.rightArrow.rawValue,
                    XCUIKeyboardKey.leftArrow.rawValue, XCUIKeyboardKey.space.rawValue, "\u{21DF}"] {
            app.typeKey(key, modifierFlags: [])
            usleep(400_000)
        }
        setAnnotating(false)
        expectPage("1 / 6")
        // The reader takes the keys back from the ink canvas: one press,
        // one page (a press caught mid-handover once ran on to page 3).
        app.typeKey(XCUIKeyboardKey.leftArrow.rawValue, modifierFlags: [])
        expectPage("2 / 6")
        sleep(1)
        expectPage("2 / 6")
    }

    /// The page-turn timer stops when Annotate turns on and doesn't turn
    /// the page while it's on.
    func testPageTimerStopsWhileAnnotating() {
        launch()
        let play = element("reader.chrome.play")
        XCTAssertTrue(play.waitForExistence(timeout: 5), "No Play button:\n\(app.debugDescription)")
        play.tap()
        setAnnotating(true)
        // Longer than the default interval (8 s, `WebtoonAutoScroll.pageSeconds`).
        sleep(11)
        setAnnotating(false)
        expectPage("1 / 6")
    }
}
