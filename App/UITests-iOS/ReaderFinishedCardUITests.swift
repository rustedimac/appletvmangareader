import XCTest

/// iPhone and iPad: turning past a chapter's last page shows the
/// chapter-finished card (the Look): one dark card near the bottom with the
/// 。 ring, "<chapter> finished", "Chapter 1 of 3" and Next, which works at
/// once while the ring still draws. After the last chapter the button
/// closes the reader instead.
final class ReaderFinishedCardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }

    private func launch(chapter: Int) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-completionSeed", "7",
                               "-readerLayout", "single", "-readerDirection", "leftToRight",
                               "-readerStartChapter", "\(chapter)", "-readerStartPage", "99"]
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15), "No reader:\n\(app.debugDescription)")
    }

    /// Forward is a tap on the right third (left to right, Right and Left zones).
    private func turnForward() {
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testChapterFinishedCardAndNext() {
        launch(chapter: 1)
        turnForward()
        let card = element("reader.transition")
        XCTAssertTrue(card.waitForExistence(timeout: 5), "No chapter-finished card:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.finished.title").label, "Chapter 1 finished")
        XCTAssertEqual(element("reader.finished.position").label, "Chapter 1 of 3")
        let next = element("reader.finished.next")
        XCTAssertEqual(next.label, "Next: Chapter 2")

        // Near the bottom, 14 pt in from the sides on iPhone, at most 420 pt
        // wide elsewhere; the button is a full 44 pt target.
        let frame = card.frame
        let screen = window.frame
        XCTAssertEqual(screen.maxY - frame.maxY, 40, accuracy: 1.5, "40 pt above the bottom: \(frame)")
        if screen.width < 440 {
            XCTAssertEqual(frame.minX - screen.minX, 14, accuracy: 1, "14 pt from the side: \(frame)")
            XCTAssertEqual(screen.maxX - frame.maxX, 14, accuracy: 1, "14 pt from the side: \(frame)")
        } else {
            XCTAssertLessThanOrEqual(frame.width, 420.5)
            XCTAssertEqual(frame.midX, screen.midX, accuracy: 1, "centred: \(frame)")
        }
        XCTAssertGreaterThanOrEqual(next.frame.height, 44)
        // The motion is over by now: the still ring for the screenshot.
        sleep(2)
        shot("chapter-finished")

        // Next works at once and opens the next chapter's first page.
        next.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "Next didn't leave the card")
        let pageNumber = element("reader.chrome.pageNumber")
        if !pageNumber.waitForExistence(timeout: 3) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(pageNumber.waitForExistence(timeout: 5))
        XCTAssertTrue(pageNumber.label.hasPrefix("1 / "), "got \(pageNumber.label)")
    }

    func testNextWorksWhileTheRingDraws() {
        launch(chapter: 1)
        turnForward()
        let next = element("reader.finished.next")
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        // No wait for the 1.3 s motion.
        next.tap()
        XCTAssertTrue(element("reader.transition").waitForNonExistence(timeout: 5), "Next waited for the motion")
    }

    /// With the page timer on, the card holds a few seconds (the ring's
    /// motion and a second more), then the next chapter opens, still
    /// playing (John, 2026-12-13).
    func testPageTimerGoesOnPastTheCard() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-completionSeed", "7", "-readerTimerSpeed", "9",
                               "-readerLayout", "single", "-readerDirection", "leftToRight",
                               "-readerStartChapter", "1", "-readerStartPage", "5"]
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        element("reader.chrome.play").tap()
        let card = element("reader.transition")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the timer should turn onto the card")
        sleep(2)
        XCTAssertTrue(card.exists, "the card should stay while its ring plays")
        XCTAssertTrue(card.waitForNonExistence(timeout: 8), "the timer should go on past the card")
        let pageNumber = element("reader.chrome.pageNumber")
        if !pageNumber.waitForExistence(timeout: 3) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(pageNumber.waitForExistence(timeout: 5))
        XCTAssertTrue(pageNumber.label.hasPrefix("1 / "), "got \(pageNumber.label)")
        XCTAssertTrue(element("reader.paged.pageTimer").exists || element("reader.chrome.play").label == "Pause",
                      "the timer should carry on in the next chapter")
    }

    func testSeriesFinishedCardClosesTheReader() {
        launch(chapter: 3)
        turnForward()
        XCTAssertTrue(element("reader.transition").waitForExistence(timeout: 5),
                      "No card after the last chapter:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.finished.title").label, "Chapter 3 finished")
        XCTAssertEqual(element("reader.finished.position").label, "Chapter 3 of 3")
        let close = element("reader.finished.next")
        XCTAssertEqual(close.label, "Close Reader")
        sleep(2)
        shot("series-finished")
    }
}
