import XCTest

/// TV-SERIES-FOCUS: the Apple TV series page's focus map, Back and
/// description (John, 2026-12-08).
/// - Down from Continue and Favorite reaches the first bookmark; from
///   More, All Releases.
/// - The chapter order button sits on the Chapters line right of Chapter
///   Layout, not with Favorite and More (John, 2026-12-16).
/// - From a bookmark Right is All Releases; from All Releases Left is the
///   bookmark and Up is More.
/// - Left from Continue is the cover, even when the tags wrap.
/// - Back from anywhere but Continue puts focus on Continue; Back on
///   Continue leaves the page, scrolled or not, and after the Release
///   menu was used it never leaves the app.
/// - The description opens and closes with focus staying on it.
final class SeriesFocusUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    /// Opens a series straight from a link (Back from it returns to Home).
    private func open(_ link: String, extra: [String] = [], appearance: String? = nil) {
        app = XCUIApplication()
        var args = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", link] + extra
        if let appearance { args += ["-uiTestingAppearance", appearance] }
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(continueButton.waitForExistence(timeout: 15), "the series page didn't open")
        waitForFocus(continueButton, timeout: 10)
    }

    /// Demo Suwayomi's series 1: two release groups and a bookmark.
    private func openReleaseSeries(appearance: String? = nil) {
        open("series:Demo Suwayomi:1", extra: ["-demoReleases", "-demoReleaseBookmark"], appearance: appearance)
        XCTAssertTrue(release.waitForExistence(timeout: 10), "no Release menu")
        XCTAssertTrue(bookmark.waitForExistence(timeout: 10), "no bookmark")
    }

    private var continueButton: XCUIElement { app.buttons["series.continue"] }
    private var title: XCUIElement { app.buttons["series.title"] }
    private var release: XCUIElement { app.buttons["series.release"] }
    private var bookmark: XCUIElement { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.bookmark.'")).firstMatch }

    /// True when `element` has focus. A tvOS `Menu` (the Release menu)
    /// reports focus on an inner element with no identifier, so a focused
    /// element whose center lies inside `element`'s frame counts too.
    private func hasFocus(_ element: XCUIElement) -> Bool {
        if element.hasFocus { return true }
        guard element.exists else { return false }
        let frame = element.frame.insetBy(dx: -20, dy: -20)
        return app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true"))
            .allElementsBoundByIndex.contains { focused in
                let f = focused.frame
                return f.width < frame.width + 80 && frame.contains(CGPoint(x: f.midX, y: f.midY))
            }
    }

    private func waitForFocus(_ element: XCUIElement, timeout: TimeInterval = 4,
                              file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if hasFocus(element) { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("\(element.identifier) didn't take focus. Focus: \(focusedDescription()) frame \(element.frame)",
                file: file, line: line)
    }

    /// Presses `button` once and checks where focus went.
    private func press(_ button: XCUIRemote.Button, goesTo element: XCUIElement,
                       file: StaticString = #filePath, line: UInt = #line) {
        remote.press(button)
        waitForFocus(element, file: file, line: line)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Back leaves the series page for Home.
    private func assertBackLeaves(file: StaticString = #filePath, line: UInt = #line) {
        remote.press(.menu)
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10),
                      "Back on Continue didn't return to Home. Focus: \(focusedDescription())", file: file, line: line)
        XCTAssertEqual(app.state, .runningForeground, "Back left the app", file: file, line: line)
    }

    // MARK: Tests

    func testFocusMapWithBookmarkAndReleases() {
        // Every step reports, so one run shows the whole map.
        continueAfterFailure = true
        openReleaseSeries()
        let favorite = app.buttons["series.favorite"]
        let sort = app.buttons["series.sort"]
        let more = app.buttons["series.more"]
        shot("series page with bookmark and releases")

        // Continue and Favorite go down to the bookmark, and Up from it
        // comes back to Continue.
        press(.down, goesTo: bookmark)
        press(.up, goesTo: continueButton)
        press(.right, goesTo: favorite)
        press(.down, goesTo: bookmark)
        // Bookmark ⇄ All Releases.
        press(.right, goesTo: release)
        press(.left, goesTo: bookmark)
        press(.right, goesTo: release)
        // Up from All Releases is More, and Down from More is All Releases.
        press(.up, goesTo: more)
        press(.down, goesTo: release)
        // The sort button is on the Chapters line: All Releases, Chapter
        // Layout, then the order button, on one line.
        press(.right, goesTo: app.buttons["series.chapterLayout"])
        press(.right, goesTo: sort)
        XCTAssertEqual(sort.frame.midY, release.frame.midY, accuracy: 4, "the order button left the Chapters line")
        XCTAssertGreaterThan(sort.frame.minY, more.frame.maxY, "the order button is still with Favorite and More")
        shot("order button focused")
        press(.left, goesTo: app.buttons["series.chapterLayout"])
        press(.left, goesTo: release)
        shot("All Releases focused")

        // Back: Continue first, then out of the page.
        press(.menu, goesTo: continueButton)
        XCTAssertTrue(title.exists, "Back from All Releases left the page")
        assertBackLeaves()
    }

    /// Picking a release closes the menu; Back then goes to Continue and
    /// the app stays open (it used to quit to the Apple TV Home screen).
    func testBackAfterReleaseMenuStaysInTheApp() {
        openReleaseSeries()
        press(.down, goesTo: bookmark)
        press(.right, goesTo: release)
        remote.press(.select)
        // The menu's rows: "All Releases (8)", then each team. Any element
        // kind: tvOS menus show their rows as cells, buttons or text.
        let all = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'All Releases ('")).firstMatch
        let team = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Lantern Scans'")).firstMatch
        XCTAssertTrue(team.waitForExistence(timeout: 5) || all.exists,
                      "the Release menu didn't open. Focus: \(focusedDescription())\n\(app.debugDescription.prefix(4000))")
        Thread.sleep(forTimeInterval: 0.6)
        shot("Release menu open")
        if !all.hasFocus { focus(all, .up, maxPresses: 4) }
        remote.press(.select)
        // The menu closes and focus comes back to All Releases.
        waitForFocus(release, timeout: 5)
        Thread.sleep(forTimeInterval: 0.5)
        shot("Release menu closed")

        press(.menu, goesTo: continueButton)
        XCTAssertEqual(app.state, .runningForeground, "Back after the Release menu left the app")
        XCTAssertTrue(title.exists, "Back after the Release menu left the page")
        assertBackLeaves()
    }

    /// Back from down in the chapters goes to Continue; Back on Continue
    /// leaves right away, even with the page still scrolled down a little
    /// (it used to scroll up to the top bar first).
    func testBackFromChaptersGoesToContinueThenLeaves() {
        open("series:Demo Kavita:3")
        let top = title.frame
        for _ in 0..<6 {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertLessThan(title.frame.minY, top.minY - 60, "the page didn't scroll down")
        XCTAssertTrue(focusedDescription().contains("chapter."), "focus isn't on a chapter: \(focusedDescription())")

        press(.menu, goesTo: continueButton)
        Thread.sleep(forTimeInterval: 0.6)
        shot("Back from the chapters: Continue")
        assertBackLeaves()
    }

    /// Up and Down stop at every row of the header, whichever tag is focused:
    /// Up from "+N", with nothing right above it, used to skip to the tab
    /// bar or go nowhere, and Down from the tab bar landed on the title or
    /// on Continue by chance (John, 2026-12-22).
    func testHeaderRowsFromTheTabBarAndBack() {
        continueAfterFailure = true
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoManyTags"])
        openFocusedPoster(app)
        waitForFocus(continueButton, timeout: 10)
        let synopsis = app.buttons["series.synopsis"]
        let firstTag = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.tag.'")).firstMatch
        let moreTags = app.buttons["series.tags.more"]
        let author = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.author.'")).firstMatch
        let location = app.buttons["series.location"]
        let tab = app.tabBars.buttons["Home"]
        for _ in 0..<3 {
            press(.up, goesTo: synopsis)
            press(.up, goesTo: firstTag)
            for _ in 0..<6 where !hasFocus(moreTags) {
                remote.press(.right)
                Thread.sleep(forTimeInterval: 0.4)
            }
            press(.up, goesTo: location)
            press(.up, goesTo: author)
            press(.up, goesTo: title)
            press(.up, goesTo: tab)
            // The page is still scrolling up; a Down in that moment is lost.
            Thread.sleep(forTimeInterval: 0.5)
            press(.down, goesTo: continueButton)
            // It stays there.
            Thread.sleep(forTimeInterval: 0.8)
            waitForFocus(continueButton, timeout: 0.5)
        }
        for row in [synopsis, firstTag, location, author, title] { press(.up, goesTo: row) }
        for row in [author, location, firstTag, synopsis] { press(.down, goesTo: row) }
        press(.down, goesTo: continueButton)
        shot("header")
    }

    /// Back from the chapters shows the page's whole top: focus on Continue,
    /// the title back in place and the tab bar on screen (John, 2026-12-22).
    func testBackToContinueShowsTheTabBar() {
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoLongSeries", "60"])
        openFocusedPoster(app)
        waitForFocus(continueButton, timeout: 10)
        let tab = app.tabBars.buttons["Home"]
        press(.up, goesTo: app.buttons["series.synopsis"])
        for _ in 0..<5 where !hasFocus(tab) {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.5)
        }
        let top = title.frame.midY, bar = tab.frame.midY
        for presses in [3, 14] {
            focus(continueButton)
            for _ in 0..<presses {
                remote.press(.down)
                Thread.sleep(forTimeInterval: 0.4)
            }
            press(.menu, goesTo: continueButton)
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(continueButton.hasFocus, "Continue lost focus: \(focusedDescription())")
            XCTAssertEqual(title.frame.midY, top, accuracy: 12, "the page isn't at its top after \(presses) rows")
            XCTAssertEqual(tab.frame.midY, bar, accuracy: 12, "the tab bar isn't back after \(presses) rows")
            shot("Back after \(presses) rows")
        }
    }

    /// Pencil and paintbrush icons before the author buttons when the server
    /// names an artist (John, 2026-12-20); series 7 has a long artist name.
    func testWriterAndArtistRoles() {
        for appearance in ["dark", "light"] {
            open("series:Demo Kavita:7", extra: ["-demoAuthors"], appearance: appearance)
            XCTAssertTrue(app.buttons["series.author.Pax Holloway"].waitForExistence(timeout: 10), "no writer")
            let artist = app.buttons["series.author.Bartholomew Featherstonehaugh-Quill"]
            XCTAssertTrue(artist.exists, "no artist")
            XCTAssertTrue(artist.label.hasPrefix("Artist"), artist.label)
            shot("series-credits-\(appearance)")
        }
    }

    /// Left from Continue is the cover when the tags wrap to two or more
    /// rows and Continue sits below the cover's bottom edge (John,
    /// 2026-12-08). Three tags show before "+N", so the test opens the
    /// rest first, then Back puts focus on Continue.
    func testLeftFromContinueReachesCoverWithWrappedTags() {
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoManyTags"])
        openFocusedPoster(app)
        waitForFocus(continueButton, timeout: 10)
        let more = app.buttons["series.tags.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "no +N chip")
        let tab = app.tabBars.buttons["Home"]
        let top = title.frame.midY, bar = tab.frame.midY
        XCTAssertGreaterThan(title.frame.minY, tab.frame.maxY, "the page didn't open at its top")
        press(.up, goesTo: app.buttons["series.synopsis"])
        remote.press(.up)
        for _ in 0..<6 where !hasFocus(more) {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
        }
        waitForFocus(more)
        remote.press(.select)
        XCTAssertTrue(app.buttons["series.tags.less"].waitForExistence(timeout: 5), "+N didn't show the rest")
        press(.menu, goesTo: continueButton)
        let tags = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.tag.'")).allElementsBoundByIndex
        XCTAssertGreaterThan(Set(tags.map { Int($0.frame.minY.rounded()) }).count, 1, "the tags didn't wrap")
        Thread.sleep(forTimeInterval: 1.2)
        shot("tags wrapped")
        XCTAssertEqual(title.frame.midY, top, accuracy: 12, "Back didn't show the page's top")
        XCTAssertEqual(tab.frame.midY, bar, accuracy: 12, "Back didn't show the tab bar")
        press(.left, goesTo: app.buttons["series.cover"])
    }

    /// More opens the description in place and Less closes it, with
    /// focus on the description both times (closing it used to scroll up
    /// and put focus on Start Reading). The chapter rows stay on screen
    /// while it's open.
    func testDescriptionKeepsFocusWhenOpenedAndClosed() {
        open("series:Demo Kavita:3")
        let synopsis = app.buttons["series.synopsis"]
        XCTAssertTrue(synopsis.waitForExistence(timeout: 10))
        XCTAssertEqual(synopsis.value as? String, "collapsed")
        let collapsed = synopsis.frame.height
        press(.up, goesTo: synopsis)
        Thread.sleep(forTimeInterval: 0.6)
        // Measured with focus on it: a focused description is drawn larger.
        let collapsedFocused = synopsis.frame.height
        shot("description collapsed")
        remote.press(.select)
        XCTAssertTrue(waitFor(synopsis, "value == 'expanded'"))
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertGreaterThan(synopsis.frame.height, collapsed + 20, "More didn't open the description")
        waitForFocus(synopsis)
        shot("description expanded")
        remote.press(.select)
        XCTAssertTrue(waitFor(synopsis, "value == 'collapsed'"))
        Thread.sleep(forTimeInterval: 1)
        waitForFocus(synopsis)
        XCTAssertFalse(continueButton.hasFocus, "closing the description moved focus to Start Reading")
        XCTAssertEqual(synopsis.frame.height, collapsedFocused, accuracy: 2, "Less didn't close the description")
    }

    /// Light and Dark: the page's ground follows the appearance, and
    /// shots of the page with the bookmark, All Releases focused, for a
    /// look at both.
    func testLightAndDarkScreenshots() {
        for appearance in ["light", "dark"] {
            openReleaseSeries(appearance: appearance)
            // The page's ground follows the appearance (a linked series
            // opens on a full-screen cover, which once stayed black in
            // Light under dark text).
            let ground = AppearancePixels.medianLuminance(of: app.screenshot().image)
            XCTAssertNotNil(ground, "no screenshot pixels")
            if appearance == "light" {
                XCTAssertGreaterThan(ground ?? 0, 0.6, "Light: the page ground is dark")
            } else {
                XCTAssertLessThan(ground ?? 1, 0.3, "Dark: the page ground is light")
            }
            shot("\(appearance): Continue focused")
            press(.up, goesTo: app.buttons["series.synopsis"])
            remote.press(.select)
            Thread.sleep(forTimeInterval: 0.8)
            shot("\(appearance): description open")
            remote.press(.select)
            Thread.sleep(forTimeInterval: 0.6)
            press(.down, goesTo: continueButton)
            press(.down, goesTo: bookmark)
            press(.right, goesTo: release)
            Thread.sleep(forTimeInterval: 0.5)
            shot("\(appearance): All Releases focused")
            app.terminate()
        }
    }

    private func waitFor(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 5) -> Bool {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter().wait(for: [exp], timeout: timeout) == .completed
    }
}
