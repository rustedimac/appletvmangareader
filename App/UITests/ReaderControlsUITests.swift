import XCTest

/// The reader controls John chose (docs/READER_CONTROLS.md section 10,
/// `ReaderControls`): holding Play/Pause opens the reader options in every
/// reader, a press plays (auto-scroll, or the page-turn timer), Menu (Back)
/// closes one layer at a time even when the reader is in a full-screen
/// cover, a tap on the touch surface shows the page number with the
/// "Hold for options" hint, the options end with the Controls legend, the
/// first-use hint names the route, and Settings lists the whole button map.
final class ReaderControlsUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launchReader(_ mode: String, _ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", mode] + extra
        app.launch()
        XCTAssertTrue(element(mode == "webtoon" ? "reader.webtoon" : "reader.paged").waitForExistence(timeout: 15),
                      "\(mode) reader didn't open")
        if mode == "webtoon" {
            wait(element("reader.webtoon.strip"), "value BEGINSWITH 'focused'", timeout: 15)
        } else {
            Thread.sleep(forTimeInterval: 1)
        }
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var menu: XCUIElement { element("reader.menu") }
    private var badge: XCUIElement { element("reader.webtoon.autoScroll") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 5,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    // MARK: Options route

    func testVerticalHoldingPlayPauseOpensOptionsAndPressingPlays() {
        launchReader("webtoon")
        remote.press(.select)
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(menu.exists, "a click no longer opens the options")
        remote.press(.playPause)
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "a Play/Pause press starts auto-scroll")
        XCTAssertFalse(menu.exists)
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "holding Play/Pause opens the options")
        wait(badge, "exists == false")
        remote.press(.menu)
        wait(menu, "exists == false")
        XCTAssertTrue(element("reader.webtoon").exists, "Menu closes the options first, not the reader")

        // Auto-scroll still starts and stops with Play/Pause afterwards.
        wait(element("reader.webtoon.strip"), "value BEGINSWITH 'focused'")
        remote.press(.playPause)
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        remote.press(.playPause)
        wait(badge, "exists == false")
    }

    func testPagedHoldingPlayPauseOpensOptionsAndPressClosesThem() {
        launchReader("paged", ["-readerLayout", "single"])
        let indicator = app.staticTexts["reader.pageIndicator"]
        wait(indicator, "label == '1 / 6'")
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "holding Play/Pause opens the options")
        XCTAssertEqual(element("reader.menu.autoScroll").value as? String, "Slow", "the page timer's named speed")
        // A Play/Pause press closes the options.
        remote.press(.playPause)
        wait(menu, "exists == false")
        XCTAssertTrue(element("reader.paged").exists)
    }

    func testPagedPlayPauseStartsAndStopsThePageTimer() {
        launchReader("paged")
        let timer = element("reader.paged.pageTimer")
        XCTAssertFalse(timer.exists)
        remote.press(.playPause)
        XCTAssertTrue(timer.waitForExistence(timeout: 5), "a Play/Pause press starts the page timer")
        XCTAssertEqual(timer.label, "Page timer · Slow")
        XCTAssertFalse(menu.exists, "a press plays; only a hold opens the options")
        Thread.sleep(forTimeInterval: 0.5)
        // A second press pauses it: the ring stays, held.
        remote.press(.playPause)
        wait(timer, "label == 'Page timer · Paused'")
        // Menu (Back) stops a running timer, before it would close the reader.
        remote.press(.playPause)
        wait(timer, "label == 'Page timer · Slow'")
        remote.press(.menu)
        wait(timer, "exists == false")
        XCTAssertTrue(element("reader.paged").exists)
    }

    /// The screen saver stays away while the page timer turns pages, and
    /// may come again once it's paused.
    func testThePageTimerKeepsTheScreenOn() {
        launchReader("paged", ["-readerLayout", "single", "-screenAwakeProbe"])
        let screen = element("reader.screenAwake")
        XCTAssertTrue(screen.waitForExistence(timeout: 5), "No probe")
        XCTAssertEqual(screen.value as? String, "off")
        remote.press(.playPause)
        wait(screen, "value == 'on'")
        Thread.sleep(forTimeInterval: 0.5)
        remote.press(.playPause)
        wait(screen, "value == 'off'")
    }

    /// Play/Pause pauses the timer and the next Play goes on from where the
    /// ring stopped (John, 2026-12-13); a page turned by hand while paused
    /// switches it off, so Play starts a fresh interval.
    func testPagedPlayPausePausesAndResumesThePageTimer() {
        launchReader("paged", ["-readerLayout", "single"])
        let indicator = app.staticTexts["reader.pageIndicator"]
        wait(indicator, "label == '1 / 6'")
        let timer = element("reader.paged.pageTimer")
        remote.press(.playPause)
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 4)
        remote.press(.playPause)
        wait(timer, "label == 'Page timer · Paused'")
        let held = ringPercent(timer)
        XCTAssertGreaterThan(held, 5, "the ring had filled before the pause (Slow is 20 s a page)")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertLessThanOrEqual(abs(ringPercent(timer) - held), 1, "a paused ring holds still")
        XCTAssertEqual(indicator.label, "1 / 6", "a paused timer turns no pages")
        remote.press(.playPause)
        wait(timer, "label == 'Page timer · Slow'")
        XCTAssertGreaterThanOrEqual(ringPercent(timer), held, "Play goes on from where it paused, not from empty")
        // Paused, then a page turned by hand: the timer is off.
        remote.press(.playPause)
        wait(timer, "label == 'Page timer · Paused'")
        remote.press(.left) // right to left: left is the next page
        wait(indicator, "label == '2 / 6'")
        wait(timer, "exists == false")
        // Play then starts a fresh interval.
        remote.press(.playPause)
        wait(timer, "label == 'Page timer · Slow'")
        XCTAssertLessThan(ringPercent(timer), held, "after a turn by hand, Play starts the ring afresh")
    }

    /// The badge's value is how full the countdown ring is (0-100); the
    /// ring itself shows no numbers.
    func testPageTimerRingFillsAndRestartsOnATurn() {
        launchReader("paged", ["-readerLayout", "single"])
        let indicator = app.staticTexts["reader.pageIndicator"]
        wait(indicator, "label == '1 / 6'")
        let timer = element("reader.paged.pageTimer")
        remote.press(.playPause)
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 4)
        let filled = ringPercent(timer)
        XCTAssertGreaterThan(filled, 5, "the ring fills while the timer runs (Slow is 20 s a page)")
        XCTAssertLessThan(filled, 100)
        // Just the ring, in the bottom trailing corner (John, 2026-12-13),
        // in the row above the page number and the "Hold for options" hint.
        let ring = timer.frame
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(ring.width, ring.height, accuracy: 1, "a round ring, no words: \(ring)")
        XCTAssertLessThan(ring.width, 60, "the ring alone, no words: \(ring)")
        XCTAssertEqual(screen.maxX - ring.maxX, 60, accuracy: 2, "trailing corner: \(ring)")
        XCTAssertGreaterThanOrEqual(indicator.frame.minY - ring.maxY, 12,
                                    "page timer \(ring) is on the page number \(indicator.frame)")
        // Turning the page yourself gives the new page a full interval.
        remote.press(.left) // right to left: left is the next page
        wait(indicator, "label == '2 / 6'")
        XCTAssertLessThan(ringPercent(timer), filled, "a page turn restarts the ring")
        // The options stop the timer and have no Start button.
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        wait(timer, "exists == false")
        XCTAssertFalse(element("reader.menu.autoScroll.start").exists, "Play/Pause starts it, not a menu button")
    }

    /// With the page timer on, the end of a chapter holds the chapter
    /// card for a few seconds and then opens the next chapter, still
    /// playing (John, 2026-12-13). After the last chapter it stops there.
    func testPageTimerGoesOnPastTheChapterCard() {
        launchReader("paged", ["-readerLayout", "single", "-readerTimerSpeed", "9",
                               "-readerStartChapter", "1", "-readerStartPage", "5"])
        let indicator = app.staticTexts["reader.pageIndicator"]
        wait(indicator, "label == '6 / 6'")
        remote.press(.playPause)
        let card = element("reader.transition")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the timer should turn onto the chapter card")
        // It stays a moment (the ring's motion and a second more)...
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(card.exists, "the card should stay while its moment plays")
        // ...then the next chapter opens on its first page, still playing.
        wait(card, "exists == false", timeout: 8)
        wait(indicator, "label == '1 / 5'", timeout: 8)
        XCTAssertTrue(element("reader.paged.pageTimer").waitForExistence(timeout: 5),
                      "the timer should carry on in the next chapter")
    }

    func testPageTimerStopsOnTheLastChaptersCard() {
        launchReader("paged", ["-readerLayout", "single", "-readerTimerSpeed", "9",
                               "-readerStartChapter", "3", "-readerStartPage", "3"])
        let indicator = app.staticTexts["reader.pageIndicator"]
        wait(indicator, "label == '4 / 4'")
        remote.press(.playPause)
        let card = element("reader.transition")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 6)
        XCTAssertTrue(card.exists, "after the last chapter the reader stays on its card")
        XCTAssertFalse(element("reader.paged.pageTimer").exists)
    }

    /// The page timer's border fades in over the last 5 seconds (at Very
    /// Fast the whole 5-second interval) and goes when Play/Pause stops the
    /// timer. Off shows none.
    func testPageTimerBorderFadesInBeforeTheTurnAndStopsWithPlayPause() {
        launchReader("paged", ["-readerLayout", "single", "-readerTimerSpeed", "9"])
        let border = element("reader.paged.pageTimerBorder")
        XCTAssertFalse(border.exists)
        remote.press(.playPause)
        XCTAssertTrue(border.waitForExistence(timeout: 5), "the border shows while the page timer runs")
        let rises = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.ringPercent(border) >= 30 },
                                              object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [rises], timeout: 6), .completed,
                       "the border fades in as the turn nears (value \(String(describing: border.value)))")
        XCTAssertLessThanOrEqual(ringPercent(border), 90, "never more than 90% opaque")
        remote.press(.playPause)
        wait(border, "exists == false")
    }

    func testPageTimerBorderOffShowsNone() {
        launchReader("paged", ["-readerTimerSpeed", "9", "-readerTimerBorder", "off"])
        remote.press(.playPause)
        XCTAssertTrue(element("reader.paged.pageTimer").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(element("reader.paged.pageTimerBorder").exists)
    }

    private func ringPercent(_ timer: XCUIElement) -> Int {
        let value = (timer.value as? String) ?? ""
        return Int(value.replacingOccurrences(of: "%", with: "")) ?? -1
    }

    func testOptionsEndWithTheControlsLegend() {
        launchReader("paged")
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let legend = element("reader.menu.controls")
        XCTAssertTrue(legend.waitForExistence(timeout: 5), "the Controls legend is in the options")
        let hold = element("controls.reader.remote.Hold Play/Pause")
        XCTAssertTrue(hold.exists)
        XCTAssertTrue(hold.label.contains("Reader options"), hold.label)
    }

    /// The legend is taller than the screen: moving down through it brings
    /// its last row fully on screen.
    func testTheWholeLegendCanBeReached() {
        launchReader("paged")
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let last = element("controls.reader.remote.Menu (Back)")
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        let screen = app.windows.firstMatch.frame
        // One stop at a time (a game controller adds stops after this row).
        var presses = 0
        while presses < 40, !screen.contains(last.frame) {
            remote.press(.down)
            presses += 1
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(screen.contains(last.frame), "the last legend row never came fully on screen: \(last.frame)")
    }

    // MARK: Back

    func testBackClosesOneLayerAtATimeInAFullScreenCover() {
        launchReader("paged", ["-readerDemoCover"])
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        remote.press(.menu)
        wait(menu, "exists == false")
        XCTAssertTrue(element("reader.paged").exists, "the first Menu closes the options, not the reader")
        Thread.sleep(forTimeInterval: 0.5)
        remote.press(.menu)
        wait(element("reader.paged"), "exists == false")
        XCTAssertTrue(element("demo.openReader").waitForExistence(timeout: 5), "the second Menu closes the reader")
    }

    func testVerticalBackClosesTheOptionsInAFullScreenCover() {
        launchReader("webtoon", ["-readerDemoCover"])
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        remote.press(.menu)
        wait(menu, "exists == false")
        XCTAssertTrue(element("reader.webtoon").exists, "the first Menu closes the options, not the reader")
    }

    // MARK: Page number on tap

    /// XCUITest can't tap the touch surface without a click, so this checks
    /// only that the page number hides until one (`ReaderHUDPolicy`) and
    /// that a click doesn't show it. Tapping is checked on a real Apple TV.
    func testPageNumberHidesUntilATap() {
        launchReader("paged", ["-readerHUDOnTap"])
        XCTAssertFalse(app.staticTexts["reader.pageIndicator"].exists, "the page number hides until a tap")
        remote.press(.select)
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(element("reader.hud.hint").exists, "a click is not a tap")
        XCTAssertFalse(app.staticTexts["reader.pageIndicator"].exists)
    }

    /// What a tap shows (page number, title, "Hold for options") stays up
    /// through page turns and zoom until the next tap or Menu: no timer
    /// (John, 2026-11-30). `-readerHUDPinned` shows it as a tap would.
    func testTapOverlayStaysUpThroughPageTurnsUntilMenu() {
        launchReader("paged", ["-readerHUDOnTap", "-readerHUDPinned", "-readerZoom", "3"])
        let hint = element("reader.hud.hint")
        let page = app.staticTexts["reader.pageIndicator"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "No overlay:\n\(app.debugDescription)")
        XCTAssertTrue(page.exists)
        // Turn forward (right to left: Left) twice, then wait past the old
        // 3-second hide.
        remote.press(.left)
        wait(page, "label == '2–3 / 6'")
        remote.press(.left)
        wait(page, "label == '4 / 6'")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertTrue(hint.exists, "the overlay stays up after page turns")
        XCTAssertTrue(page.exists)
        // Zoomed, and turning on from the zoomed page's edge: still up.
        remote.press(.select, forDuration: 1.0)
        XCTAssertTrue(element("reader.zoom").waitForExistence(timeout: 5))
        for _ in 0..<4 where page.label == "4 / 6" {
            remote.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        wait(page, "label == '5–6 / 6'")
        XCTAssertTrue(hint.exists, "the overlay stays up through zoomed page turns")
        // Menu takes the overlay away first (the zoom stays).
        remote.press(.menu)
        wait(hint, "exists == false")
        XCTAssertTrue(element("reader.zoom").exists)
    }

    // MARK: First-use hint

    func testVerticalHintNamesTheRouteAndGoesAwayWithTheOptions() {
        launchReader("webtoon", ["-readerHints"])
        let hint = element("reader.hint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "first open shows the controls hint")
        XCTAssertTrue(hint.label.contains("Hold Play/Pause for reader options"), hint.label)
        XCTAssertTrue(hint.label.contains("Play/Pause auto-scrolls"), hint.label)
        remote.holdPlayPause()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        wait(hint, "exists == false")
        remote.press(.menu)
        wait(menu, "exists == false")
        XCTAssertFalse(hint.exists, "the hint doesn't come back once the options were opened")
    }

    func testPagedHintShowsOnFirstOpen() {
        launchReader("paged", ["-readerHints"])
        let hint = element("reader.hint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertTrue(hint.label.contains("Hold Play/Pause for reader options"), hint.label)
    }

    // MARK: Settings

    func testSettingsListsTheButtonMap() {
        app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.controls"))
        let hold = app.element("controls.paged.Hold Play/Pause")
        XCTAssertTrue(hold.waitForExistence(timeout: 5), "Remote and Controller page didn't open")
        XCTAssertTrue(hold.label.contains("Reader options"), hold.label)
        XCTAssertTrue(app.element("controls.paged.Play/Pause").label.contains("timer"))
        // A legend, not rows: the entries take no focus, only the tabs (and
        // the tutorial button) do.
        XCTAssertFalse(app.buttons["controls.paged.Hold Select"].exists, "legend entries must not be buttons")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'controls.paged.'")).count, 0)
        XCTAssertTrue(app.element("controls.tutorial.paged").exists)
        // Another tab swaps the legend in place, without scrolling.
        let gamepad = app.element("controls.tab.gamepad")
        select(gamepad, .right)
        XCTAssertTrue(app.element("controls.gamepad.B").waitForExistence(timeout: 5))
        XCTAssertFalse(app.element("controls.paged.Hold Select").exists)
        XCTAssertFalse(app.element("controls.tutorial.paged").exists)
    }
}
