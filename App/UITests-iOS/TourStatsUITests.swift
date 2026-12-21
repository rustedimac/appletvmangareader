import XCTest

/// Checklist tour: Stats (#380 #325 #387 #407). Collection > Stats with the
/// demo history (`-demoHistory`: series 1 and 2 read today). Steps, as
/// LargeScreenLayoutUITests.testStatsCalendarOpensADay and
/// testStatsWhatYouRead do: the range tabs Week, Month, Year and All; in
/// Week, today on the calendar, which opens that day's page; back; then
/// More Stats > What You Read for Genres and Tags.
/// Pass when: Week/Month/Year/All tabs; tiles follow the range; calendar;
/// tapping a day opens that day's page; Most Read above the calendar;
/// Genres and Tags with bars.
final class TourStatsUITests: ChecklistTour {
    func testStats() {
        eachLook(["-demoServers", "-demoHistory", "-uiTestingTab", "stats"]) { look in
            let any = app.descendants(matching: .any)
            let week = any["stats.range.week"]
            XCTAssertTrue(week.waitForExistence(slow: 15), "No range tabs on Stats (\(look)):\n\(app.debugDescription)")
            XCTAssertTrue(any["stats.today"].waitForExistence(slow: 10), "No Stats tiles (\(look))")
            XCTAssertTrue(any["stats.mostRead"].waitForExistence(slow: 10), "No Most Read (\(look))")
            checkpoint("stats-week", look)

            for range in ["month", "year", "all"] {
                let tab = any["stats.range.\(range)"]
                XCTAssertTrue(tab.waitForExistence(slow: 5), "No \(range) tab on Stats (\(look))")
                tab.tap()
                sleep(1)
                checkpoint("stats-\(range)", look)
            }

            // Week again: its calendar, then a tap on today opens the day.
            week.tap()
            let today = app.buttons["stats.day.\(todayKey)"]
            XCTAssertTrue(today.waitForExistence(slow: 5), "Today isn't a button on the calendar (\(look)):\n\(app.debugDescription)")
            for _ in 0..<8 where !today.isHittable { app.swipeUp() }
            checkpoint("stats-calendar", look)
            today.tap()
            XCTAssertTrue(any["stats.day.series.1"].waitForExistence(slow: 8), "Series 1 isn't listed for today (\(look))")
            checkpoint("stats-day", look)
            app.backButton().tap()
            sleep(1)

            // What You Read: Genres and Tags, with their bars.
            openMoreStats("whatYouRead")
            XCTAssertTrue(any["stats.genres"].waitForExistence(slow: 8), "No Genres under What You Read (\(look))")
            XCTAssertTrue(any["stats.tags"].waitForExistence(slow: 8), "No Tags under What You Read (\(look))")
            checkpoint("stats-what-you-read", look)
        }
    }

    private var todayKey: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: Date())
    }

    /// Scrolls Collection > Stats to a More Stats row and opens its page
    /// (as LargeScreenLayoutUITests.openMoreStats does).
    private func openMoreStats(_ page: String) {
        let row = app.buttons["stats.more.\(page)"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No \(page) row under More Stats:\n\(app.debugDescription)")
        for _ in 0..<12 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats.page.\(page)"].waitForExistence(slow: 8),
                      "The \(page) page didn't open")
    }
}
