import XCTest

/// The paged reader's swipe to turn on iPhone and iPad (MangaCore
/// `PageSwipe`, John 2026-12-05): the spread sliding in touches the one
/// sliding out, no gap where art meets art (John 2026-12-06, 2026-12-13;
/// blank margins keep their space), and quick swipes back to back
/// each turn a page. On the right-to-left demo series forward is a swipe
/// to the right. Run on iPhone, iPad and iPad mini, upright and sideways:
/// each test attaches a screenshot of the spread held mid-swipe.
final class PageSwipeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDirectionCueOff", "1"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")",
                       file: file, line: line)
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Held mid-swipe both ways, in both orientations: the neighbor's
    /// picture starts where the current one's ends (no gap, no overlap),
    /// even when a page is narrower than the screen (iPad, sideways), and
    /// the two are on one line. On one side the neighbor is the chapter
    /// card, which counts as the whole screen.
    func testNeighborTouchesTheCurrentSpread() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            for hold in [-150, 150] {
                XCUIDevice.shared.orientation = orientation
                launch(["-uiTestingSwipeHold", "\(hold)"])
                let current = element("reader.slot.current")
                let neighbor = element("reader.slot.neighbor")
                XCTAssertTrue(neighbor.waitForExistence(slow: 5),
                              "No neighbor drawn mid-swipe:\n\(app.debugDescription)")
                // The pages' edges are measured just after they load.
                let (a, b, gap) = heldFrames(hold, until: { abs($0) <= 0.5 })
                XCTAssertEqual(gap, 0, accuracy: 0.5, "Gap \(gap) pt, \(orientation.rawValue) hold \(hold)")
                XCTAssertEqual(a.size.height, b.size.height, accuracy: 0.5)
                XCTAssertEqual(a.minY, b.minY, accuracy: 0.5)
                // The current picture moved with the hold: it starts at or
                // inside its screen, which starts at the hold.
                XCTAssertGreaterThanOrEqual(a.minX, CGFloat(hold) - 0.5)
                XCTAssertGreaterThan(a.width, 0)
                attachScreenshot("mid-swipe \(orientation == .portrait ? "upright" : "sideways") \(hold)")
                app.terminate()
            }
        }
    }

    /// Frames of the current and neighbor pictures held mid-swipe and the
    /// space between them, polled for up to 3 s until `done` holds.
    private func heldFrames(_ hold: Int, until done: (CGFloat) -> Bool) -> (CGRect, CGRect, CGFloat) {
        let deadline = Date().addingTimeInterval(3 * ciSlow)
        while true {
            let a = element("reader.slot.current").frame, b = element("reader.slot.neighbor").frame
            let gap = hold < 0 ? b.minX - a.maxX : a.minX - b.maxX
            if done(gap) || Date() > deadline { return (a, b, gap) }
            usleep(100_000)
        }
    }

    /// Pages with blank margins at their sides keep the space beside them
    /// mid-swipe, sideways where pages are narrower than the screen (John,
    /// 2026-12-13: seamless only where the art meets at the edge).
    func testBlankMarginsKeepTheirSpace() {
        XCUIDevice.shared.orientation = .landscapeLeft
        for hold in [-150, 150] {
            launch(["-readerDemoMargins", "1", "-uiTestingSwipeHold", "\(hold)"])
            XCTAssertTrue(element("reader.slot.neighbor").waitForExistence(slow: 5),
                          "No neighbor drawn mid-swipe:\n\(app.debugDescription)")
            let (a, _, gap) = heldFrames(hold, until: { $0 > 1 })
            // The neighbor's chapter card counts as the whole screen; a page
            // beside it still leaves the current page's own space.
            XCTAssertGreaterThan(gap, 1, "Pages joined across blank margins, hold \(hold)")
            XCTAssertLessThan(a.width, app.windows.firstMatch.frame.width - 1)
            attachScreenshot("margins mid-swipe sideways \(hold)")
            app.terminate()
        }
    }

    /// Four quick flicks one after another turn four pages: none is lost
    /// to the slide of the one before (John, 2026-12-05).
    func testQuickFlicksEachTurn() {
        launch()
        expectPage("1 / 6")
        for _ in 0..<4 {
            point(0.25, 0.5).press(forDuration: 0.01, thenDragTo: point(0.7, 0.5),
                                   withVelocity: .fast, thenHoldForDuration: 0)
        }
        expectPage("5 / 6")
        // And back.
        for _ in 0..<2 {
            point(0.7, 0.5).press(forDuration: 0.01, thenDragTo: point(0.25, 0.5),
                                  withVelocity: .fast, thenHoldForDuration: 0)
        }
        expectPage("3 / 6")
    }

    /// A page still sliding in, caught and dragged slowly on the same way or
    /// let go where it is, lands. It never goes back to the page before.
    func testCaughtPageLands() {
        for (x, y) in [(0.6, 0.5), (0.5, 0.6)] {
            launch(["-readerStartPage", "2", "-uiTestingSwipeHold", "-200"])
            XCTAssertTrue(element("reader.slot.neighbor").waitForExistence(slow: 5))
            point(0.5, 0.5).press(forDuration: 0.05, thenDragTo: point(x, y),
                                   withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
            XCTAssertFalse(element("reader.slot.neighbor").exists, "The page didn't land")
            expectPage("3 / 6")
            app.terminate()
        }
    }

    /// A tap from one half of a split wide page to the other slides the
    /// picture across (John, 2026-12-21) and lands on the other half; a
    /// second quick tap turns on past it, none lost. The demo's page 4 is wide.
    func testTapSlidesBetweenHalves() {
        launch(["-readerLayout", "single", "-readerSplitWide", "YES", "-readerStartPage", "3"])
        XCTAssertTrue(element("reader.page.3.right").waitForExistence(slow: 5))
        point(0.1, 0.5).tap() // right to left: the left side is the next page
        expectResting(half: "left")
        expectPage("4 / 6")
        point(0.9, 0.5).tap()
        point(0.9, 0.5).tap()
        expectPage("3 / 6")
    }

    /// A slow sideways drag on a split wide page pans the whole page with the
    /// finger and stays where it's let go (John, 2026-12-21). A press then
    /// finishes the move: Previous back to the half it started on, Next on
    /// to the other half, without leaving the page.
    func testDragPansAcrossHalvesAndStays() {
        launch(["-readerLayout", "single", "-readerSplitWide", "YES", "-readerStartPage", "3"])
        XCTAssertTrue(element("reader.page.3.right").waitForExistence(slow: 5))
        let width = app.windows.firstMatch.frame.width
        let current = element("reader.slot.current")
        for (press, half) in [(CGFloat(0.9), "right"), (0.1, "left")] {
            // Right to left: dragging right brings in the page's left half.
            point(0.3, 0.5).press(forDuration: 0.05, thenDragTo: point(0.6, 0.5),
                                  withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
            XCTAssertGreaterThan(current.frame.minX, width * 0.2, "The page didn't stay where it was let go")
            attachScreenshot("panned part way, then \(half)")
            point(press, 0.5).tap()
            expectResting(half: half)
            expectPage("4 / 6")
        }
    }

    /// The split wide page 4 (right to left) has come to rest on `half`:
    /// the current half's picture is on screen and the other half is drawn
    /// beside it, joined at the fold (the left half on the left).
    private func expectResting(half: String, file: StaticString = #filePath, line: UInt = #line) {
        let width = app.windows.firstMatch.frame.width
        let deadline = Date().addingTimeInterval(5 * ciSlow)
        var a = CGRect.zero, b = CGRect.zero
        while Date() < deadline {
            a = element("reader.slot.current").frame
            b = element("reader.slot.neighbor").frame
            let beside = half == "right" ? abs(b.maxX - a.minX) <= 1 : abs(b.minX - a.maxX) <= 1
            if a.minX >= -1, a.maxX <= width + 1, beside { return }
            usleep(100_000)
        }
        XCTFail("Not at rest on the \(half) half: current \(a), other half \(b)", file: file, line: line)
    }

    /// Screenshots for a look (IOS-95): a split page at rest and panned a
    /// little, upright and sideways, Light and Dark. Sideways the other half
    /// shows in the margin beside this one, joined at the fold.
    func testSplitPageLooks() {
        for appearance in ["light", "dark"] {
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                launch(["-readerLayout", "single", "-readerSplitWide", "YES", "-readerStartPage", "3",
                        "-uiTestingAppearance", appearance])
                XCTAssertTrue(element("reader.page.3.right").waitForExistence(slow: 5))
                let name = "\(appearance) \(orientation == .portrait ? "upright" : "sideways")"
                sleep(1)
                attachScreenshot("split at rest, \(name)")
                let width = app.windows.firstMatch.frame.width
                point(0.4, 0.5).press(forDuration: 0.05, thenDragTo: point(0.55, 0.5),
                                      withVelocity: .slow, thenHoldForDuration: 0.3)
                sleep(1)
                XCTAssertGreaterThan(element("reader.slot.current").frame.minX, width * 0.08, name)
                attachScreenshot("split panned, \(name)")
                app.terminate()
            }
        }
    }

    /// A short slow drag springs back and doesn't turn; a slow drag past a
    /// fifth of the width does.
    func testSlowDragTurnsOnlyPastTheDistance() {
        launch()
        expectPage("1 / 6")
        point(0.4, 0.5).press(forDuration: 0.05, thenDragTo: point(0.5, 0.5),
                              withVelocity: .slow, thenHoldForDuration: 0.1)
        sleep(1)
        expectPage("1 / 6")
        XCTAssertFalse(element("reader.slot.neighbor").exists, "The spread didn't settle back")
        point(0.3, 0.5).press(forDuration: 0.05, thenDragTo: point(0.7, 0.5),
                              withVelocity: .slow, thenHoldForDuration: 0.1)
        expectPage("2 / 6")
    }
}
