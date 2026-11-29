import XCTest

/// The arrow that shows for a moment when a book opens, pointing the way it
/// reads (`ReaderDirectionCue`): left for right to left, right for left to
/// right, down for vertical scroll. It fades on its own, goes at once on any
/// remote input, never takes focus, and the Direction Arrow setting (global
/// default, saved per series from the reader options) turns it off.
///
/// UI tests only get the arrow with `-readerDirectionCue`;
/// `-readerDirectionCueSeconds` keeps it up long enough for a slow simulator.
final class ReaderDirectionCueUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String], seconds: Int = 30) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDirectionCue",
                               "-readerDirectionCueSeconds", "\(seconds)"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var cue: XCUIElement { element("reader.directionCue") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 5,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    func testRightToLeftPointsLeftAndAnyPressHidesItAtOnce() {
        launch(["-readerDirection", "rightToLeft", "-readerLayout", "single"])
        XCTAssertTrue(cue.waitForExistence(timeout: 20), "No direction arrow when the book opened")
        XCTAssertEqual(cue.value as? String, "left")
        XCTAssertEqual(cue.label, "Reads right to left")
        // It's a picture, never a focus target.
        XCTAssertFalse(cue.hasFocus)
        XCTAssertTrue(element("reader.paged").exists)

        // The press still turns the page, and the arrow is gone right away
        // (it would otherwise stay 30 s here).
        let indicator = app.staticTexts["reader.pageIndicator"]
        wait(indicator, "label == '1 / 6'", timeout: 10)
        remote.press(.left)
        wait(cue, "exists == false", timeout: 2)
        wait(indicator, "label == '2 / 6'")
    }

    func testLeftToRightPointsRight() {
        launch(["-readerDirection", "leftToRight"])
        XCTAssertTrue(cue.waitForExistence(timeout: 20))
        XCTAssertEqual(cue.value as? String, "right")
        XCTAssertEqual(cue.label, "Reads left to right")
    }

    func testVerticalPointsDown() {
        launch(["-readerMode", "webtoon"])
        XCTAssertTrue(cue.waitForExistence(timeout: 20))
        XCTAssertEqual(cue.value as? String, "down")
        // A swipe-free press (Play/Pause starts auto-scroll) also hides it.
        remote.press(.playPause)
        wait(cue, "exists == false", timeout: 2)
    }

    func testFadesOnItsOwn() {
        launch(["-readerLayout", "single"], seconds: 4)
        XCTAssertTrue(cue.waitForExistence(timeout: 20))
        wait(cue, "exists == false", timeout: 10)
        XCTAssertTrue(element("reader.paged").exists, "the reader stays open")
    }

    func testSettingOffShowsNoArrowAndTheOptionsHaveTheRow() {
        launch(["-readerLayout", "single", "-readerDirectionCueOff", "1"])
        let indicator = app.staticTexts["reader.pageIndicator"]
        wait(indicator, "label == '1 / 6'", timeout: 20)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(cue.exists, "Direction Arrow is off for this series")

        // The row in the reader options saves it for this series.
        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        let menu = MenuRowDriver(app: app, prefix: "reader.menu")
        menu.expectValue("directionCue", "Off")
        menu.setToggle("directionCue", on: true)
        XCTAssertFalse(cue.exists, "turning it on mid-book doesn't replay the arrow")
    }
}
