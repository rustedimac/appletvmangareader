import XCTest

/// Page bookmarks: toggling from the reader (menu button and pressing up),
/// the reader menu's Bookmarks tab, the Bookmarks tab and series detail.
final class BookmarksUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var indicator: XCUIElement { app.staticTexts["reader.pageIndicator"] }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func expectIndicator(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(indicator, "label == '\(text)'", file: file, line: line)
    }

    /// Moves focus by geometry until `target` has it, then clicks.
    private func choose(_ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        moveFocus(to: target, file: file, line: line)
        remote.press(.select)
    }

    /// Moves focus by geometry until `target` has it, without clicking.
    private func moveFocus(to target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(target.waitForExistence(timeout: 8), "\(target) missing", file: file, line: line)
        var stuck = false
        for _ in 0..<25 {
            if isFocused(target) { break }
            let current = focused
            guard current.exists else { remote.press(.down); Thread.sleep(forTimeInterval: 0.35); continue }
            let a = current.frame, b = target.frame
            let vertical = b.midY > a.maxY || b.midY < a.minY
            // When a vertical move goes nowhere (no control straight above or
            // below), slide sideways toward the target first.
            if vertical && !stuck {
                remote.press(b.midY > a.maxY ? .down : .up)
            } else if b.midX > a.midX {
                remote.press(.right)
            } else {
                remote.press(.left)
            }
            Thread.sleep(forTimeInterval: 0.35)
            stuck = vertical && !stuck && focused.frame == a
        }
        XCTAssertTrue(isFocused(target), "Couldn't focus \(target). Focus: \(focusedDescription())", file: file, line: line)
    }

    private func launchReader() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"]
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectIndicator("1 / 6")
    }

    private func openMenu() {
        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        wait(element("reader.menu.mode"), "hasFocus == true")
    }

    private func closeMenu() {
        remote.press(.menu)
        wait(element("reader.menu"), "exists == false")
    }

    // MARK: Reader

    func testPressUpBookmarksThePageAndAgainRemovesIt() {
        launchReader()
        XCTAssertFalse(element("reader.bookmarked").exists)
        remote.press(.up)
        wait(element("reader.notice"), "label == 'Bookmarked page 1 · Press Up again to remove'")
        XCTAssertTrue(element("reader.bookmarked").waitForExistence(timeout: 5))

        // The ribbon follows the page.
        remote.press(.left)
        expectIndicator("2–3 / 6")
        wait(element("reader.bookmarked"), "exists == false")
        remote.press(.right)
        expectIndicator("1 / 6")
        XCTAssertTrue(element("reader.bookmarked").waitForExistence(timeout: 5))

        remote.press(.up)
        wait(element("reader.notice"), "label == 'Bookmark removed'")
        wait(element("reader.bookmarked"), "exists == false")
    }

    func testMenuButtonAndBookmarksTabJumpToPage() {
        launchReader()
        // Bookmark the wide page 4 from the menu.
        remote.press(.left)
        expectIndicator("2–3 / 6")
        remote.press(.left)
        expectIndicator("4 / 6")
        openMenu()
        let button = element("reader.menu.bookmark")
        XCTAssertEqual(button.value as? String, "off")
        choose(button)
        wait(button, "value == 'on'")
        closeMenu()
        XCTAssertTrue(element("reader.bookmarked").waitForExistence(timeout: 5))

        // Go back to the start, then jump to the bookmark from the menu.
        remote.press(.right)
        remote.press(.right)
        expectIndicator("1 / 6")
        openMenu()
        choose(element("reader.menu.tab.bookmarks"))
        let row = element("reader.menu.bookmark.demo-1.3")
        choose(row)
        wait(element("reader.menu"), "exists == false")
        expectIndicator("4 / 6")
        XCTAssertTrue(element("reader.bookmarked").exists)
    }

    /// Apple TV doesn't add or edit notes (John, 2026-12-08): the reader
    /// menu has no note button in its header or beside its bookmarks.
    func testReaderMenuHasNoNoteButtons() {
        launchReader()
        openMenu()
        let bookmark = element("reader.menu.bookmark")
        choose(bookmark)
        wait(bookmark, "value == 'on'")
        XCTAssertFalse(element("reader.menu.bookmarkNote").exists, "Header still has a note button")
        choose(element("reader.menu.tab.bookmarks"))
        XCTAssertTrue(element("reader.menu.bookmark.demo-1.0").waitForExistence(timeout: 5))
        XCTAssertFalse(element("reader.menu.bookmarkNote.demo-1.0").exists, "Bookmark row still has a note button")
    }

    func testBookmarkInAnotherChapterOpensThatChapter() {
        launchReader()
        remote.press(.up)  // bookmark chapter 1, page 1
        XCTAssertTrue(element("reader.bookmarked").waitForExistence(timeout: 5))
        openMenu()
        choose(element("reader.menu.tab.chapters"))
        choose(element("reader.menu.chapter.demo-3"))
        wait(element("reader.menu"), "exists == false")
        expectIndicator("1 / 4")
        XCTAssertFalse(element("reader.bookmarked").exists)

        openMenu()
        choose(element("reader.menu.tab.bookmarks"))
        choose(element("reader.menu.bookmark.demo-1.0"))
        expectIndicator("1 / 6")
        XCTAssertTrue(element("reader.bookmarked").waitForExistence(timeout: 5))
    }

    func testWebtoonMenuBookmark() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", "webtoon"]
        app.launch()
        XCTAssertTrue(element("reader.webtoon").waitForExistence(timeout: 15))
        remote.holdPlayPause()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5))
        let button = element("reader.menu.bookmark")
        choose(button)
        wait(button, "value == 'on'")
        choose(element("reader.menu.tab.bookmarks"))
        XCTAssertTrue(element("reader.menu.bookmark.demo-1.0").waitForExistence(timeout: 5))
    }

    // MARK: Library

    private func launchLibrary(tab: String, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-uiTestingTab", tab] + extra
        app.launch()
    }

    func testBookmarksTabListsAndOpensBookmarks() {
        launchLibrary(tab: "bookmarks")
        let row = element("bookmark.1-2.4")
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        XCTAssertTrue(element("bookmark.2-1.0").exists)
        XCTAssertTrue(element("bookmarks.series.1").exists)
        choose(row)
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        // Page 5 sits in the spread 4–5 (the cover is alone).
        expectIndicator("4–5 / 20")
        XCTAssertTrue(element("reader.bookmarked").waitForExistence(timeout: 5))
    }

    /// Apple TV shows notes read-only (John, 2026-12-08): no note button,
    /// so Down from the search box lands on the bookmark itself, and the
    /// focused row grows to show the whole note.
    func testBookmarkNotesAreReadOnlyAndWholeWhenFocused() {
        launchLibrary(tab: "bookmarks", extra: ["-demoBookmarkNote"])
        let row = element("bookmark.1-2.4")
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        XCTAssertFalse(element("bookmark.note.1-2.4").exists, "Bookmark row still has a note button")
        XCTAssertTrue(row.label.contains("ending here"), "Row label doesn't carry the note: \(row.label)")
        // Series 2 has the newest bookmark, so its group comes first.
        let first = element("bookmark.2-1.0")
        moveFocus(to: element("bookmarks.search"))
        remote.press(.down)
        wait(first, "hasFocus == true")
        remote.press(.down)
        wait(row, "hasFocus == true")
        Thread.sleep(forTimeInterval: 0.6)
        let focusedHeight = row.frame.height
        remote.press(.up)
        wait(first, "hasFocus == true")
        // Unfocused, the note is two lines again; focused it was taller.
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertGreaterThan(focusedHeight, row.frame.height + 40,
                             "Focused row (\(focusedHeight) pt) isn't taller than unfocused (\(row.frame.height) pt)")
        XCTAssertGreaterThan(row.frame.minY, first.frame.maxY, "Rows overlap")
    }

    /// Collection opens on Favorites; its Bookmarks section tab switches
    /// to the bookmarks, which open the reader as before.
    func testCollectionSwitchesToBookmarks() {
        launchLibrary(tab: "favorites")
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 15))
        choose(element("collection.section.bookmarks"))
        let row = element("bookmark.1-2.4")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Bookmarks didn't open")
        XCTAssertTrue(element("collection.section.bookmarks").isSelected)
        XCTAssertFalse(app.buttons["poster.1"].exists, "Favorites still shows")
        choose(row)
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
    }

    /// History and Stats open and draw; the Stats footnote sits under the
    /// tiles it explains, above the range tabs.
    func testCollectionHistoryAndStatsOpen() {
        launchLibrary(tab: "history", extra: ["-demoHistory"])
        XCTAssertTrue(element("collection.section.history").waitForExistence(timeout: 15))
        XCTAssertTrue(element("collection.section.history").isSelected)
        // -demoHistory: series 1 today, 2 yesterday, 3 and 4 this week, 5
        // earlier. Earlier sits below the fold (lazily built), so only the
        // first three are checked here.
        for group in ["today", "yesterday", "week"] {
            XCTAssertTrue(element("history.group.\(group)").waitForExistence(timeout: 10), "No \(group) group")
        }
        XCTAssertLessThan(element("history.1").frame.minY, element("history.2").frame.minY, "Newest first")
        // 12 pt slack: a focused row grows a little past its line.
        XCTAssertEqual(element("history.1").frame.minX, element("collection.sections").frame.minX, accuracy: 12,
                       "History rows off the section tabs' margin line")

        choose(element("collection.section.stats"))
        let chart = element("stats.chart")
        XCTAssertTrue(chart.waitForExistence(timeout: 10), "Stats didn't open")
        XCTAssertTrue(element("stats.more.allTime").exists, "No Totals row under More Stats")
        XCTAssertLessThan(element("stats.more").frame.maxY, element("stats.footnote").frame.minY,
                          "The footnote isn't under More Stats")
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Stats: the range tabs switch the range; Down from them goes through
    /// Most Read and More Stats to the calendar's days; a day opens what was
    /// read on it, each title opening its series. -demoHistory reads series
    /// 1 and then 2 today.
    /// With the feature gate locked (only a test can lock it), More Stats
    /// has no Reading Patterns row and What You Read shows only Genres and
    /// Tags.
    func testStatsPatternsHideWhenLocked() {
        launchLibrary(tab: "stats", extra: ["-demoHistory", "-featureGate", "locked"])
        XCTAssertTrue(element("stats.more.whatYouRead").waitForExistence(timeout: 15), "Stats didn't load")
        XCTAssertFalse(element("stats.more.patterns").exists, "Reading Patterns shows while locked")
        XCTAssertFalse(element("stats.more.achievements").exists, "Achievements shows while locked")
        XCTAssertFalse(element("stats.hiddenStats").exists, "Hidden Stats shows while locked")
        choose(element("stats.more.whatYouRead"))
        XCTAssertTrue(element("stats.genres").waitForExistence(timeout: 10), "What You Read didn't open")
        XCTAssertFalse(element("stats.authors").exists, "Authors shows while locked")
        XCTAssertFalse(element("stats.reading").exists, "The Reading tile shows while locked")
    }

    /// FAV-37: Rate in a series page's "…" menu, and Your Ratings at the end
    /// of What You Read, which Down reaches.
    func testRateASeriesAndSeeTheSpread() {
        launchLibrary(tab: "stats", extra: ["-demoHistory", "-demoRatings"])
        choose(element("stats.mostRead.1"))
        choose(app.buttons["series.more"])
        func item(_ title: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
        }
        choose(app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'series.more.rate' OR label BEGINSWITH 'Rate'")).firstMatch)
        XCTAssertTrue(item("3 Stars").waitForExistence(timeout: 5), "No stars to pick:\n\(app.debugDescription)")
        attachScreenshot("series-stars")
        choose(item("3 Stars"))
        // Back while the menu still closes, with nothing focused, leaves the app.
        let button = app.buttons["series.more"]
        for _ in 0..<25 where !isFocused(button) { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertTrue(isFocused(button), "Focus didn't come back to More:\n\(app.debugDescription)")
        // Back puts focus on Continue first when it's elsewhere on the page.
        remote.press(.menu)
        let more = element("stats.more.whatYouRead")
        if !more.waitForExistence(timeout: 4) { remote.press(.menu) }
        choose(more)
        let ratings = element("stats.ratings")
        for _ in 0..<16 where !ratings.exists || ratings.frame.maxY > app.frame.height {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(ratings.exists, "Down didn't reach Your Ratings:\n\(app.debugDescription)")
        XCTAssertEqual(element("stats.split.stars.3").value as? String, "3", "The rating picked isn't counted")
        attachScreenshot("stats-ratings")
    }

    /// More Stats (FAV-26): each row opens its page. What You Read, this
    /// month: Mystery (series 2 and 5, 152 min) leads Comedy (series 1 and
    /// 4, 112 min), every series has the tag "Demo", with one server and
    /// one format no Formats or Servers, and Languages has English (series
    /// 2 and 5) over Korean (1 and 4). Reading Patterns: the demo
    /// reading is at 9 and 12.
    func testStatsMorePagesOpen() {
        launchLibrary(tab: "stats", extra: ["-demoHistory"])
        let more = element("stats.more.whatYouRead")
        XCTAssertTrue(more.waitForExistence(timeout: 15), "No More Stats on Stats")
        XCTAssertLessThan(element("stats.mostRead").frame.maxY, more.frame.minY, "More Stats should be under Most Read")
        XCTAssertFalse(element("stats.genres").exists, "Genres should be behind More Stats")
        choose(more)
        XCTAssertTrue(element("stats.page.whatYouRead").waitForExistence(timeout: 10), "What You Read didn't open")
        // All: a calendar month can start after the demo's two weeks.
        choose(element("stats.range.all"))
        let mystery = element("stats.facet.genre.mystery"), comedy = element("stats.facet.genre.comedy")
        XCTAssertTrue(mystery.waitForExistence(timeout: 8), "Mystery isn't under Genres")
        XCTAssertLessThan(mystery.frame.minY, comedy.frame.minY, "Genres aren't most time first")
        XCTAssertTrue(element("stats.facet.tag.demo").exists, "Demo isn't under Tags")
        let authors = element("stats.authors")
        XCTAssertTrue(authors.exists, "No Authors under Genres")
        XCTAssertLessThan(element("stats.genres").frame.maxY, authors.frame.minY, "Authors should be under Genres")
        XCTAssertFalse(element("stats.formats").exists, "Formats shows with one format")
        XCTAssertFalse(element("stats.servers").exists, "Servers shows with one server")
        XCTAssertFalse(element("stats.modes").exists, "Paged or Vertical shows with paged reading only")
        let english = element("stats.split.language.English"), korean = element("stats.split.language.Korean")
        XCTAssertTrue(english.exists, "No English under Languages:\n\(app.debugDescription)")
        XCTAssertLessThan(english.frame.minY, korean.frame.minY, "Languages aren't most time first")
        XCTAssertFalse(element("stats.weekCompare").exists, "This Week vs Last Week shows under All")
        attachScreenshot("stats-what-you-read")

        // A state tile takes focus and lists its series; Back returns to the
        // page. The tiles come last, built as Down scrolls to them.
        var tile: XCUIElement? { ["stats.reading", "stats.paused", "stats.finished"].map { element($0) }.first { $0.exists } }
        for _ in 0..<10 where tile == nil {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertNotNil(tile, "No Reading, Paused or Finished tile")
        if let tile {
            choose(tile)
            let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'stats.state.series.'"))
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "The tile didn't list its series")
            choose(element("stats.state.order.percentRead"))
            attachScreenshot("stats-state-list")
            remote.press(.menu)
            XCTAssertTrue(element("stats.page.whatYouRead").waitForExistence(timeout: 10), "Back didn't return to What You Read")
        }

        // The tiles sit under the lists, so the page is scrolled: the
        // first Back returns to the top, the next to Stats.
        remote.press(.menu)
        if !element("stats.more.patterns").waitForExistence(timeout: 4) { remote.press(.menu) }
        XCTAssertTrue(element("stats.more.patterns").waitForExistence(timeout: 10), "Back didn't return to Stats")
        choose(element("stats.more.patterns"))
        XCTAssertTrue(element("stats.page.patterns").waitForExistence(timeout: 10), "Reading Patterns didn't open")
        let weekdays = element("stats.weekdays"), dayParts = element("stats.dayParts")
        XCTAssertTrue(weekdays.waitForExistence(timeout: 8), "No Days of the Week")
        XCTAssertEqual(weekdays.frame.minY, dayParts.frame.minY, accuracy: 1, "Time of Day should sit beside Days of the Week")
        XCTAssertTrue(element("stats.pattern.morning").exists, "No Morning bar")
        XCTAssertTrue(element("stats.books.wordsPace").exists, "No Words a Minute in Books")
        attachScreenshot("stats-patterns")
        // The tiles, the lists and the grid take focus, so Down scrolls to it.
        for _ in 0..<7 where focused.identifier != "stats.weekdayHours.grid" {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(focused.identifier, "stats.weekdayHours.grid", "Weekday by Hour took no focus. Focus: \(focusedDescription())")
        let hours = element("stats.weekdayHours")
        XCTAssertTrue(hours.exists && hours.frame.maxY <= app.frame.maxY, "Weekday by Hour should scroll into view")
        attachScreenshot("stats-weekday-hours")
        // Back from down the page first returns to the top, then to Stats.
        remote.press(.menu)
        if !element("stats.more.achievements").waitForExistence(timeout: 4) { remote.press(.menu) }

        // Achievements (FAV-27): the demo's reading passes the first hour.
        XCTAssertTrue(element("stats.more.achievements").waitForExistence(timeout: 10), "Back didn't return to Stats")
        // The page's end: its last row brings the footnote on screen.
        moveFocus(to: element("stats.more.allTime"))
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertLessThanOrEqual(element("stats.footnote").frame.maxY, app.frame.maxY, "The footnote stays under the screen's edge")
        attachScreenshot("stats-page-end")
        choose(element("stats.more.achievements"))
        let time = element("stats.achievement.timeRead")
        XCTAssertTrue(time.waitForExistence(timeout: 10), "Achievements didn't open")
        XCTAssertTrue(time.label.contains("1 h"), "Time Read should show its first step: \(time.label)")
        // The cards take focus, so Down walks the page (it scrolls only by focus).
        for _ in 0..<3 where !focused.identifier.hasPrefix("stats.achievement.") {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(focused.identifier.hasPrefix("stats.achievement."),
                      "No ladder card took focus. Focus: \(focusedDescription())")
        attachScreenshot("stats-achievements")
    }

    func testStatsRangeAndDayOpen() {
        launchLibrary(tab: "stats", extra: ["-demoHistory"])
        let week = element("stats.range.week")
        XCTAssertTrue(week.waitForExistence(timeout: 15), "No range tabs on Stats")
        XCTAssertTrue(element("stats.range.month").isSelected, "Stats should open on Month")
        attachScreenshot("stats-month")
        // The period (FAV-29): on Week (last week always has demo reading),
        // Down from the range tabs, Left steps back a week, Select comes
        // back to this one.
        choose(week)
        wait(week, "isSelected == true")
        remote.press(.down)
        Thread.sleep(forTimeInterval: 0.6)
        let period = element("stats.period")
        XCTAssertEqual(focused.identifier, "stats.period",
                       "Down from the range tabs didn't reach the period. Focus: \(focusedDescription())")
        let thisWeek = period.label
        remote.press(.left)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertNotEqual(period.label, thisWeek, "Left didn't step back a week")
        attachScreenshot("stats-last-week")
        remote.press(.select)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(period.label, thisWeek, "Select didn't come back to this week")
        // All, not Week: a calendar week can start today, and the demo's
        // reading lies over the last two weeks.
        let all = element("stats.range.all")
        choose(all)
        wait(all, "isSelected == true")
        XCTAssertFalse(period.exists, "All has no period to step")

        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        let today = element("stats.day.\(format.string(from: Date()))")
        // Most Read, under the chart: series 2 (120 min) leads series 1
        // (67 min).
        let top = element("stats.mostRead.2"), next = element("stats.mostRead.1")
        XCTAssertTrue(top.waitForExistence(timeout: 8), "Series 2 isn't under Most Read")
        XCTAssertLessThan(top.frame.minY, next.frame.minY, "Most Read isn't most time first")
        // Hidden Stats (FAV-16): nothing is reached here, so nothing shows.
        XCTAssertFalse(element("stats.hiddenStats").exists, "Hidden Stats shows before any is reached")
        XCTAssertFalse(today.exists, "All shows a calendar")
        // From the leading tab: below All (the last tab) lies Most Read.
        moveFocus(to: week)
        remote.press(.down)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(focused.identifier, "stats.hideTitles",
                       "Down from the range tabs didn't reach Hide Titles (FAV-22). Focus: \(focusedDescription())")
        remote.press(.down)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(focused.identifier.hasPrefix("stats.mostRead."),
                      "Down from Hide Titles didn't reach Most Read. Focus: \(focusedDescription())")
        attachScreenshot("stats-all-most-read")
        // Month: its calendar is over Most Read, past Hide Titles.
        choose(element("stats.range.month"))
        XCTAssertTrue(today.waitForExistence(timeout: 8), "Today isn't on the calendar")
        XCTAssertLessThan(today.frame.maxY, element("stats.mostRead").frame.minY, "The calendar should be over Most Read")
        for _ in 0..<5 where !focused.identifier.hasPrefix("stats.day.") {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(focused.identifier.hasPrefix("stats.day."),
                      "Down from the range tabs didn't reach a day. Focus: \(focusedDescription())")
        attachScreenshot("stats-month-calendar")
        choose(today)

        XCTAssertTrue(element("stats.day.title").waitForExistence(timeout: 10), "The day didn't open")
        let first = element("stats.day.series.1"), second = element("stats.day.series.2")
        XCTAssertTrue(first.waitForExistence(timeout: 8), "Series 1 isn't listed for today")
        XCTAssertTrue(second.exists, "Series 2 isn't listed for today")
        XCTAssertLessThan(first.frame.minY, second.frame.minY, "Titles aren't in the order they were read")
        attachScreenshot("stats-day")
        choose(first)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10), "The title didn't open its series")
    }

    /// Reading goals (FAV-15): with goals set, today's ring and the year's
    /// bar sit side by side under the first tiles; locked, neither shows.
    func testStatsGoalsShowWhenSet() {
        launchLibrary(tab: "stats", extra: ["-demoHistory", "-demoGoals", "-demoJapaneseGoal"])
        let daily = element("stats.goals.daily"), yearly = element("stats.goals.yearly")
        XCTAssertTrue(daily.waitForExistence(timeout: 15), "No daily goal card on Stats")
        XCTAssertTrue(yearly.exists, "No yearly goal card on Stats")
        XCTAssertTrue(element("stats.goals.japanese").exists, "No Japanese goal card on Stats")
        XCTAssertEqual(daily.frame.minY, yearly.frame.minY, accuracy: 1, "The goal cards should sit side by side")
        XCTAssertLessThan(daily.frame.maxY, element("stats.range.week").frame.minY, "Goals should be above the range tabs")
        attachScreenshot("stats-goals")
    }

    func testStatsGoalsHideWhenLocked() {
        launchLibrary(tab: "stats", extra: ["-demoHistory", "-demoGoals", "-featureGate", "locked"])
        XCTAssertTrue(element("stats.range.week").waitForExistence(timeout: 15), "Stats didn't load")
        XCTAssertFalse(element("stats.goals.daily").exists, "The daily goal shows while locked")
        XCTAssertFalse(element("stats.goals.yearly").exists, "The yearly goal shows while locked")
        XCTAssertFalse(element("stats.more.goals").exists, "The Goals page row shows while locked")
    }

    func testReadingGoalsPageOpensFromSettings() {
        launchLibrary(tab: "settings")
        let row = element("settings.readingGoals")
        focus(row, .down, maxPresses: 40)
        remote.press(.select)
        XCTAssertTrue(element("goals.daily").waitForExistence(timeout: 10), "Reading Goals didn't open")
        XCTAssertTrue(element("goals.yearly").exists, "No Yearly Goal row")
        XCTAssertTrue(element("goals.restDays").exists, "No Rest Days row")
        XCTAssertTrue(element("goals.japanese").exists, "No Daily Japanese row")
        attachScreenshot("reading-goals")
    }

    /// Settings > History and Stats has Show Stats and Pause Stats (FAV-17).
    func testStatsSwitchesAreInSettings() {
        launchLibrary(tab: "settings")
        focus(element("settings.pauseStats"), .down, maxPresses: 40)
        XCTAssertTrue(element("settings.showStats").exists, "No Show Stats row")
        attachScreenshot("settings-history-stats")
    }

    /// Settings > Clear History & Stats: the page opens with its range and
    /// two switches, Clear asks first, and confirming goes back to Settings.
    func testClearHistoryAsksFirst() {
        launchLibrary(tab: "settings", extra: ["-demoHistory"])
        // Straight down the form: a sideways press in the tab bar would
        // change tabs.
        let row = element("settings.clearHistory")
        focus(row, .down, maxPresses: 40)
        remote.press(.select)
        let clear = element("clearHistory.clear")
        XCTAssertTrue(clear.waitForExistence(timeout: 10), "Clear History & Stats didn't open")
        XCTAssertTrue(element("clearHistory.range").exists, "No Time Range row")
        XCTAssertTrue(element("clearHistory.history").exists, "No History List switch")
        XCTAssertTrue(element("clearHistory.readingTime").exists, "No Reading Time switch")
        attachScreenshot("clear-history")
        focus(clear, .down)
        remote.press(.select)
        let confirm = element("clearHistory.confirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 8), "Clear didn't ask first")
        attachScreenshot("clear-history-confirm")
        // The dialog opens on Cancel; where Clear sits beside it is the
        // system's choice, so try every side.
        let sides: [XCUIRemote.Button] = [.right, .left, .up, .down]
        for step in 0..<8 where !isFocused(confirm) {
            remote.press(sides[step % sides.count])
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(isFocused(confirm), "Couldn't focus Clear in the dialog. Focus: \(focusedDescription())")
        remote.press(.select)
        wait(clear, "exists == false")
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Not back on Settings after clearing")
    }

    /// With History open, coming down from the tab bar lands on the open
    /// History tab, never on Stats beside it.
    func testSectionTabsTakeFocusOnTheOpenTab() {
        launchLibrary(tab: "history", extra: ["-demoHistory"])
        let history = element("collection.section.history")
        XCTAssertTrue(history.waitForExistence(timeout: 15))
        // Up until the app's tab bar has focus, then Down once.
        for _ in 0..<4 where !app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.4)
        }
        remote.press(.down)
        wait(history, "hasFocus == true")
        XCTAssertFalse(element("collection.section.stats").hasFocus, "Focus went to the nearest tab")
    }

    func testSeriesDetailShowsBookmarks() {
        launchLibrary(tab: "favorites")
        let poster = app.buttons["poster.1"]
        choose(poster)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10))
        XCTAssertTrue(element("series.bookmarks").waitForExistence(timeout: 10))
        let card = element("series.bookmark.1-2.4")
        XCTAssertTrue(card.exists)
        choose(card)
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        expectIndicator("4–5 / 20")
    }
}
