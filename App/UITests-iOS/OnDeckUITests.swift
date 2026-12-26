import XCTest

/// On Deck (docs/ON_DECK.md): closing the reader before the end leaves a bar
/// above the tab bar (iPhone) or on the menu's row (iPad); a tap opens the
/// reader again, a sideways swipe puts it away, and Customize Home can turn
/// it off. TESTING_GUIDE IOS-67.
final class OnDeckUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let tolerance: CGFloat = 1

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
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    /// Each tab draws its own bar; the one on screen.
    private var bar: XCUIElement { onScreen("onDeck.open") }
    private var barFrame: CGRect { onScreen("onDeck").frame }

    private func onScreen(_ id: String) -> XCUIElement {
        let all = app.descendants(matching: .any).matching(identifier: id)
        return all.allElementsBoundByIndex.first { $0.exists && $0.isHittable } ?? all.firstMatch
    }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Opens Home's first poster, reads from Continue and closes the reader
    /// on its first page.
    private func readAndClose() {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home:\n\(app.debugDescription)")
        poster.tap()
        let read = element("series.continue")
        XCTAssertTrue(read.waitForExistence(timeout: 10), "No Continue button:\n\(app.debugDescription)")
        read.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15), "Reader didn't open")
        let close = element("reader.chrome.close")
        if !close.waitForExistence(timeout: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No Close button")
        close.tap()
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 5), "Reader didn't close")
    }

    func testClosingMidChapterLeavesTheBarAndTapReopens() {
        launch()
        XCTAssertFalse(bar.exists, "Nothing should be On Deck before reading")
        readAndClose()
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "No On Deck bar after closing mid-chapter:\n\(app.debugDescription)")
        XCTAssertTrue(bar.label.contains("On Deck"), bar.label)
        XCTAssertTrue(String(describing: bar.value ?? "").contains("Chapter 3"), "Value: \(String(describing: bar.value))")
        checkPlacement()
        bar.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15), "Tapping On Deck didn't open the reader")
    }

    /// iPhone: just above the tab bar, lined up with it. iPad: on the
    /// menu's line at the leading edge, never over the menu.
    private func checkPlacement(file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        let frame = barFrame
        if isPad {
            let search = app.buttons["ipadMenu.tab.search"].frame
            let tabs = element("ipadMenu.tabs").frame
            XCTAssertEqual(frame.midY, search.midY, accuracy: Self.tolerance, "Not on the menu's line",
                           file: file, line: line)
            XCTAssertEqual(frame.height, search.height, accuracy: Self.tolerance, "Not as tall as the menu",
                           file: file, line: line)
            XCTAssertEqual(frame.minX - window.minX, 20, accuracy: Self.tolerance, "Not 20 pt from the leading edge",
                           file: file, line: line)
            // The tabs' element starts 4 pt inside its glass.
            XCTAssertLessThanOrEqual(frame.maxX, tabs.minX - 4 - 8, "Too close to the menu, or over it",
                                     file: file, line: line)
            XCTAssertGreaterThan(frame.width, 200, "The bar is too narrow to read", file: file, line: line)
        } else {
            // The tab bar's own frame runs the full width on iOS 26; its
            // glass spans its buttons (the tabs and Search) plus a margin.
            let tabBar = app.tabBars.firstMatch
            let buttons = tabBar.buttons.allElementsBoundByIndex.map(\.frame).filter { !$0.isEmpty }
            let glass = buttons.reduce(CGRect.null) { $0.union($1) }
            XCTAssertFalse(glass.isNull, "No tab bar buttons", file: file, line: line)
            XCTAssertLessThanOrEqual(frame.maxY, tabBar.frame.minY + Self.tolerance, "The bar overlaps the tab bar",
                                     file: file, line: line)
            XCTAssertEqual(frame.midX, glass.midX, accuracy: 2, "The bar isn't centered on the tab bar",
                           file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX + 8, "The bar runs to the screen edge",
                                        file: file, line: line)
            XCTAssertLessThanOrEqual(frame.minX, glass.minX, "The bar starts inside the tab bar's first button",
                                     file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.maxX, glass.maxX, "The bar ends inside the tab bar's last button",
                                        file: file, line: line)
            XCTAssertLessThan(glass.minY - frame.maxY, 24, "The bar floats too far above the tab bar",
                              file: file, line: line)
        }
    }

    /// The second line starts with where the reader stopped (John,
    /// 2026-12-13), and holding the bar opens its menu: Go to Series,
    /// Favorite, Add to List, Download and Mark Chapter as Read.
    func testHoldMenuAndChapterFirst() {
        launch(["-demoOnDeck"])
        XCTAssertTrue(bar.waitForExistence(slow: 15), "No seeded On Deck bar")
        let value = String(describing: bar.value ?? "")
        XCTAssertTrue(value.hasPrefix("Chapter 3"), "The chapter isn't first: \(value)")
        bar.press(forDuration: 1.0)
        for id in ["onDeck.menu.openSeries", "poster.menu.favorite", "listMenu", "poster.menu.download",
                   "onDeck.menu.markRead"] {
            let item = id == "listMenu" ? app.buttons["Add to List"] : element(id)
            XCTAssertTrue(item.waitForExistence(slow: 5), "No \(id) in the hold menu:\n\(app.debugDescription)")
        }
        element("onDeck.menu.openSeries").tap()
        XCTAssertTrue(element("deepLink.close").waitForExistence(slow: 15),
                      "Go to Series didn't open the series page:\n\(app.debugDescription)")
        // It zoomed out of the bar, so a swipe down closes it, not only
        // its ✕ (John, 2026-12-20).
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(element("deepLink.close").waitForNonExistence(timeout: 5 * ciSlow),
                      "A swipe down didn't close the series page:\n\(app.debugDescription)")
        XCTAssertTrue(bar.waitForExistence(slow: 5), "The bar didn't come back")
    }

    /// Add to List > New List…: the name prompt's keyboard hides the bar,
    /// and the prompt stays (it's hosted outside the bar).
    func testNewListPromptStays() {
        launch(["-demoOnDeck"])
        XCTAssertTrue(bar.waitForExistence(slow: 15), "No seeded On Deck bar")
        bar.press(forDuration: 1.0)
        let addToList = app.buttons["Add to List"]
        XCTAssertTrue(addToList.waitForExistence(slow: 5), "No Add to List")
        addToList.tap()
        // A submenu's items don't keep their identifiers: find it by name.
        let new = app.buttons["New List…"]
        XCTAssertTrue(new.waitForExistence(slow: 5), "No New List…:\n\(app.debugDescription)")
        new.tap()
        let alert = app.alerts["New List"]
        XCTAssertTrue(alert.waitForExistence(slow: 5), "No name prompt:\n\(app.debugDescription)")
        sleep(2)
        XCTAssertTrue(alert.exists, "The name prompt closed by itself")
    }

    func testMarkAsReadMovesOnAndUndoPutsItBack() {
        launch(["-demoOnDeck"])
        XCTAssertTrue(bar.waitForExistence(slow: 15), "No seeded On Deck bar")
        bar.press(forDuration: 1.0)
        let mark = element("onDeck.menu.markRead")
        XCTAssertTrue(mark.waitForExistence(slow: 5), "No Mark as Read")
        mark.tap()
        let moved = NSPredicate { _, _ in String(describing: self.bar.value ?? "").hasPrefix("Chapter 4") }
        wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 10 * ciSlow)
        // Undo puts the bar back on chapter 3.
        let undo = app.buttons["undo.button"]
        XCTAssertTrue(undo.waitForExistence(slow: 5), "No Undo notice:\n\(app.debugDescription)")
        undo.tap()
        let back = NSPredicate { _, _ in String(describing: self.bar.value ?? "").hasPrefix("Chapter 3") }
        wait(for: [XCTNSPredicateExpectation(predicate: back, object: nil)], timeout: 10 * ciSlow)
    }

    func testSwipeSidewaysPutsItAway() {
        launch(["-demoOnDeck"])
        XCTAssertTrue(bar.waitForExistence(timeout: 15), "No seeded On Deck bar")
        let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let to = bar.coordinate(withNormalizedOffset: CGVector(dx: 1.3, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to)
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "A sideways swipe didn't put the bar away")
        XCTAssertFalse(app.buttons["undo.button"].waitForExistence(timeout: 2), "Swiping On Deck away offers no Undo (John 2026-12-14)")
    }

    /// Launched in each orientation: after a rotation the bar is drawn in
    /// its new place, but XCUI keeps reporting the old width on iOS 26-27
    /// (checked from screenshots, 2026-12-05), so each orientation gets its
    /// own launch.
    func testBothOrientationsKeepItsPlace() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            launch(["-demoOnDeck"])
            XCTAssertTrue(bar.waitForExistence(timeout: 15), "No seeded On Deck bar")
            sleep(2)
            checkPlacement()
            app.terminate()
        }
    }

    /// iPhone: scrolling down folds the tabs and the bar drops into their
    /// line; a tap on the tab left brings both back (John, 2026-12-21).
    func testScrollingDownFoldsTheTabs() throws {
        try XCTSkipIf(isPad, "The iPad menu never folds")
        launch(["-demoOnDeck", "-uiTestingTab", "settings"])
        XCTAssertTrue(bar.waitForExistence(slow: 15), "No seeded On Deck bar")
        let full = barFrame
        app.swipeUp()
        let dropped = NSPredicate { _, _ in self.barFrame.minY > full.minY + 40 }
        wait(for: [XCTNSPredicateExpectation(predicate: dropped, object: nil)], timeout: 5 * ciSlow)
        XCTAssertLessThan(barFrame.width, full.width - 80, "The bar isn't between the tabs")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "folded"
        shot.lifetime = .keepAlways
        add(shot)
        app.tabBars.buttons["Settings"].tap()
        let back = NSPredicate { _, _ in abs(self.barFrame.minY - full.minY) <= Self.tolerance }
        wait(for: [XCTNSPredicateExpectation(predicate: back, object: nil)], timeout: 5 * ciSlow)
    }

    /// iPhone: a pull past the page's end brings the folded tabs back, and iOS
    /// keeps the folded safe area: the last row and the Undo notice stay above
    /// the bar all the same.
    func testPageEndStaysClearWhenAPullBringsTheTabsBack() throws {
        try XCTSkipIf(isPad, "The iPad menu never folds")
        launch(["-demoOnDeck", "-uiTestingTab", "settings"])
        XCTAssertTrue(bar.waitForExistence(slow: 15), "No seeded On Deck bar")
        let full = barFrame
        app.swipeUp()
        var pulls = 0
        repeat {
            app.swipeUp(velocity: .fast)
            sleep(1)
            pulls += 1
        } while barFrame.minY > full.minY + Self.tolerance && pulls < 8
        XCTAssertEqual(barFrame.minY, full.minY, accuracy: Self.tolerance, "No pull past the end brought the tabs back")
        let tabBarTop = app.tabBars.firstMatch.frame.minY
        let lowest = app.cells.allElementsBoundByIndex.map(\.frame).filter { !$0.isEmpty && $0.minY < tabBarTop }.map(\.maxY).max() ?? 0
        XCTAssertLessThanOrEqual(lowest, barFrame.minY + Self.tolerance, "The last row ends under the bar")
        bar.press(forDuration: 1.0)
        element("onDeck.menu.markRead").tap()
        let undo = element("undo.bar")
        XCTAssertTrue(undo.waitForExistence(slow: 5), "No Undo notice")
        XCTAssertLessThanOrEqual(undo.frame.maxY, barFrame.minY, "The Undo notice is over the bar")
    }

    /// A page's end scrolls clear of the bar: the last poster row ends above it.
    /// Forms and pushed pages leave room too (John, 2026-12-13: Settings'
    /// last rows sat under the bar by its whole height): Settings, scrolled
    /// all the way down, has its last row above the bar.
    func testSettingsEndsAboveTheBar() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            launch(["-demoOnDeck", "-uiTestingTab", "settings"])
            XCTAssertTrue(bar.waitForExistence(slow: 15), "No seeded On Deck bar")
            let window = app.windows.firstMatch.frame
            // Drags from above the bar, not `swipeUp`: on iOS 27.2 that
            // didn't scroll Settings in iPhone landscape. Stop once three
            // drags in a row move nothing.
            let top = barFrame.minY
            let from = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: window.midX, dy: top - 20))
            let to = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: window.midX, dy: max(top - 20 - window.height * 0.6, window.minY + 60)))
            var still = 0
            var lastFrames: [CGRect] = []
            for _ in 0..<40 where still < 3 {
                from.press(forDuration: 0.05, thenDragTo: to)
                let frames = app.cells.allElementsBoundByIndex.map(\.frame)
                still = frames == lastFrames ? still + 1 : 0
                lastFrames = frames
            }
            sleep(1)
            // The page's rows, not a tab bar's (iPad has none: its menu
            // floats at the window's bottom).
            let tabBar = app.tabBars.firstMatch
            let pageBottom = tabBar.exists ? tabBar.frame.minY : window.maxY
            let rows = app.cells.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty && $0.frame.minY < pageBottom }
            let lowest = rows.map(\.frame.maxY).max() ?? 0
            XCTAssertGreaterThan(lowest, 0, "No Settings rows:\n\(app.debugDescription)")
            XCTAssertLessThanOrEqual(lowest, barFrame.minY + Self.tolerance,
                                     "\(orientation.rawValue): the last row ends at \(lowest), under the bar at \(barFrame.minY)")
            app.terminate()
        }
    }

    func testPagesScrollClearOfTheBar() {
        launch(["-demoOnDeck", "-uiTestingTab", "library"])
        XCTAssertTrue(bar.waitForExistence(timeout: 15), "No seeded On Deck bar")
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10), "Library didn't open")
        server.tap()
        let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 10), "No posters")
        // Swipe until the page stops moving (a long library on iPad mini
        // takes many swipes).
        var lastIDs: [String] = []
        for _ in 0..<40 {
            app.swipeUp(velocity: .fast)
            let ids = posters.allElementsBoundByIndex.filter(\.isHittable).map(\.identifier)
            if ids == lastIDs { break }
            lastIDs = ids
        }
        sleep(1)
        let lowest = posters.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
            .map(\.frame.maxY).max() ?? 0
        // A poster cell's tap area reaches into the gap under it (IOS-55),
        // so allow one row gap below the visible caption.
        XCTAssertLessThanOrEqual(lowest, barFrame.minY + 16,
                                 "The last posters end at \(lowest), under the bar at \(barFrame.minY)")
    }

    /// Collection's pages start right under the bar and its section dots with
    /// On Deck showing at launch: the bar's room once went above the pages
    /// too and pushed them down by 88 pt (John, 2026-12-20).
    func testCollectionPagesStartUnderTheBar() throws {
        try XCTSkipIf(isPad, "iPad puts the sections in the bar")
        launch(["-demoOnDeck", "-uiTestingTab", "history"])
        XCTAssertTrue(bar.waitForExistence(slow: 15), "No seeded On Deck bar")
        let pages = element("collection.pages")
        XCTAssertTrue(pages.waitForExistence(slow: 10), "No Collection pages")
        sleep(1)
        let barEnd: CGFloat = app.navigationBars.firstMatch.frame.maxY
        XCTAssertLessThanOrEqual(pages.frame.minY - barEnd, 24, "The pages start at \(pages.frame.minY), the bar ends at \(barEnd)")
    }

    func testCustomizeHomeTurnsItOff() {
        launch(["-demoOnDeck", "-uiTestingTab", "settings"])
        XCTAssertTrue(bar.waitForExistence(timeout: 15), "No seeded On Deck bar")
        let customize = app.buttons["settings.customizeHome"]
        XCTAssertTrue(customize.waitForExistence(timeout: 10), "No Customize Home row")
        customize.tap()
        let toggle = app.switches["homeLayout.onDeck"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "No Show On Deck switch")
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.switches.firstMatch.tap()
        // The switch itself first: a tap while the page still slides in
        // can miss it, which is the test's doing, not the bar's.
        if toggle.value as? String != "0" {
            sleep(1)
            if toggle.value as? String == "1" { toggle.switches.firstMatch.tap() }
        }
        XCTAssertEqual(toggle.value as? String, "0", "The switch didn't turn off")
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "Turning On Deck off left the bar")
    }

    /// An EPUB on deck carries Read Aloud's controls when a Read Aloud player is set
    /// (here a stand-in); play becomes pause. Back and forward need 340 pt.
    func testEPUBShowsReadAloudControls() {
        launch(["-demoOnDeck", "epub", "-demoReadAloud"])
        XCTAssertTrue(bar.waitForExistence(timeout: 15), "No seeded On Deck bar")
        let play = app.buttons["onDeck.readAloud.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5), "No Read Aloud play button")
        // A narrow bar (iPad mini upright) keeps play alone.
        let wide = barFrame.width >= 340
        XCTAssertEqual(app.buttons["onDeck.readAloud.back"].exists, wide, "Back, at width \(barFrame.width)")
        XCTAssertEqual(app.buttons["onDeck.readAloud.forward"].exists, wide, "Forward, at width \(barFrame.width)")
        XCTAssertEqual(play.label, "Read Aloud")
        play.tap()
        XCTAssertEqual(app.buttons["onDeck.readAloud.play"].label, "Pause")
    }

    /// Read Aloud is always installed on iOS, but reads only EPUBs: manga on deck has no controls.
    func testMangaHasNoReadAloudControls() {
        launch(["-demoOnDeck"])
        XCTAssertTrue(bar.waitForExistence(timeout: 15), "No seeded On Deck bar")
        XCTAssertFalse(app.buttons["onDeck.readAloud.play"].waitForExistence(timeout: 2), "Read Aloud controls on a manga")
    }
}
