import XCTest

/// iPhone and iPad: the card at either end of a chapter (IOS-68). The same
/// dark card near the bottom at both ends: the 。 ring, "<chapter>
/// finished" and "Chapter 1 of 3" at the end; "Start of <chapter>" at the
/// start; then the chapter on the other side, with an arrow on the side of
/// the screen it lies on (a right-to-left book's next chapter is to the
/// left). Turning the page opens it, at once, while the ring still draws.
/// With nothing on the other side: Close Reader. The top bar has no
/// Bookmark, Annotate or Options on the card (John, 2026-12-14).
final class ReaderChapterCardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }
    private var card: XCUIElement { element("reader.transition") }

    /// `cover`: the reader in a full-screen cover, as the app shows it, so
    /// Close Reader has somewhere to go back to.
    private func launch(chapter: Int, page: Int, rightToLeft: Bool = false, cover: Bool = false,
                        upNext: String? = nil, moveOnAfter: Int? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-completionSeed", "7",
                               "-readerLayout", "single",
                               "-readerDirection", rightToLeft ? "rightToLeft" : "leftToRight",
                               "-readerStartChapter", "\(chapter)", "-readerStartPage", "\(page)"]
            + (cover ? ["-readerDemoCover"] : [])
            + (upNext.map { ["-readerDemoUpNext", $0] } ?? [])
            + (moveOnAfter.map { ["-readerDemoMoveOnAfter", "\($0)"] } ?? [])
        app.launch()
        if cover {
            // As the chapter-open speed tests do: open the cover by hand.
            XCTAssertTrue(element("demo.openReader").waitForExistence(slow: 15))
            if !element("reader.paged").waitForExistence(slow: 2) { element("demo.openReader").tap() }
        }
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "No reader:\n\(app.debugDescription)")
    }

    /// A tap on the side third of the screen (Right and Left zones): the
    /// right turns forward left to right, the left right to left.
    private func tap(left: Bool) {
        window.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.1 : 0.9, dy: 0.5)).tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The card sits 40 pt above the bottom, 14 pt in from the sides on
    /// iPhone and at most 420 pt wide elsewhere, the same at both ends.
    private func expectCardPlacement(file: StaticString = #filePath, line: UInt = #line) {
        let frame = card.frame
        let screen = window.frame
        XCTAssertEqual(screen.maxY - frame.maxY, 40, accuracy: 1.5, "40 pt above the bottom: \(frame)", file: file, line: line)
        if screen.width < 440 {
            XCTAssertEqual(frame.minX - screen.minX, 14, accuracy: 1, "14 pt from the side: \(frame)", file: file, line: line)
            XCTAssertEqual(screen.maxX - frame.maxX, 14, accuracy: 1, "14 pt from the side: \(frame)", file: file, line: line)
        } else {
            XCTAssertLessThanOrEqual(frame.width, 420.5, file: file, line: line)
            XCTAssertEqual(frame.midX, screen.midX, accuracy: 1, "centred: \(frame)", file: file, line: line)
        }
    }

    /// Shows the bars (a tap in the middle) and checks the top bar holds
    /// Close and the title only.
    private func expectBareTopBar(file: StaticString = #filePath, line: UInt = #line) {
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 2) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No top bar:\n\(app.debugDescription)", file: file, line: line)
        for id in ["reader.chrome.bookmark", "reader.chrome.annotate", "reader.chrome.options"] {
            XCTAssertFalse(element(id).exists, "\(id) should be gone on the chapter card", file: file, line: line)
        }
    }

    private func expectFirstPage(file: StaticString = #filePath, line: UInt = #line) {
        let pageNumber = element("reader.chrome.pageNumber")
        if !pageNumber.waitForExistence(slow: 3) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        }
        XCTAssertTrue(pageNumber.waitForExistence(slow: 5), file: file, line: line)
        XCTAssertTrue(pageNumber.label.hasPrefix("1 / "), "got \(pageNumber.label)", file: file, line: line)
    }

    func testChapterFinishedCardLeftToRight() {
        launch(chapter: 1, page: 99)
        tap(left: false)
        XCTAssertTrue(card.waitForExistence(slow: 5), "No chapter-finished card:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.finished.title").label, "Chapter 1 finished")
        XCTAssertEqual(element("reader.finished.position").label, "Chapter 1 of 3")
        let next = element("reader.transition.target")
        XCTAssertEqual(next.label, "Next: Chapter 2")
        // A signpost, not a button (so no 44 pt target to check).
        XCTAssertFalse(app.buttons["reader.transition.target"].exists, "the next chapter isn't a button")
        XCTAssertFalse(element("reader.finished.close").exists)
        expectCardPlacement()
        expectBareTopBar()
        // The motion is over by now: the still ring for the screenshot.
        sleep(2)
        shot("chapter-finished-ltr")

        // Turning on from the card opens the next chapter's first page.
        tap(left: false)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5 * ciSlow), "Turning didn't leave the card")
        expectFirstPage()
    }

    func testChapterFinishedCardRightToLeft() {
        launch(chapter: 1, page: 99, rightToLeft: true)
        tap(left: true)
        XCTAssertTrue(card.waitForExistence(slow: 5), "No chapter-finished card:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.finished.title").label, "Chapter 1 finished")
        XCTAssertEqual(element("reader.transition.target").label, "Next: Chapter 2")
        expectCardPlacement()
        sleep(2)
        shot("chapter-finished-rtl")
        // Right to left, the next chapter is to the left.
        tap(left: true)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5 * ciSlow), "Turning left didn't leave the card")
        expectFirstPage()
    }

    /// Back from a chapter's first page: the same card in the same place,
    /// no ring, and the previous chapter on the side it lies on.
    func testStartCardMatchesTheEndCard() {
        for rightToLeft in [false, true] {
            launch(chapter: 2, page: 0, rightToLeft: rightToLeft)
            // Backward: left in a left-to-right book, right in a right-to-left one.
            tap(left: !rightToLeft)
            XCTAssertTrue(card.waitForExistence(slow: 5), "No start card:\n\(app.debugDescription)")
            XCTAssertEqual(element("reader.finished.title").label, "Start of Chapter 2")
            XCTAssertEqual(element("reader.finished.position").label, "Chapter 2 of 3")
            XCTAssertEqual(element("reader.transition.target").label, "Previous: Chapter 1")
            expectCardPlacement()
            expectBareTopBar()
            shot(rightToLeft ? "chapter-start-rtl" : "chapter-start-ltr")
            tap(left: !rightToLeft)
            XCTAssertTrue(card.waitForNonExistence(timeout: 5 * ciSlow), "Turning back didn't leave the card")
            app.terminate()
        }
    }

    /// Turning works at once, while the ring still draws.
    func testTurningWorksWhileTheRingDraws() {
        launch(chapter: 1, page: 99)
        tap(left: false)
        XCTAssertTrue(element("reader.transition.target").waitForExistence(slow: 5))
        // No wait for the 1.3 s motion.
        tap(left: false)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5 * ciSlow), "Turning waited for the motion")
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
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15))
        element("reader.chrome.play").tap()
        XCTAssertTrue(card.waitForExistence(slow: 10), "the timer should turn onto the card")
        sleep(2)
        XCTAssertTrue(card.exists, "the card should stay while its ring plays")
        XCTAssertTrue(card.waitForNonExistence(timeout: 8 * ciSlow), "the timer should go on past the card")
        expectFirstPage()
        XCTAssertTrue(element("reader.paged.pageTimer").exists || element("reader.chrome.play").label == "Pause",
                      "the timer should carry on in the next chapter")
    }

    /// A list's Start Reading: after the series' last chapter the card names
    /// the list's next series, and turning past it opens that series at its
    /// first chapter (John, 2026-12-15).
    func testLastChapterInAListMovesOnToTheNextSeries() {
        launch(chapter: 3, page: 99, upNext: "Second Series")
        tap(left: false)
        XCTAssertTrue(card.waitForExistence(slow: 5), "No card after the last chapter:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.finished.title").label, "Chapter 3 finished")
        XCTAssertEqual(element("reader.transition.target").label, "Next Series: Second Series")
        XCTAssertFalse(element("reader.transition.none").exists)
        XCTAssertFalse(element("reader.finished.close").exists)
        expectCardPlacement()
        sleep(2)
        shot("next-series")
        tap(left: false)
        XCTAssertTrue(card.waitForNonExistence(timeout: 8 * ciSlow), "Turning past the card didn't open the next series")
        expectFirstPage()
        // The bars may be hidden while reading: bring them up, then the
        // title line names the series (on its own or with the chapter).
        let title = element("reader.chrome.title")
        if !title.waitForExistence(timeout: 2) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Second Series")).firstMatch
        XCTAssertTrue(named.waitForExistence(slow: 5), "Not the next series:\n\(app.debugDescription)")
    }

    /// A list that moves on after 1 chapter: chapter 1's end card offers
    /// the next series and Keep Reading, which stays in the series.
    func testListMovingOnAfterAChapterOffersKeepReading() {
        launch(chapter: 1, page: 99, upNext: "Second Series", moveOnAfter: 1)
        tap(left: false)
        XCTAssertTrue(card.waitForExistence(slow: 5), "No card after chapter 1:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.transition.target").label, "Next Series: Second Series")
        let keep = element("reader.transition.keepReading")
        XCTAssertTrue(keep.exists, "No Keep Reading:\n\(app.debugDescription)")
        XCTAssertEqual(keep.label, "Keep Reading Chapter 2")
        XCTAssertGreaterThanOrEqual(keep.frame.height, 44)
        expectCardPlacement()
        sleep(2)
        shot("move-on-keep-reading")
        keep.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 8 * ciSlow), "Keep Reading didn't open the next chapter")
        expectFirstPage()
    }

    /// After the last chapter, and before the first: nothing to turn onto,
    /// so the card says so and offers Close Reader.
    func testEndsOfTheSeriesOfferCloseReader() {
        launch(chapter: 3, page: 99)
        tap(left: false)
        XCTAssertTrue(card.waitForExistence(slow: 5), "No card after the last chapter:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.finished.title").label, "Chapter 3 finished")
        XCTAssertEqual(element("reader.finished.position").label, "Chapter 3 of 3")
        XCTAssertEqual(element("reader.transition.none").label, "No more chapters")
        XCTAssertFalse(element("reader.transition.target").exists)
        let close = element("reader.finished.close")
        XCTAssertEqual(close.label, "Close Reader")
        XCTAssertGreaterThanOrEqual(close.frame.height, 44)
        expectCardPlacement()
        sleep(2)
        shot("series-finished")

        app.terminate()
        launch(chapter: 1, page: 0, cover: true)
        tap(left: true)
        XCTAssertTrue(card.waitForExistence(slow: 5), "No card before the first chapter:\n\(app.debugDescription)")
        XCTAssertEqual(element("reader.finished.title").label, "Start of Chapter 1")
        XCTAssertEqual(element("reader.transition.none").label, "This is the first chapter")
        XCTAssertEqual(element("reader.finished.close").label, "Close Reader")
        expectCardPlacement()
        shot("series-start")
        element("reader.finished.close").tap()
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 5 * ciSlow), "Close Reader didn't close the reader")
        XCTAssertTrue(element("demo.openReader").waitForExistence(slow: 5))
    }
}
