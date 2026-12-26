import XCTest

/// The touch reader on iPhone and iPad (docs/IOS.md §3) on the demo series,
/// which reads right to left: forward is a left tap or a swipe to the right.
final class ReaderTouchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        // A test that failed sideways must not leave the next one sideways.
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        let reader = element(extra.contains("webtoon") ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// Scrolls the reader options until `target` can be tapped: a drag on
    /// the options panel (iOS 27.2 XCUITest can refuse `swipeUp()` on the
    /// options' scroll view with "visible frame is empty"). All of it must
    /// clear the bottom edge: a row peeking in there already counts as hittable.
    private func revealInOptions(_ target: XCUIElement, tries: Int = 10) {
        let panel = element("reader.options.panel").firstMatch
        for _ in 0..<tries
        where !(target.exists && target.isHittable && target.frame.maxY <= window.frame.maxY - 20) {
            let from = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            let to = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
    }
    private var window: XCUIElement { app.windows.firstMatch }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    private func ringPercent(_ timer: XCUIElement) -> Int {
        Int(((timer.value as? String) ?? "").replacingOccurrences(of: "%", with: "")) ?? -1
    }

    /// The page timer on iPhone and iPad: just the ring, in the bottom
    /// trailing corner (John, 2026-12-13). Play pauses it and the next Play
    /// goes on from where it stopped; a page turned by hand while paused
    /// switches it off, so Play starts afresh.
    func testPageTimerRingInTheCornerPausesAndResumes() {
        launch(["-readerLayout", "single"])
        expectPage("1 / 6")
        let play = element("reader.chrome.play")
        let timer = element("reader.paged.pageTimer")
        play.tap()
        XCTAssertTrue(timer.waitForExistence(slow: 5), "No page timer:\n\(app.debugDescription)")
        // The ring alone: a small round plate in the corner, not a badge.
        let ring = timer.frame
        XCTAssertLessThan(ring.width, 40, "the ring alone, no words: \(ring)")
        XCTAssertEqual(ring.width, ring.height, accuracy: 1)
        XCTAssertGreaterThan(ring.midX, window.frame.midX, "trailing side: \(ring)")
        XCTAssertGreaterThan(ring.midY, window.frame.midY, "bottom: \(ring)")
        XCTAssertLessThanOrEqual(ring.maxY, element("reader.chrome.play").frame.minY,
                                 "the ring sits clear of the page bar: \(ring)")
        sleep(4)
        play.tap()
        func shows(_ label: String) -> Bool {
            let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: timer)
            return XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow) == .completed
        }
        XCTAssertTrue(shows("Page timer · Paused"), "Play didn't pause the timer")
        let held = ringPercent(timer)
        XCTAssertGreaterThan(held, 5, "the ring had filled before the pause (Slow is 20 s a page)")
        sleep(3)
        XCTAssertLessThanOrEqual(abs(ringPercent(timer) - held), 1, "a paused ring holds still")
        expectPage("1 / 6")
        play.tap()
        XCTAssertTrue(shows("Page timer · Slow"), "Play didn't resume")
        XCTAssertGreaterThanOrEqual(ringPercent(timer), held, "Play goes on from where it paused, not from empty")
        // Paused, then a page turned by hand: the timer is off.
        play.tap()
        XCTAssertTrue(shows("Page timer · Paused"))
        point(0.1, 0.5).tap() // right to left: the left side is the next page
        expectPage("2 / 6")
        XCTAssertTrue(timer.waitForNonExistence(timeout: 5), "a turn by hand while paused should switch the timer off")
        play.tap()
        XCTAssertTrue(shows("Page timer · Slow"))
        XCTAssertLessThan(ringPercent(timer), held, "after a turn by hand, Play starts the ring afresh")
    }

    /// The arrow that shows which way the book reads (`ReaderDirectionCue`)
    /// points left on the right-to-left demo, lets touches through, and any
    /// touch takes it away at once. Vertical scroll points down.
    func testDirectionArrowShowsAndAnyTouchHidesIt() {
        launch(["-readerDirectionCue", "-readerDirectionCueSeconds", "30"])
        let cue = element("reader.directionCue")
        XCTAssertTrue(cue.waitForExistence(slow: 10), "No direction arrow:\n\(app.debugDescription)")
        XCTAssertEqual(cue.value as? String, "left")
        expectPage("1 / 6")
        // The tap reaches the page underneath (it turns) and hides the arrow.
        point(0.1, 0.5).tap()
        XCTAssertTrue(cue.waitForNonExistence(timeout: 2), "A touch should hide the arrow at once")
        // The turn leaves the controls up (they show when a book opens).
        expectPage("2 / 6")
        XCTAssertTrue(element("reader.chrome").exists, "The turn hid the controls")

        app.terminate()
        launch(["-readerMode", "webtoon", "-readerDirectionCue", "-readerDirectionCueSeconds", "30"])
        XCTAssertTrue(cue.waitForExistence(slow: 10))
        XCTAssertEqual(cue.value as? String, "down")
    }

    func testSwipeTurnsFollowingReadingDirection() {
        launch()
        expectPage("1 / 6")
        // Right to left: dragging the page to the right brings the next one.
        point(0.2, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.5))
        expectPage("2 / 6")
        point(0.85, 0.5).press(forDuration: 0.05, thenDragTo: point(0.2, 0.5))
        expectPage("1 / 6")
    }

    /// A turn leaves the bars as they are (John, 2026-11-30): up after a
    /// tap showed them, through tap and swipe turns, until the next centre
    /// tap; hidden stays hidden.
    func testTurnsLeaveTheControlsAsTheyAre() {
        launch()
        expectPage("1 / 6")
        XCTAssertTrue(element("reader.chrome").exists)
        point(0.1, 0.5).tap()
        expectPage("2 / 6")
        XCTAssertTrue(element("reader.chrome").exists, "A tap turn hid the controls")
        element("reader.paged").swipeRight()
        expectPage("3 / 6")
        XCTAssertTrue(element("reader.chrome").exists, "A swipe turn hid the controls")
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "The centre tap didn't hide them")
        sleep(1)
        point(0.1, 0.5).tap()
        sleep(1)
        XCTAssertFalse(element("reader.chrome").exists, "A turn showed the controls")
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForExistence(slow: 3))
        expectPage("4 / 6")
    }

    /// IOS-18: side thirds have no double-tap, so a tap there turns at once
    /// and two quick taps turn twice instead of zooming.
    func testQuickSideTapsTurnTwiceAndDontZoom() {
        launch()
        expectPage("1 / 6")
        // Two taps, not doubleTap(): on iOS 27.2 XCUITest's doubleTap()
        // sends the second touch at the very instant the first lifts, and
        // SwiftUI's gestures never see it (UIKit gets it, tapCount 2).
        let side = point(0.1, 0.5)
        side.tap()
        side.tap()
        XCTAssertFalse(element("reader.zoom").waitForExistence(slow: 1), "A side double-tap zoomed")
        // Turns leave the controls up, so the page number is still there.
        expectPage("3 / 6")
    }

    /// IOS-22: Pages slides a panel up above the page bar holding one
    /// horizontal row of thumbnails (John, 2026-11-30: a strip, not a grid),
    /// right to left for the demo's manga. The Pages button closes it again,
    /// so does a drag down, and so does a tap on the page above it, which
    /// neither turns the page nor hides the bars; a thumbnail opens its page.
    func testPagesPanelIsAStripAndATapOutsideClosesIt() {
        launch()
        expectPage("1 / 6")
        // The Pages button sits on the bottom bar (not in the options).
        let pages = element("reader.chrome.pages")
        func openPages() {
            if !pages.exists { point(0.5, 0.5).tap() }
            XCTAssertTrue(pages.waitForExistence(slow: 5), "No Pages button on the bar")
            pages.tap()
        }
        openPages()
        let panel = element("reader.pagesPanel")
        let strip = element("reader.scrubber")
        XCTAssertTrue(strip.waitForExistence(slow: 5), "Pages didn't open")
        let first = element("reader.scrubber.page.0")
        let second = element("reader.scrubber.page.1")
        XCTAssertTrue(first.waitForExistence(slow: 5))
        XCTAssertTrue(first.isHittable, "The current page's thumbnail isn't on screen")
        // One row, page 1 on the right (right to left).
        XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 1, "Thumbnails aren't in one row")
        XCTAssertGreaterThan(first.frame.minX, second.frame.maxX, "Page 1 isn't right of page 2")
        // Thumbnails stay inside the panel, top to bottom.
        XCTAssertGreaterThanOrEqual(first.frame.minY, panel.frame.minY)
        XCTAssertLessThanOrEqual(first.frame.maxY, panel.frame.maxY)
        let height = window.frame.height
        // As tall as its strip: the page stays in view above it.
        XCTAssertGreaterThan(panel.frame.minY, height * 0.4, "Pages rises too high: \(panel.frame)")
        // Sits above the page bar, which stays usable.
        XCTAssertLessThanOrEqual(panel.frame.maxY, pages.frame.minY, "The panel covers the page bar")
        XCTAssertTrue(pages.isHittable, "The Pages button is covered")
        let shot = XCTAttachment(screenshot: XCUIApplication().screenshot())
        shot.name = "pages panel"
        shot.lifetime = .keepAlways
        add(shot)

        pages.tap()
        XCTAssertTrue(strip.waitForNonExistence(timeout: 5), "The Pages button didn't close the panel")
        XCTAssertTrue(element("reader.paged").exists, "Closing Pages closed the reader")

        // A tap on the page beside and above the panel (a page-turn zone)
        // only closes it: same page, bars still up.
        openPages()
        XCTAssertTrue(strip.waitForExistence(slow: 5))
        point(0.1, panel.frame.minY / height / 2).tap()
        XCTAssertTrue(strip.waitForNonExistence(timeout: 5), "A tap on the page didn't close the panel")
        expectPage("1 / 6")
        XCTAssertTrue(pages.exists, "The tap that closed the panel also hid the bars")

        openPages()
        XCTAssertTrue(strip.waitForExistence(slow: 5))
        let top = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 300)))
        XCTAssertTrue(strip.waitForNonExistence(timeout: 5), "Dragging down didn't close the panel")

        openPages()
        let fourth = element("reader.scrubber.page.3")
        XCTAssertTrue(fourth.waitForExistence(slow: 5))
        // Swipe the strip forward (to the left) if page 4 is off screen.
        for _ in 0..<3 where !fourth.isHittable { strip.swipeRight() }
        fourth.tap()
        XCTAssertTrue(strip.waitForNonExistence(timeout: 5))
        expectPage("4 / 6")
    }

    /// IOS-23: the top bar's title opens the full series and chapter title.
    func testTitleShowsFullTitlePopover() {
        launch()
        let title = element("reader.chrome.title")
        XCTAssertTrue(title.waitForExistence(slow: 5))
        title.tap()
        XCTAssertTrue(element("reader.chrome.fullTitle").waitForExistence(slow: 5), "No full-title popover")
    }

    func testPinchZoomsAndDoubleTapResets() {
        launch()
        let reader = element("reader.paged")
        reader.pinch(withScale: 2.5, velocity: 2)
        XCTAssertTrue(element("reader.zoom").waitForExistence(slow: 5), "Pinch didn't zoom")
        // Zoomed, a side tap doesn't turn.
        point(0.1, 0.5).tap()
        expectPageStays("1 / 6")
        reader.doubleTap()
        XCTAssertTrue(element("reader.zoom").waitForNonExistence(timeout: 5), "Double-tap didn't zoom out")
        reader.doubleTap()
        XCTAssertTrue(element("reader.zoom").waitForExistence(slow: 5), "Double-tap didn't zoom in")
    }

    /// Pinch like Photos (John, 2026-12-02): pinched past the most zoom it
    /// settles back at 4x, pinched closed past fit it settles back at fit,
    /// and neither pinch turns the page. (Anchoring on the fingers is in
    /// MangaCore `PinchZoomTests`: XCUITest only pinches around the middle.)
    func testPinchPastTheLimitsSettlesBack() {
        launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(1)
            let name = orientation == .portrait ? "portrait" : "landscape"
            let reader = element("reader.paged")
            reader.pinch(withScale: 8, velocity: 4)
            let zoom = element("reader.zoom")
            XCTAssertTrue(zoom.waitForExistence(slow: 5), "Pinch didn't zoom (\(name))")
            let atMost = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Zoomed 4×"),
                                                   object: zoom)
            XCTAssertEqual(XCTWaiter().wait(for: [atMost], timeout: 5 * ciSlow), .completed,
                           "Pinched past 4x didn't settle at 4x (\(name)): \(zoom.label)")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "pinch-4x-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
            if orientation == .portrait {
                // The bars are still up: the badge sits above the page bar.
                XCTAssertLessThan(zoom.frame.maxY, element("reader.chrome.pageNumber").frame.minY,
                                  "The zoom badge is on the page bar")
            }
            // Pinch back out with the controls hidden: the fingers start at
            // the page's corners, under the edge-to-edge bars on iOS 18.
            sleep(1)
            if element("reader.chrome").exists { point(0.5, 0.5).tap() }
            _ = element("reader.chrome").waitForNonExistence(timeout: 3)
            reader.pinch(withScale: 0.1, velocity: -4)
            XCTAssertTrue(zoom.waitForNonExistence(timeout: 5), "Pinched closed didn't settle at fit (\(name))")
            expectPageStays("1 / 6")
            // Hide the bars again for the next round, and let the tap land
            // before turning: a centre tap waits out the double-tap
            // interval, and if the screen turns meanwhile it reads as a
            // side tap and turns the page (CI, 2026-12-05).
            sleep(1)
            if element("reader.chrome").exists { point(0.5, 0.5).tap() }
            _ = element("reader.chrome").waitForNonExistence(timeout: 3)
            sleep(1)
        }
    }

    /// Closes the options like a person: drags the iPhone sheet down by its
    /// top edge (it may have grown to full height), taps outside the iPad
    /// popover.
    private func closeOptions() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            point(0.3, 0.6).tap()
            return
        }
        let panel: CGRect = element("reader.options.panel").frame
        let screen: CGRect = window.frame
        let origin: XCUICoordinate = window.coordinate(withNormalizedOffset: .zero)
        // The grabber strip above the rows (dragging inside the rows scrolls them).
        let grab = origin.withOffset(CGVector(dx: panel.midX, dy: max(screen.minY + 2, panel.minY - 6)))
        let drop = origin.withOffset(CGVector(dx: panel.midX, dy: screen.maxY - 10))
        grab.press(forDuration: 0.1, thenDragTo: drop)
        // Fallback: swipe down until the rows are back at the top and the sheet follows.
        for _ in 0..<4 where element("reader.menu").exists {
            sleep(1)
            if element("reader.menu").exists { element("reader.menu").swipeDown(velocity: .fast) }
        }
    }

    private func expectPageStays(_ text: String) {
        // The controls may be hidden; show them to read the number. Wait
        // first so two taps don't count as a double-tap (zoom).
        sleep(1)
        if !element("reader.chrome").exists { point(0.5, 0.5).tap() }
        expectPage(text)
    }

    /// Sliding up or down on a paged page sets the screen's brightness (up
    /// brighter, down dimmer) on either side edge with a level indicator,
    /// and never turns the page or closes the reader; a sideways swipe still turns and leaves the brightness alone.
    /// The options have no Brightness row. (The simulator has no backlight;
    /// a stored level stands in, starting at 50%.) Slide for Brightness is
    /// off by default, so the test turns it on.
    func testSlidingUpAndDownSetsBrightnessAndNeverTurns() {
        launch(["-readerBrightnessSeconds", "30", "-readerBrightnessSlide", "1"])
        expectPage("1 / 6")
        let level = element("reader.brightness")
        XCTAssertFalse(level.exists, "The indicator only shows while sliding")
        func percent() -> Int { Int((level.value as? String ?? "").dropLast()) ?? -1 }

        // The middle of the page isn't a brightness strip (a swipe down
        // there closes the reader, John 2026-12-01).
        point(0.5, 0.6).press(forDuration: 0.05, thenDragTo: point(0.5, 0.45))
        sleep(1)
        XCTAssertFalse(level.exists, "Only the side edges set the brightness")
        expectPage("1 / 6")

        // The right edge.
        point(0.9, 0.6).press(forDuration: 0.05, thenDragTo: point(0.9, 0.45))
        XCTAssertTrue(level.waitForExistence(slow: 5), "No brightness indicator:\n\(app.debugDescription)")
        let raised = percent()
        XCTAssertGreaterThan(raised, 55, "Sliding up should brighten")
        XCTAssertLessThan(raised, 100, "A short slide shouldn't jump to full")
        expectPage("1 / 6")

        // A long slide down the left edge reaches the bottom of the range
        // and stops, and never closes the reader.
        point(0.1, 0.2).press(forDuration: 0.05, thenDragTo: point(0.1, 0.85))
        XCTAssertEqual(percent(), 0)
        expectPage("1 / 6")

        // The pill sits in the middle of the screen.
        let pill: CGRect = level.frame
        let screen: CGRect = window.frame
        XCTAssertEqual(pill.midX, screen.midX, accuracy: 1)
        XCTAssertEqual(pill.midY, screen.midY, accuracy: 1)

        // Sideways still turns, and doesn't touch the brightness.
        point(0.2, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.5))
        expectPage("2 / 6")
        XCTAssertEqual(percent(), 0)

        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let contrast = element("reader.menu.picture.contrast.value")
        revealInOptions(contrast)
        XCTAssertTrue(contrast.exists, "No Contrast row:\n\(app.debugDescription)")
        XCTAssertFalse(element("reader.menu.picture.brightness.value").exists,
                       "iPhone and iPad have no Brightness row")
    }

    /// Slide for Brightness off (the default, John 2026-12-06): sliding up
    /// or down does nothing (no indicator, no turn) and sideways still
    /// turns. Turning the row on in the options brings the slide.
    func testSlideForBrightnessIsOffByDefaultAndCanBeTurnedOn() {
        launch(["-readerBrightnessSeconds", "30"])
        expectPage("1 / 6")
        let level = element("reader.brightness")
        point(0.9, 0.6).press(forDuration: 0.05, thenDragTo: point(0.9, 0.3))
        sleep(1)
        XCTAssertFalse(level.exists, "Slide for Brightness is off")
        expectPage("1 / 6")
        point(0.2, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.5))
        expectPage("2 / 6")

        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let row = element("reader.menu.brightnessSlide")
        revealInOptions(row)
        XCTAssertTrue(row.exists, "No Slide for Brightness row:\n\(app.debugDescription)")
        row.tap()
        sleep(1)
        closeOptions()
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
        point(0.9, 0.6).press(forDuration: 0.05, thenDragTo: point(0.9, 0.3))
        XCTAssertTrue(level.waitForExistence(slow: 5), "Turned on: sliding should show the level")
    }

    func testOptionsOpenWithTapZones() {
        launch()
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let tapZones = element("reader.menu.tapZones")
        // The sheet may need a scroll to reach the last row.
        revealInOptions(tapZones)
        XCTAssertTrue(tapZones.exists, "No Tap Zones row:\n\(app.debugDescription)")
        tapZones.tap()
        // The Tap Zones page, inside the options: a card per layout.
        let off = element("tapZones.layout.disabled")
        XCTAssertTrue(off.waitForExistence(slow: 5), "No Tap Zones page:\n\(app.debugDescription)")
        off.tap()
        closeOptions()
        // With Tap Zones disabled a side tap only toggles (or puts away the
        // zones the overlay shows once the options close).
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
        point(0.1, 0.5).tap()
        expectPageStays("1 / 6")
    }

    /// A choice row opens the system pop-up menu; picking an item updates
    /// the row's value and the options stay open (no in-place list).
    func testChoiceRowOpensPopUpMenu() {
        launch()
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5))
        let mode = app.buttons["reader.menu.mode"]
        XCTAssertTrue(mode.waitForExistence(slow: 3), "No Reading Mode row:\n\(app.debugDescription)")
        XCTAssertEqual(mode.value as? String, "Paged")
        mode.tap()
        let vertical = app.buttons["Vertical Scroll"].firstMatch
        XCTAssertTrue(vertical.waitForExistence(slow: 3), "No pop-up menu:\n\(app.debugDescription)")
        XCTAssertFalse(app.staticTexts["Press Menu to go back without changing it."].exists)
        // On screen: the CI recording showed none while the query still
        // matched a keyboard element (2026-12-10), so check where it is.
        let keyboard = app.keyboards.firstMatch
        XCTAssertFalse(keyboard.exists && keyboard.frame.intersects(window.frame) && keyboard.frame.height > 0,
                       "A keyboard came up with the menu: \(keyboard.exists ? keyboard.frame : .zero)")
        vertical.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Vertical Scroll'"), object: mode)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5 * ciSlow), .completed, "Row didn't show the new value")
        XCTAssertTrue(element("reader.menu").exists, "Options closed after picking")
        XCTAssertTrue(element("reader.webtoon.strip").waitForExistence(slow: 5), "Reader didn't switch mode")
        XCTAssertFalse(app.buttons["reader.options.done"].exists, "No Done button on iOS")
    }

    /// Right after a pick, the row's value sits fully inside the panel at
    /// its final width (it used to show cut off while the label animated its
    /// width). Compared with the settled width rather than a fixed minimum:
    /// "Paged" plus the chevron is under 60 pt wide on some phones.
    func testPickedValueShowsAtFullWidthAtOnce() {
        launch()
        element("reader.chrome.options").tap()
        let panel = element("reader.options.panel")
        XCTAssertTrue(panel.waitForExistence(slow: 5))
        let mode = app.buttons["reader.menu.mode"]
        XCTAssertTrue(mode.waitForExistence(slow: 3))
        for choice in ["Vertical Scroll", "Paged"] {
            mode.tap()
            let item = app.buttons[choice].firstMatch
            XCTAssertTrue(item.waitForExistence(slow: 3), "No \(choice) in the menu")
            item.tap()
            // No waiting: read the frame straight away.
            let row: CGRect = mode.frame
            let bounds: CGRect = panel.frame
            XCTAssertEqual(mode.value as? String, choice)
            XCTAssertGreaterThanOrEqual(row.minX, bounds.minX, "Value starts outside the panel after picking \(choice)")
            XCTAssertLessThanOrEqual(row.maxX, bounds.maxX, "Value ends outside the panel after picking \(choice)")
            sleep(1)
            let settled: CGRect = mode.frame
            XCTAssertEqual(row.width, settled.width, accuracy: 0.5,
                           "Value was \(row.width) pt wide right after picking \(choice), \(settled.width) pt once settled")
            XCTAssertEqual(row.maxX, settled.maxX, accuracy: 0.5,
                           "Value moved from x=\(row.maxX) to \(settled.maxX) after picking \(choice)")
        }
    }

    /// The speed row is a − value + stepper like Column Width; playing is the
    /// chrome's Play button, not a button in the options.
    func testSpeedRowIsAStepper() {
        launch(["-readerMode", "webtoon"])
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5))
        let value = app.staticTexts["reader.menu.autoScroll.value"]
        let faster = app.buttons["reader.menu.autoScroll.faster"]
        revealInOptions(faster)
        XCTAssertTrue(faster.exists, "No speed stepper:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["reader.menu.autoScroll.start"].exists, "Start belongs to the reader controls on iOS")
        let before = value.label
        faster.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: value)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 3 * ciSlow), .completed, "+ didn't change the speed")
        app.buttons["reader.menu.autoScroll.slower"].tap()
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", before), object: value)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 3 * ciSlow), .completed, "− didn't change the speed back")
    }

    /// The options open beside the page (John, 2026-11-30): on an upright
    /// iPhone a half-height sheet that scrolls in place instead of growing;
    /// sideways, a popover that leaves most of the page in view. The page
    /// above changes live.
    func testOptionsLeaveThePageInViewAndScroll() throws {
        launch(["-readerTapZones", "lShape"])
        let window: CGRect = self.window.frame
        element("reader.chrome.options").tap()
        let panel = element("reader.options.panel")
        XCTAssertTrue(panel.waitForExistence(slow: 5), "Options didn't open")
        sleep(1)
        let opened: CGRect = panel.frame
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertGreaterThan(opened.minY, window.height * 0.4, "Options cover too much of the page: \(opened)")
            let invert = element("reader.menu.brightnessSlide")
            revealInOptions(invert)
            XCTAssertTrue(invert.isHittable, "Couldn't scroll to the last rows")
            XCTAssertEqual(panel.frame.minY, opened.minY, accuracy: 2, "Scrolling grew the sheet over the page")
            // The last row clears the sheet's bottom edge and home indicator.
            XCTAssertLessThanOrEqual(invert.frame.maxY, window.maxY - 20, "Last row under the bottom edge: \(invert.frame)")
        } else {
            XCTAssertLessThan(opened.width, window.width * 0.6, "The popover covers the page: \(opened)")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "reader-options-portrait"
        shot.lifetime = .keepAlways
        add(shot)
        closeOptions()
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5))

        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        if !element("reader.chrome.options").exists { point(0.5, 0.5).tap() }
        element("reader.chrome.options").tap()
        XCTAssertTrue(panel.waitForExistence(slow: 5), "Options didn't open sideways")
        sleep(1)
        let side: CGRect = panel.frame
        let wide: CGRect = self.window.frame
        let landscape = XCTAttachment(screenshot: app.screenshot())
        landscape.name = "reader-options-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)
        XCTAssertLessThan(side.width, wide.width * 0.6, "Sideways, the options cover the page: \(side) in \(wide)")
        point(0.15, 0.5).tap()
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "A tap outside didn't close the options")
        XCUIDevice.shared.orientation = .portrait
    }

    /// Stepper rows (Page Timer, Contrast) are one row each:
    /// the title on the left, − value + on the right ending on the rows'
    /// trailing line (John, 2026-11-30: reachable with a thumb).
    func testStepperRowsSitOnTheRight() {
        launch()
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5))
        // The Mode row's value; its trailing edge is the rows' trailing line.
        let mode: CGRect = app.buttons["reader.menu.mode"].frame
        for (id, title) in [("reader.menu.autoScroll.faster", "Page Timer"),
                            ("reader.menu.picture.contrast.increase", "Contrast")] {
            let more = app.buttons[id]
            // No Brightness row on iPhone and iPad (#131: the side-edge slide).
            revealInOptions(more)
            XCTAssertTrue(more.exists, "No \(id)")
            XCTAssertEqual(more.frame.maxX, mode.maxX, accuracy: 2, "\(id) doesn't end on the rows' trailing line")
            let less = app.buttons[id.replacingOccurrences(of: "faster", with: "slower")
                                    .replacingOccurrences(of: "increase", with: "decrease")]
            // The title on the left, the whole stepper after it on the same
            // row (a narrow iPad popover leaves little room between them).
            let label: CGRect = element("reader.menu").staticTexts[title].firstMatch.frame
            // The panel's middle: an iPad popover sits on one side of the screen.
            let panelMid = element("reader.options.panel").firstMatch.frame.midX
            XCTAssertLessThan(label.minX, panelMid, "\(title) isn't on the row's left: \(label)")
            XCTAssertGreaterThan(less.frame.minX, label.maxX, "\(id): the stepper isn't after the title: \(less.frame) \(label)")
            XCTAssertEqual(less.frame.midY, label.midY, accuracy: 6, "\(id): the stepper isn't on the title's row")
        }
    }

    /// A group whose values this series changed says "This Series" on its
    /// title row; Reset to Default clears it.
    func testChangedGroupSaysThisSeries() {
        launch()
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5))
        let cue = element("reader.menu.directionCue")
        revealInOptions(cue)
        XCTAssertTrue(cue.isHittable, "No Direction Arrow row")
        // The group's title row carries the mark in its value ("Open,
        // changed for this series"); on screen it is "This Series" before
        // the row's chevron.
        let display = element("reader.menu.section.display")
        let changed = NSPredicate(format: "value CONTAINS 'changed for this series'")
        let unchanged = NSPredicate(format: "NOT (value CONTAINS 'changed for this series')")
        let before = (display.value as? String)?.contains("changed for this series") == true
        cue.tap()
        if !before {
            let exp = XCTNSPredicateExpectation(predicate: changed, object: display)
            XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 3 * ciSlow), .completed,
                           "Changing Direction Arrow didn't mark Page Display")
        }
        XCTAssertFalse((element("reader.menu.section.touch").value as? String)?.contains("changed") == true,
                       "Taps and Zoom marked for a Page Display change")
        XCTAssertEqual(display.frame.maxX, cue.frame.maxX, accuracy: 2, "The group's title row doesn't end on the rows' trailing line")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "reader-options-this-series"
        shot.lifetime = .keepAlways
        add(shot)
        let reset = app.buttons["reader.menu.resetToDefault"]
        revealInOptions(reset, tries: 14)
        reset.tap()
        let cleared = XCTNSPredicateExpectation(predicate: unchanged, object: display)
        XCTAssertEqual(XCTWaiter().wait(for: [cleared], timeout: 3 * ciSlow), .completed, "Reset to Default left Page Display marked")
    }

    /// Share Page sits at the options header's trailing end, a 44 pt target
    /// whose glyph ends on the rows' trailing line, and opens the share sheet.
    func testShareIsInTheOptionsHeader() {
        launch()
        element("reader.chrome.options").tap()
        let share = app.buttons["reader.menu.share"]
        XCTAssertTrue(share.waitForExistence(slow: 5), "No Share Page in the options header")
        sleep(1)
        let s: CGRect = share.frame
        let title: CGRect = element("reader.menu.title").frame
        let mode: CGRect = app.buttons["reader.menu.mode"].frame
        // The button is a fixed 44 pt square; a sheet at its middle height
        // draws its content a few percent smaller, so allow for that.
        XCTAssertGreaterThanOrEqual(s.width, 42, "Share target too small: \(s)")
        XCTAssertEqual(s.width, s.height, accuracy: 1, "Share target isn't square: \(s)")
        XCTAssertEqual(s.maxX, mode.maxX, accuracy: 2, "Share doesn't end on the rows' trailing line: \(s) \(mode)")
        XCTAssertLessThan(s.minY, title.maxY, "Share isn't on the title's row: \(s) \(title)")
        share.tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let shown = sheet.waitForExistence(slow: 8) || app.navigationBars["UIActivityContentView"].waitForExistence(slow: 2)
        XCTAssertTrue(shown || app.buttons["Copy"].exists, "Share didn't open the share sheet")
    }

    /// Tapping outside the options closes them (sheet on iPhone, popover on iPad).
    func testTapOutsideClosesOptions() {
        launch()
        element("reader.chrome.options").tap()
        let menu = element("reader.menu")
        XCTAssertTrue(menu.waitForExistence(slow: 5))
        // Above the sheet on iPhone; left of the popover on iPad, where
        // the top middle of the screen can be inside the popover.
        let frame = window.frame
        let outside = menu.frame.minX > frame.width * 0.25
            ? point(menu.frame.minX / 2 / frame.width, 0.5)
            : point(0.5, 0.1)
        outside.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5), "Tap outside didn't close the options")
    }

    func testCloseButtonClosesTheReader() {
        launch(["-readerDemoCover"])
        XCTAssertTrue(element("reader.chrome.close").waitForExistence(slow: 5))
        element("reader.chrome.close").tap()
        XCTAssertTrue(element("demo.openReader").waitForExistence(slow: 5), "Reader didn't close")
    }

    /// Paged reader: a short or slanted drag down doesn't close it (the page
    /// springs back); a long straight swipe down does (John, 2026-11-30).
    func testSwipeDownClosesThePageReader() {
        launch(["-readerDemoCover"])
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 5))
        expectPage("1 / 6")
        // A short pull springs back.
        let start = point(0.5, 0.4)
        start.press(forDuration: 0.05, thenDragTo: point(0.5, 0.45))
        sleep(1)
        XCTAssertTrue(element("reader.paged").exists, "A short pull closed the reader")
        // A slanted swipe turns the page, never closes.
        point(0.2, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.6))
        expectPage("2 / 6")
        XCTAssertTrue(element("reader.paged").exists, "A slanted swipe closed the reader")
        // A long swipe down closes it.
        point(0.5, 0.3).press(forDuration: 0.05, thenDragTo: point(0.5, 0.85))
        XCTAssertTrue(element("demo.openReader").waitForExistence(slow: 5), "Swipe down didn't close the reader")
    }

    /// Vertical reader: a swipe right closes it (down scrolls there); a
    /// slanted scroll doesn't (John, 2026-11-30).
    func testSwipeRightClosesTheVerticalReader() {
        launch(["-readerDemoCover", "-readerMode", "webtoon"])
        let strip = element("reader.webtoon.strip")
        XCTAssertTrue(strip.waitForExistence(slow: 5))
        point(0.5, 0.7).press(forDuration: 0.05, thenDragTo: point(0.6, 0.3))
        sleep(1)
        XCTAssertTrue(strip.exists, "A slanted scroll closed the reader")
        point(0.15, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.52))
        XCTAssertTrue(element("demo.openReader").waitForExistence(slow: 5), "Swipe right didn't close the reader")
    }

    /// Vertical reader pinch, like Photos (John, 2026-12-02): pinched past
    /// 4x it settles at 4x, zoomed a sideways drag pans instead of closing
    /// the reader, and pinched closed it settles back at fit.
    func testPinchZoomsTheVerticalReader() {
        launch(["-readerDemoCover", "-readerMode", "webtoon"])
        let strip = element("reader.webtoon.strip")
        XCTAssertTrue(strip.waitForExistence(slow: 5))
        strip.pinch(withScale: 8, velocity: 4)
        let atMost = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "zoom=4.00"),
                                               object: strip)
        XCTAssertEqual(XCTWaiter().wait(for: [atMost], timeout: 5 * ciSlow), .completed,
                       "Pinched past 4x didn't settle at 4x: \(String(describing: strip.value))")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "vertical-pinch-4x"
        shot.lifetime = .keepAlways
        add(shot)
        point(0.15, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.52))
        sleep(1)
        XCTAssertTrue(strip.exists, "A sideways drag while zoomed closed the reader")
        // Pinch the reader, not the strip: zoomed 4x the strip's frame is
        // four screens wide, so its corners (where the fingers start) are
        // off screen (CI, 2026-12-05).
        element("reader.webtoon").pinch(withScale: 0.1, velocity: -4)
        let fit = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (value CONTAINS %@)", "zoom="),
                                            object: strip)
        XCTAssertEqual(XCTWaiter().wait(for: [fit], timeout: 5 * ciSlow), .completed,
                       "Pinched closed didn't settle at fit: \(String(describing: strip.value))")
    }

    /// Automatic: one page upright, two side by side once the device turns.
    func testAutomaticShowsOnePageUprightTwoSideways() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-readerLayout", "automatic"])
        point(0.1, 0.5).tap()  // to page 2 (the cover is always alone)
        XCTAssertTrue(element("reader.page.1").waitForExistence(slow: 5))
        XCTAssertFalse(element("reader.page.2").exists, "Portrait should show one page")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(element("reader.page.2").waitForExistence(slow: 5),
                      "Landscape should pair pages 2 and 3:\n\(app.debugDescription)")
        XCTAssertTrue(element("reader.page.1").exists)
    }

    /// Two Pages means two pages, upright too: side by side, each half the
    /// width, the pair centred with nothing cut off.
    func testTwoPagesShowsTwoPagesUpright() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-readerLayout", "double"])
        point(0.1, 0.5).tap()  // past the cover, to pages 2 and 3
        let first = element("reader.page.1")
        let second = element("reader.page.2")
        XCTAssertTrue(first.waitForExistence(slow: 5))
        XCTAssertTrue(second.waitForExistence(slow: 5), "Two Pages showed one page upright:\n\(app.debugDescription)")
        let a: CGRect = first.frame
        let b: CGRect = second.frame
        let screen: CGRect = window.frame
        XCTAssertEqual(a.minY, b.minY, accuracy: 0.5, "Pages aren't level")
        XCTAssertEqual(a.height, b.height, accuracy: 0.5, "Pages differ in height")
        // Right to left: page 2 on the right, page 3 on the left, touching.
        XCTAssertEqual(b.maxX, a.minX, accuracy: 0.5, "Pages aren't side by side")
        XCTAssertGreaterThanOrEqual(b.minX, screen.minX - 0.5, "Left page is cut off")
        XCTAssertLessThanOrEqual(a.maxX, screen.maxX + 0.5, "Right page is cut off")
        let leftGap: CGFloat = b.minX - screen.minX
        let rightGap: CGFloat = screen.maxX - a.maxX
        XCTAssertEqual(leftGap, rightGap, accuracy: 1, "The pair isn't centred")
    }

    /// Flipping First Page Alone off and back on returns to the very pages
    /// that were on screen, however many times (John 2026-12-03: each flip
    /// used to walk back a page until the cover). The demo reads
    /// 1 | 2–3 | 4 (wide) | 5–6; with it off, 1–2 | 3 | 4 | 5–6.
    func testFirstPageAloneOffAndOnAgainKeepsThePages() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-readerLayout", "double"])
        point(0.1, 0.5).tap()  // past the cover, to pages 2 and 3
        XCTAssertTrue(element("reader.page.2").waitForExistence(slow: 5))
        XCTAssertTrue(element("reader.chrome.options").waitForExistence(slow: 3))
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let position = element("reader.menu.position")
        let row = element("reader.menu.firstPageAlone")
        revealInOptions(row)
        XCTAssertTrue(row.exists, "No First Page Alone row:\n\(app.debugDescription)")
        func expect(_ value: String, _ pages: String) {
            let checks = [(row, NSPredicate(format: "value == %@", value)),
                          (position, NSPredicate(format: "label == %@", pages))]
            for (object, predicate) in checks {
                let exp = XCTNSPredicateExpectation(predicate: predicate, object: object)
                // 15 s: on GitHub's hosted Macs one query of the open options
                // can take several seconds (it timed out at 5 s showing the
                // right values).
                XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 15 * ciSlow), .completed,
                               "Wanted First Page Alone \(value) on \(pages); row says \(row.value as? String ?? "?"), header says \(position.label)")
            }
        }
        expect("On", "Pages 2–3 of 6")
        for _ in 0..<3 {
            row.tap()
            expect("Off", "Pages 1–2 of 6")
            row.tap()
            expect("On", "Pages 2–3 of 6")
        }
        closeOptions()
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
        XCTAssertTrue(element("reader.page.1").exists && element("reader.page.2").exists,
                      "Pages 2 and 3 aren't on screen:\n\(app.debugDescription)")
    }

    /// One page is the default on iPhone and iPad, sideways as well.
    func testDefaultIsOnePageInEitherOrientation() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        launch()
        point(0.1, 0.5).tap()
        XCTAssertTrue(element("reader.page.1").waitForExistence(slow: 5))
        XCTAssertFalse(element("reader.page.2").exists, "Landscape paired pages with Single Page set")
        // Turns leave the controls up (John, 2026-11-30).
        XCTAssertTrue(element("reader.chrome.options").waitForExistence(slow: 3), "The turn hid the controls")
        element("reader.chrome.options").tap()
        let layout = app.buttons["reader.menu.layout"]
        XCTAssertTrue(layout.waitForExistence(slow: 5), "No Page Layout row:\n\(app.debugDescription)")
        XCTAssertEqual(layout.value as? String, "Single Page")
        layout.tap()
        for title in ["Automatic", "Single Page", "Two Pages"] {
            XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(slow: 3), "No \(title) in the menu")
        }
        app.buttons["Automatic"].firstMatch.tap()
        XCTAssertTrue(element("reader.page.2").waitForExistence(slow: 5),
                      "Automatic didn't pair pages in landscape:\n\(app.debugDescription)")
    }

    /// A hold on the page does nothing: no bookmark, no menu (John,
    /// 2026-12-02: "lose hold to bookmark"; only Look Up's text hold holds).
    /// The top bar's button bookmarks; with the bars hidden a small ribbon
    /// marks the page.
    func testHoldDoesNotBookmarkAndTheButtonDoes() {
        launch()
        let bookmark = element("reader.chrome.bookmark")
        XCTAssertTrue(bookmark.waitForExistence(slow: 5))
        XCTAssertEqual(bookmark.label, "Bookmark This Page")
        point(0.5, 0.5).press(forDuration: 1.0)
        sleep(1)
        XCTAssertEqual(bookmark.label, "Bookmark This Page", "A hold bookmarked the page")
        XCTAssertFalse(app.buttons["reader.pageMenu.bookmark"].firstMatch.exists, "A hold opened a menu")
        XCTAssertFalse(app.buttons["reader.menu.share"].firstMatch.exists, "Share Page belongs in the options")
        bookmark.tap()
        let added = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Remove Bookmark'"), object: bookmark)
        XCTAssertEqual(XCTWaiter().wait(for: [added], timeout: 5 * ciSlow), .completed,
                       "The bookmark button didn't bookmark the page:\n\(app.debugDescription)")
        // With the bars hidden, a small ribbon marks the page, inside the
        // safe area at the trailing margin (John, 2026-11-30: it was huge).
        point(0.5, 0.5).tap()
        let ribbon = element("reader.bookmarked")
        XCTAssertTrue(ribbon.waitForExistence(slow: 5), "No bookmark ribbon with the bars hidden")
        let r: CGRect = ribbon.frame
        let screen: CGRect = window.frame
        XCTAssertLessThanOrEqual(r.height, 30, "The ribbon is too big: \(r)")
        XCTAssertLessThanOrEqual(r.maxX, screen.maxX - 16, "The ribbon sits outside the margin: \(r)")
        XCTAssertGreaterThanOrEqual(r.minY, 20, "The ribbon sits under the status bar: \(r)")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "bookmark-ribbon"
        shot.lifetime = .keepAlways
        add(shot)
        // A hold with the bars hidden leaves the bookmark as it is.
        point(0.5, 0.5).press(forDuration: 1.0)
        sleep(1)
        XCTAssertTrue(ribbon.exists, "A hold removed the bookmark")
    }

    /// The release of a hold neither turns the page nor hides the bars.
    func testHoldReleaseLeavesThePageAndTheBars() {
        launch()
        let chrome = element("reader.chrome")
        XCTAssertTrue(chrome.waitForExistence(slow: 5))
        point(0.1, 0.5).press(forDuration: 1.0)
        sleep(1)
        XCTAssertEqual(element("reader.chrome.bookmark").label, "Bookmark This Page", "A hold bookmarked the page")
        XCTAssertTrue(chrome.exists, "The hold's release hid the bars")
        expectPage("1 / 6")
    }

    func testOrientationLockTurnsTheReader() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad apps with Split View can't lock orientation")
        XCUIDevice.shared.orientation = .portrait
        launch()
        element("reader.chrome.options").tap()
        let row = element("reader.menu.orientationLock")
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5))
        revealInOptions(row)
        row.tap()
        // The reader turns right away, options still open.
        let landscape = app.buttons["Landscape"].firstMatch
        XCTAssertTrue(landscape.waitForExistence(slow: 3))
        landscape.tap()
        defer { XCUIDevice.shared.orientation = .portrait }
        let wide = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let f = self.app.windows.firstMatch.frame
            return f.width > f.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [wide], timeout: 8 * ciSlow), .completed, "Reader didn't turn to landscape")
    }

    func testVerticalReaderSideTapsScroll() {
        launch(["-readerMode", "webtoon"])
        expectPage("1 / 6")
        // Full-width pages can be taller than the screen: two steps.
        point(0.9, 0.5).tap()
        sleep(1)
        point(0.9, 0.5).tap()
        sleep(1)
        point(0.5, 0.5).tap()
        let label = element("reader.chrome.pageNumber")
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != '1 / 6'"), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 5 * ciSlow), .completed, "Right tap didn't scroll down")
    }

    /// A four-digit chapter: the page counter keeps one line and its width,
    /// the slider keeps room, and Play, Pages, slider, counter and Options
    /// sit in order inside the page bar without overlapping (John,
    /// 2026-11-29); end margins and button spacing match the top bar's
    /// (John, 2026-12-02).
    func testPageBarFitsFourDigitChapters() {
        launch(["-readerDemoLongChapter", "1234", "-readerStartPage", "1000"])
        expectPage("1001 / 1234")
        let play = element("reader.chrome.play").frame
        let pages = element("reader.chrome.pages").frame
        let slider = element("reader.chrome.slider").frame
        let counter = element("reader.chrome.pageNumber").frame
        let screen = window.frame
        XCTAssertGreaterThanOrEqual(pages.width, 36, "Pages target too small")
        XCTAssertGreaterThanOrEqual(pages.height, 44, "Pages target too small")
        XCTAssertLessThanOrEqual(play.maxX, pages.minX + 0.5, "Play and Pages overlap")
        XCTAssertLessThanOrEqual(pages.maxX, slider.minX + 0.5, "Pages and the slider overlap")
        XCTAssertLessThanOrEqual(slider.maxX, counter.minX + 0.5, "The slider runs into the counter")
        XCTAssertGreaterThanOrEqual(slider.width, 100, "The slider was squeezed: \(slider)")
        XCTAssertLessThan(counter.height, 30, "The counter wrapped onto two lines: \(counter)")
        XCTAssertGreaterThanOrEqual(play.minX, screen.minX + 16, "Play sits outside the content margin")
        // Reader Options ends the page bar (John, 2026-12-02), right after
        // the counter, inside the content margin.
        let options = element("reader.chrome.options").frame
        XCTAssertLessThanOrEqual(counter.maxX, options.minX + 0.5, "The counter runs into Options")
        XCTAssertLessThanOrEqual(options.maxX, screen.maxX - 16, "Options runs past the bar")
        XCTAssertGreaterThan(options.midY, screen.midY, "Options isn't in the bottom bar")
        // Same end margins on both bars and both sides: Close and Play are
        // as far from the left as Options and the top bar's last button
        // from the right; same pitch between neighbours on both rows.
        let close = element("reader.chrome.close").frame
        let bookmark = element("reader.chrome.bookmark").frame
        let annotate = element("reader.chrome.annotate")
        let topLast = annotate.exists ? annotate.frame : bookmark
        XCTAssertEqual(close.midX, play.midX, accuracy: 0.5, "Close and Play aren't on one line")
        XCTAssertEqual(topLast.midX, options.midX, accuracy: 0.5, "The top bar's last button and Options aren't on one line")
        XCTAssertEqual(close.midX - screen.minX, screen.maxX - options.midX, accuracy: 0.5, "Left and right end margins differ")
        if annotate.exists {
            XCTAssertEqual(pages.midX - play.midX, annotate.frame.midX - bookmark.midX,
                           accuracy: 0.5, "The buttons' spacing differs between the bars")
        }
        // Pages opens the page strip.
        element("reader.chrome.pages").tap()
        XCTAssertTrue(element("reader.scrubber").waitForExistence(slow: 5), "Pages didn't open the page strip")
    }
}

extension ReaderTouchUITests {
    /// iPad, sideways, Dark: the vertical reader's column is 60% of the
    /// window, and both bars sit inside it, a content margin in from its
    /// edges (they used to keep an 820 pt cap: 3 pt from the edges on a
    /// 13-inch iPad, past them on an iPad mini). Screenshots with the bars
    /// up and down show the top edge under the status bar.
    func testVerticalBarsSitInsideTheColumnSideways() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad only: on iPhone the bars span the screen")
        }
        launch(["-readerMode", "webtoon", "-uiTestingAppearance", "dark"])
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        let close = element("reader.chrome.close")
        if !close.exists { point(0.5, 0.5).tap() }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No bars:\n\(app.debugDescription)")
        sleep(1)
        let up = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        up.name = "vertical-landscape-bars-up"
        up.lifetime = .keepAlways
        add(up)

        let w = window.frame
        let columnMinX = w.minX + w.width * 0.2
        let columnMaxX = w.maxX - w.width * 0.2
        let options = element("reader.chrome.options")
        // Glyph targets sit a few points inside their glass shapes.
        XCTAssertGreaterThanOrEqual(close.frame.minX, columnMinX + 16, "Close isn't inside the column: \(close.frame) in \(w)")
        XCTAssertLessThanOrEqual(options.frame.maxX, columnMaxX - 16, "Options isn't inside the column: \(options.frame) in \(w)")

        point(0.5, 0.5).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5), "The bars didn't hide")
        sleep(1)
        let down = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        down.name = "vertical-landscape-bars-down"
        down.lifetime = .keepAlways
        add(down)
    }
}
