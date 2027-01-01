import XCTest

/// iPhone and iPad: Settings > History and Privacy > History and Stats
/// (docs/COLLECTION.md, TESTING_GUIDE FAV-17). Show Stats is on and Pause Stats off until
/// changed; with Show Stats off, Collection has no Stats section.
final class StatsSettingsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    /// A menu item by identifier, or by the start of its title: iOS 27
    /// menus don't always carry identifiers through.
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        let item = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, title)).firstMatch
        _ = item.waitForExistence(slow: 5)
        return item
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Scrolls the page until `id` is on screen: down first, then back up
    /// for a control above where the page is (Hide Titles sits above Most
    /// Read since More Stats moved the main page round).
    @discardableResult
    private func show(_ id: String) -> XCUIElement {
        let row = element(id)
        var swipes = 0
        while !(row.exists && row.isHittable), swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        swipes = 0
        while !(row.exists && row.isHittable), swipes < 12 {
            app.swipeDown()
            swipes += 1
        }
        row.scrolledIntoView(in: app) // clear of the tab bar
        XCTAssertTrue(row.exists && row.isHittable, "No \(id) on screen:\n\(app.debugDescription)")
        return row
    }

    private func tab(_ title: String) {
        // iPhone tab bar, or the iPad tab menu.
        let label = NSPredicate(format: "label == %@", title)
        let inBar = app.tabBars.buttons[title]
        let button = app.buttons.matching(label).firstMatch
        let cell = app.cells.matching(label).firstMatch
        // Scrolling folds the iPhone's tabs into the open one: a tap on it
        // brings the others back.
        let folded = app.tabBars.buttons.matching(NSPredicate(format: "label != 'Search'")).firstMatch
        if !inBar.exists, folded.exists { folded.tap() }
        _ = inBar.waitForExistence(slow: 5) || button.exists || cell.waitForExistence(slow: 2)
        if inBar.exists { inBar.tap() } else if button.exists { button.tap() } else { cell.tap() }
    }

    /// FAV-19: a Stats tile reads its label before its number and has no
    /// note to open.
    func testATileReadsLabelFirst() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "stats"]
        app.launch()
        let today = element("stats.today")
        XCTAssertTrue(today.waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        XCTAssertTrue(today.label.hasPrefix("Today"), "Label not first: \(today.label)")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "stats-tiles"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// FAV-32: Words counts what Send to Anki sent (悩む in the demo).
    func testWordsCountsWhatWasSentToAnki() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoWords", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        show("stats.more.words").tap()
        let sent = element("stats.words.anki")
        XCTAssertTrue(sent.waitForExistence(slow: 8), "No Sent to Anki tile:\n\(app.debugDescription)")
        XCTAssertTrue(sent.label.hasSuffix("1"), "Not one word sent: \(sent.label)")
        keep("stats-words-anki")
    }

    /// The visual elements sheet's marks (John 2026-12-20), in Light and
    /// Dark: the orange goal ring and square bars, the streak's week of
    /// dots, and Continue Reading cards with the square bar.
    func testRingsBarsAndWeekDotsInLightAndDark() {
        for appearance in ["light", "dark"] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-demoGoals",
                                   "-uiTestingAppearance", appearance, "-uiTestingTab", "stats"]
            app.launch()
            XCTAssertTrue(element("stats.goals.daily").waitForExistence(slow: 15), "No goal ring:\n\(app.debugDescription)")
            XCTAssertTrue(element("stats.streak").exists, "No Streak tile")
            keep("stats-rings-\(appearance)")
            turn(.landscapeLeft)
            keep("stats-rings-\(appearance)-landscape")
            turn(.portrait)

            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoContinueReading", "-continueReadingStyle", "card",
                                   "-uiTestingAppearance", appearance]
            app.launch()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'continueCard.'")).firstMatch
                .waitForExistence(slow: 15), "No Continue Reading card:\n\(app.debugDescription)")
            keep("home-cards-\(appearance)")
            turn(.landscapeLeft)
            keep("home-cards-\(appearance)-landscape")
            turn(.portrait)
        }
    }

    /// FAV-15: with a daily goal, Reading Goals offers its reminder, and
    /// the time shows once it's on.
    func testTheDailyGoalOffersAReminder() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-demoGoals", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        show("stats.more.goals").tap()
        show("stats.goals.change").tap()
        let reminder = app.switches["goals.reminder"].firstMatch
        XCTAssertTrue(reminder.waitForExistence(slow: 8), "No Daily Goal Reminder:\n\(app.debugDescription)")
        XCTAssertFalse(element("goals.reminder.time").exists, "The time shows while the reminder is off")
        (reminder.switches.firstMatch.exists ? reminder.switches.firstMatch : reminder).tap()
        XCTAssertTrue(element("goals.reminder.time").waitForExistence(slow: 5), "No time to pick:\n\(app.debugDescription)")
        keep("goal-reminder")
    }

    /// FAV-36: Daily Japanese adds a ring of today's pages in Japanese, and
    /// Reading Goals has its row.
    func testTheJapaneseGoalShowsItsRing() {
        for appearance in ["light", "dark"] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-demoGoals", "-demoJapaneseGoal",
                                   "-uiTestingAppearance", appearance, "-uiTestingTab", "stats"]
            app.launch()
            let card = element("stats.goals.japanese")
            XCTAssertTrue(card.waitForExistence(slow: 15), "No Japanese goal:\n\(app.debugDescription)")
            XCTAssertTrue(card.label.contains("of 50"), card.label)
            XCTAssertFalse(card.label.hasPrefix("0 of"), "Today's pages aren't counted: \(card.label)")
            keep("japanese-goal-\(appearance)")
        }
        show("stats.more.goals").tap()
        show("stats.goals.change").tap()
        XCTAssertTrue(element("goals.japanese").waitForExistence(slow: 8), "No Daily Japanese:\n\(app.debugDescription)")
        keep("japanese-goal-setting")
    }

    /// FAV-35: the demo's day without reading ends its streak at 3 days,
    /// until Rest Days allows for it.
    func testRestDaysKeepTheStreak() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-demoGoals", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.streak").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        let before = element("stats.streak").label
        XCTAssertTrue(before.contains("3 days"), before)
        show("stats.more.goals").tap()
        show("stats.goals.change").tap()
        XCTAssertTrue(element("goals.restDays").waitForExistence(slow: 8), "No Rest Days:\n\(app.debugDescription)")
        show("goals.restDays").tap()
        let choice = app.buttons["2 a Week"].firstMatch
        XCTAssertTrue(choice.waitForExistence(slow: 5), "No choices:\n\(app.debugDescription)")
        choice.tap()
        keep("rest-days")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(element("stats.goals.change").waitForExistence(slow: 5), app.debugDescription)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertFalse(show("stats.streak").label.contains("3 days"), "The streak still ends at the day without reading")
        keep("rest-days-streak")
    }

    /// Turns the device and waits until the window has turned, so the
    /// screenshot isn't taken mid-rotation.
    private func turn(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let window = app.windows.firstMatch
        let wide = orientation.isLandscape
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (window.frame.width > window.frame.height) == wide
        }, object: nil)
        XCTWaiter().wait(for: [turned], timeout: 10 * ciSlow)
        // The rotation animation outlasts the frame change; nothing to wait for on screen.
        Thread.sleep(forTimeInterval: 0.6 * ciSlow)
    }

    private func keep(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// FAV-20: Share under the range's tiles makes a card with the range's
    /// numbers; with the gate locked there is no Share.
    func testShareMakesACardOfTheRange() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "stats",
                               "-statsShareCardPreview"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        // Share is in the ⋯ menu beside the range tabs.
        show("stats.menu").tap()
        menuItem("stats.share", "Share").tap()
        XCTAssertTrue(element("stats.shareCard").waitForExistence(slow: 8), "No card after Share:\n\(app.debugDescription)")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "stats-share-card"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.terminate()
        app.launchArguments += ["-featureGate", "locked"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        XCTAssertTrue(element("stats.chart").waitForExistence(slow: 5) || element("stats.range.time").exists)
        show("stats.menu").tap()
        XCTAssertTrue(menuItem("stats.hideTitles", "Hide Titles").waitForExistence(slow: 5), "No ⋯ menu")
        XCTAssertFalse(menuItem("stats.share", "Share").exists, "Share shows with its gate locked")
    }

    /// Calendar periods (FAV-29): on Week (last week always has demo
    /// reading) ‹ steps back and This Week comes back; on Month the title
    /// opens the year's months with this month selected and read.
    func testThePeriodStepsBackAndForth() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        show("stats.range.week").tap()
        let period = show("stats.period")
        let thisWeek = period.label
        XCTAssertFalse(element("stats.period.next").isEnabled, "› should stop at this week")
        element("stats.period.back").tap()
        XCTAssertNotEqual(period.label, thisWeek, "‹ didn't step back a week")
        XCTAssertTrue(element("stats.period.next").isEnabled, "› should step forward from last week")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "stats-last-week"
        attachment.lifetime = .keepAlways
        add(attachment)
        element("stats.period.current").tap()
        XCTAssertEqual(period.label, thisWeek, "This Week didn't come back")
        XCTAssertFalse(element("stats.period.current").exists, "This Week stays on the current week")

        show("stats.range.month").tap()
        show("stats.period").tap()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM"
        let month = element("stats.month.\(format.string(from: Date()))")
        XCTAssertTrue(month.waitForExistence(slow: 5), "The month grid didn't open:\n\(app.debugDescription)")
        XCTAssertTrue(month.isSelected, "This month isn't selected")
        XCTAssertEqual(month.value as? String, "Read", "This month has reading but no dot")
        let grid = XCTAttachment(screenshot: app.screenshot())
        grid.name = "stats-month-grid"
        grid.lifetime = .keepAlways
        add(grid)
        element("stats.months.current").tap()
        XCTAssertFalse(element("stats.months").waitForExistence(slow: 2), "This Month didn't close the grid")

        // On its side the iPhone has no room under the title: the page
        // scrolls the grid into view.
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        show("stats.period").tap()
        XCTAssertTrue(month.waitForExistence(slow: 5), "The month grid didn't open in landscape")
        sleep(1)
        let landscape = XCTAttachment(screenshot: app.screenshot())
        landscape.name = "stats-month-grid-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)
        XCTAssertLessThan(element("stats.months").frame.minY, app.windows.firstMatch.frame.midY,
                          "The month grid opened out of sight in landscape")
    }

    /// Stats blurs the covers History blurs (series 5).
    func testABlurredSeriesHasItsCoverBlurred() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingSeed", "coverBlurred",
                               "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        show("stats.range.all").tap() // The month may have begun after series 5 was read.
        XCTAssertEqual(show("stats.mostRead.5").value as? String, "blurred")
        XCTAssertEqual(show("stats.mostRead.1").value as? String ?? "", "")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "stats-blurred-cover"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Hide Titles (FAV-22): Most Read keeps its rows and numbers but no
    /// title; Show Titles brings them back.
    func testHideTitlesKeepsTheNumbers() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        let top = show("stats.mostRead.1")
        let title = top.label
        XCTAssertFalse(title.contains("Title hidden"), "Titles hidden before Hide Titles: \(title)")
        show("stats.menu").tap()
        menuItem("stats.hideTitles", "Hide Titles").tap()
        let hidden = show("stats.mostRead.1")
        XCTAssertTrue(hidden.label.contains("Title hidden"), "Most Read still names its series: \(hidden.label)")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "stats-hide-titles"
        attachment.lifetime = .keepAlways
        add(attachment)
        show("stats.menu").tap()
        menuItem("stats.hideTitles", "Show Titles").tap()
        XCTAssertFalse(show("stats.mostRead.1").label.contains("Title hidden"), "Show Titles didn't bring them back")
    }

    /// FAV-17: Hide Activity in a series page's "…" menu takes the series
    /// out of Most Read.
    func testHideActivityTakesASeriesOutOfStats() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        show("stats.range.all").tap()
        show("stats.mostRead.1").tap()
        let more = app.buttons["series.more"]
        XCTAssertTrue(more.waitForExistence(slow: 8), "The series page didn't open:\n\(app.debugDescription)")
        more.tap()
        let hide = menuItem("series.more.hideActivity", "Hide Activity")
        XCTAssertTrue(hide.exists, "No Hide Activity in the … menu:\n\(app.debugDescription)")
        hide.tap()
        // It asks first, and says what it stops.
        let confirm = app.alerts.buttons["Hide Activity"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(slow: 5), "Hide Activity didn't ask first:\n\(app.debugDescription)")
        keep("series-hide-activity-asks")
        confirm.tap()
        // Opened again for the picture: the checkmark is on.
        more.tap()
        XCTAssertTrue(menuItem("series.more.hideActivity", "Hide Activity").exists)
        keep("series-hide-activity")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        app.backButton().tap()
        XCTAssertTrue(show("stats.mostRead.2").exists)
        XCTAssertFalse(element("stats.mostRead.1").exists, "A series with Hide Activity on is still in Most Read")
        keep("stats-hide-activity")
    }

    /// FAV-37: stars picked under Rate in a series page's "…" menu count
    /// under Your Ratings on What You Read, and come off again.
    func testRatingASeriesCountsOnStats() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        show("stats.range.all").tap()
        rate("4 Stars", from: "Rate")
        show("stats.more.whatYouRead").tap()
        XCTAssertEqual(show("stats.split.stars.4").value as? String, "1", "The rating isn't counted")
        keep("stats-one-rating")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        rate("No Rating", from: "Rated 4 Stars")
        show("stats.more.whatYouRead").tap()
        XCTAssertTrue(show("stats.reading").exists)
        XCTAssertFalse(element("stats.ratings").exists, "Your Ratings shows with no rating")
    }

    func testRatingsSpread() {
        for appearance in ["light", "dark"] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-demoRatings",
                                   "-uiTestingAppearance", appearance, "-uiTestingTab", "stats"]
            app.launch()
            XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
            show("stats.more.whatYouRead").tap()
            XCTAssertEqual(show("stats.split.stars.1").value as? String, "1")
            XCTAssertEqual(element("stats.split.stars.4").value as? String, "4")
            keep("stats-ratings-\(appearance)")
        }
    }

    /// Opens Most Read's first series, picks `stars` in its menu and goes back.
    private func rate(_ stars: String, from title: String) {
        show("stats.mostRead.1").tap()
        let more = app.buttons["series.more"]
        XCTAssertTrue(more.waitForExistence(slow: 8), "The series page didn't open:\n\(app.debugDescription)")
        more.tap()
        let menu = menuItem("series.more.rate", title)
        XCTAssertTrue(menu.exists, "No \(title) in the … menu:\n\(app.debugDescription)")
        keep("series-menu-\(title)")
        menu.tap()
        let choice = app.buttons[stars].firstMatch
        XCTAssertTrue(choice.waitForExistence(slow: 5), "No \(stars):\n\(app.debugDescription)")
        keep("series-stars-\(title)")
        choice.tap()
        app.backButton().tap()
    }

    /// FAV-23: "2026 in Review" opens the year's numbers and Most Read.
    func testYearInReviewOpensTheYear() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-yearInReview", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        show("stats.yearInReview").tap()
        XCTAssertTrue(element("stats.year.time").waitForExistence(slow: 8),
                      "Year in Review didn't open:\n\(app.debugDescription)")
        XCTAssertTrue(element("stats.year.busiestMonth").exists, "No Busiest Month tile")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "stats-year-in-review"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// FAV-24: "December Recap" opens the month's numbers, with Best Day.
    func testMonthlyRecapOpensTheMonth() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-monthlyRecap", "-uiTestingTab", "stats"]
        app.launch()
        XCTAssertTrue(element("stats.today").waitForExistence(slow: 15), "Stats never showed:\n\(app.debugDescription)")
        XCTAssertFalse(element("stats.yearInReview").exists, "Year in Review shows without -yearInReview")
        show("stats.monthlyRecap").tap()
        XCTAssertTrue(element("stats.year.time").waitForExistence(slow: 8),
                      "Monthly Recap didn't open:\n\(app.debugDescription)")
        XCTAssertTrue(element("stats.year.best").exists, "No Best Day tile")
        XCTAssertFalse(element("stats.year.busiestMonth").exists, "A month has no Busiest Month")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "stats-monthly-recap"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testShowStatsOffRemovesTheStatsButton() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "settings"]
        app.launch()
        XCTAssertTrue(element("settings.readerDefaults").waitForExistence(slow: 15),
                      "Settings never showed:\n\(app.debugDescription)")
        // iPhone and iPad keep the section on its own page.
        show("settings.historyPrivacy").tap()
        XCTAssertTrue(element("settings.clearHistory").waitForExistence(slow: 8),
                      "History and Privacy didn't open:\n\(app.debugDescription)")
        XCTAssertTrue(element("settings.exportReadingLog").exists, "No Export Reading Log row (FAV-18)")
        XCTAssertTrue(element("settings.exportFinishedBooks").exists, "No Export Finished Books row (FAV-38)")
        let shows = show("settings.showStats")
        XCTAssertEqual(shows.value as? String, "1", "Show Stats is on until turned off")
        XCTAssertEqual(element("settings.pauseStats").value as? String, "0", "Pause Stats is off until turned on")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "settings-history-stats"
        attachment.lifetime = .keepAlways
        add(attachment)

        shows.switches.firstMatch.exists ? shows.switches.firstMatch.tap() : shows.tap()
        let off = NSPredicate(format: "value == '0'")
        wait(for: [expectation(for: off, evaluatedWith: element("settings.showStats"))], timeout: 5 * ciSlow)

        tab("Collection")
        XCTAssertTrue(app.collectionItem("collection.section.history", "History").waitForExistence(slow: 10),
                      "Collection never showed:\n\(app.debugDescription)")
        let stats = NSPredicate(format: "identifier == 'collection.section.stats' OR label == 'Stats'")
        XCTAssertFalse(app.buttons.matching(stats).firstMatch.exists, "Collection still has Stats")
    }
}
