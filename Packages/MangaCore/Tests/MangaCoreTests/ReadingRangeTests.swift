import XCTest
@testable import MangaCore

/// The reading log over a range of days: what the range picker, the
/// calendar heatmap and the longest-streak tile show (Collection > Stats).
final class ReadingRangeTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ day: Int, _ hour: Int = 12, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    /// Reading on Nov 1-3, Nov 20, Nov 28 to Dec 1 and Dec 5.
    private func log() -> ReadingActivity {
        var a = ReadingActivity(deviceID: "tv")
        for (month, day, minutes) in [(11, 1, 10.0), (11, 2, 20), (11, 3, 5), (11, 20, 90),
                                      (11, 28, 15), (11, 29, 15), (11, 30, 30), (12, 1, 45), (12, 5, 25)] {
            a.add(ReadingDay(seconds: minutes * 60, pages: Int(minutes)), at: date(day, month: month), calendar: calendar)
        }
        return a
    }

    /// Dec 5 2026 is a Saturday: its week (Sunday first here) runs from Nov 29.
    func testAWeekIsTheCalendarWeekSoFar() {
        let week = log().summary(.week, today: date(5, 23), calendar: calendar)
        XCTAssertEqual(week.days.map(\.key), ["2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02",
                                             "2026-12-03", "2026-12-04", "2026-12-05"])
        XCTAssertEqual(week.total.seconds, (15 + 30 + 45 + 25) * 60)
        XCTAssertEqual(week.activeDays, 4)
        XCTAssertEqual(week.bestDay?.key, "2026-12-01")
        XCTAssertEqual(week.secondsPerActiveDay, 115 * 60 / 4)
    }

    func testAMonthAndAYearStartOnTheirFirstDay() {
        let a = log()
        XCTAssertEqual(a.summary(.month, today: date(5), calendar: calendar).days.map(\.key),
                       ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"], "this month so far")
        XCTAssertEqual(a.summary(.year, today: date(5), calendar: calendar).days.count, 339)
        XCTAssertEqual(a.summary(.year, today: date(5), calendar: calendar).days.first?.key, "2026-01-01")
        XCTAssertEqual(a.summary(.year, today: date(5), calendar: calendar).total, a.total)
    }

    func testAllTimeStartsOnTheFirstDayRead() {
        let all = log().summary(.all, today: date(5), calendar: calendar)
        XCTAssertEqual(all.days.first?.key, "2026-11-01")
        XCTAssertEqual(all.days.last?.key, "2026-12-05")
        XCTAssertEqual(all.days.count, 35)
        XCTAssertEqual(all.bestDay?.key, "2026-11-20")
        XCTAssertEqual(all.activeDays, 9)
    }

    func testTheLongestStreakIsTheLongestRunInsideTheRange() {
        let a = log()
        let all = a.summary(.all, today: date(5), calendar: calendar).longestStreak
        XCTAssertEqual(all?.days, 4)
        XCTAssertEqual(all.map { ReadingActivity.dayKey(for: $0.first, calendar: calendar) }, "2026-11-28")
        XCTAssertEqual(all.map { ReadingActivity.dayKey(for: $0.last, calendar: calendar) }, "2026-12-01")
        XCTAssertEqual(a.summary(.week, today: date(5), calendar: calendar).longestStreak?.days, 3,
                       "the run is cut where the range starts")
        XCTAssertEqual(a.streak(today: date(5), calendar: calendar), 1, "the current streak is its own number")
    }

    func testAsLongARunLaterWins() {
        var a = ReadingActivity(deviceID: "tv")
        for day in [1, 2, 4, 5] { a.add(ReadingDay(seconds: 60), at: date(day), calendar: calendar) }
        let streak = a.summary(.week, today: date(5), calendar: calendar).longestStreak
        XCTAssertEqual(streak?.days, 2)
        XCTAssertEqual(streak.map { ReadingActivity.dayKey(for: $0.last, calendar: calendar) }, "2026-12-05")
    }

    func testNothingReadIsAnEmptySummary() {
        let empty = ReadingActivity(deviceID: "tv")
        let all = empty.summary(.all, today: date(5), calendar: calendar)
        XCTAssertTrue(all.days.isEmpty)
        XCTAssertNil(all.bestDay)
        XCTAssertNil(all.longestStreak)
        XCTAssertEqual(all.secondsPerActiveDay, 0)
        let week = empty.summary(.week, today: date(5), calendar: calendar)
        XCTAssertEqual(week.days.count, 7, "a fixed range still draws its cells")
        XCTAssertEqual(week.activeDays, 0)
    }

    /// Days follow the calendar, so the week a clock change falls in still
    /// has seven cells and no day twice.
    func testAClockChangeKeepsOneCellPerDay() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 60), at: date(1, month: 11), calendar: calendar)
        let week = a.summary(.week, today: date(7, month: 11), calendar: calendar)
        XCTAssertEqual(week.days.map(\.key), ["2026-11-01", "2026-11-02", "2026-11-03", "2026-11-04",
                                             "2026-11-05", "2026-11-06", "2026-11-07"])
        XCTAssertEqual(week.activeDays, 1)
    }

    /// Where the clock goes forward at midnight, that day starts at 01:00.
    func testADayThatStartsAtOneKeepsToday() {
        for (zone, month, day) in [("Africa/Cairo", 4, 24), ("America/Santiago", 9, 6), ("America/Havana", 3, 8)] {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: zone)!
            func noon(_ d: Int) -> Date { c.date(from: DateComponents(year: 2026, month: month, day: d, hour: 12))! }
            var a = ReadingActivity(deviceID: "tv")
            a.add(ReadingDay(seconds: 600), at: noon(day + 3), calendar: c)
            let days = a.days(from: noon(day), through: noon(day + 3), calendar: c)
            XCTAssertEqual(days.count, 4, zone)
            XCTAssertEqual(days.last?.reading.seconds, 600, zone)
            XCTAssertEqual(days.last?.day, c.startOfDay(for: noon(day + 3)), zone)
        }
    }

    func testDevicesAddUpInADay() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 600), at: date(5), calendar: calendar)
        var b = ReadingActivity(deviceID: "phone")
        b.add(ReadingDay(seconds: 300), at: date(5), calendar: calendar)
        let merged = ReadingActivity.merged(a, b)!
        XCTAssertEqual(merged.summary(.week, today: date(5), calendar: calendar).bestDay?.reading.seconds, 900)
    }

    func testAnEarlierPeriodIsWholeAndStepsStopAtItsEdges() {
        let a = log()
        let november = a.summary(.month, at: date(15, month: 11), today: date(5), calendar: calendar)
        XCTAssertEqual(november.days.first?.key, "2026-11-01")
        XCTAssertEqual(november.days.last?.key, "2026-11-30")
        XCTAssertEqual(november.total.seconds, (10 + 20 + 5 + 90 + 15 + 15 + 30) * 60)
        XCTAssertEqual(ReadingRange.month.step(date(5), by: -1, calendar: calendar), date(1, 0, month: 11))
        XCTAssertEqual(ReadingRange.year.step(date(5), by: -1, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2025, month: 1, day: 1)))
        XCTAssertTrue(ReadingRange.month.samePeriod(date(1), date(31), calendar: calendar))
        XCTAssertFalse(ReadingRange.week.samePeriod(date(5), date(6), calendar: calendar), "Sunday starts a new week")
        XCTAssertTrue(ReadingRange.all.samePeriod(date(1, month: 1), date(5), calendar: calendar))
        // A date past today shows the current period so far.
        XCTAssertEqual(a.summary(.month, at: date(20), today: date(5), calendar: calendar).days.count, 5)
        XCTAssertEqual(a.monthsRead, ["2026-11", "2026-12"])
    }

    func testTheProfilesSummaryComesFromItsOwnLog() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.recordReading(ReadingDay(seconds: 120, pages: 4), profile: me, at: date(5), calendar: calendar)
        XCTAssertEqual(state.readingSummary(profile: me, range: .week, today: date(5), calendar: calendar).total.pages, 4)
        XCTAssertEqual(state.readingSummary(profile: UUID(), range: .week, today: date(5), calendar: calendar).activeDays, 0)
    }
}

/// The calendar and the day page built from the log (Collection > Stats).
final class ReadingCalendarTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 1
        return c
    }

    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func log() -> ReadingActivity {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 600, pages: 10), at: date(20, month: 11), calendar: calendar)
        a.add(ReadingDay(seconds: 2400, pages: 40), at: date(1), calendar: calendar)
        a.add(ReadingDay(seconds: 60, pages: 1), at: date(5), calendar: calendar)
        return a
    }

    func testAWeekIsOneCalendarRow() {
        // Dec 5 2026 is a Saturday; its week starts Sunday Nov 29.
        let week = log().summary(.week, today: date(5), calendar: calendar)
        XCTAssertEqual(ReadingCalendar.weeks(week.days, calendar: calendar).map { $0.map { $0?.key.suffix(2) ?? "--" } },
                       [["29", "30", "01", "02", "03", "04", "05"]])
        // This month so far: its first days sit under their weekdays.
        let month = log().summary(.month, today: date(6), calendar: calendar)
        XCTAssertEqual(ReadingCalendar.weeks(month.days, calendar: calendar).map { $0.map { $0?.key.suffix(2) ?? "--" } },
                       [["--", "--", "01", "02", "03", "04", "05"], ["06", "--", "--", "--", "--", "--", "--"]])
        // The calendar shows the days to come too.
        XCTAssertEqual(month.wholePeriod(calendar: calendar).count, 31)
        XCTAssertEqual(month.wholePeriod(calendar: calendar).last?.key.suffix(2), "31")
        XCTAssertEqual(week.wholePeriod(calendar: calendar), week.days, "a finished week has none")
        let all = log().summary(.all, today: date(6), calendar: calendar)
        XCTAssertEqual(all.wholePeriod(calendar: calendar), all.days)
    }

    func testMondayFirstCalendarsStartOnMonday() {
        var monday = calendar
        monday.firstWeekday = 2
        let week = log().summary(.week, today: date(6), calendar: monday)
        XCTAssertEqual(ReadingCalendar.weeks(week.days, calendar: monday).map { $0.map { $0?.key.suffix(2) ?? "--" } },
                       [["30", "01", "02", "03", "04", "05", "06"]])
        XCTAssertEqual(ReadingCalendar.weekdaySymbols(calendar: monday), ["M", "T", "W", "T", "F", "S", "S"])
        XCTAssertEqual(ReadingCalendar.weekdaySymbols(calendar: calendar), ["S", "M", "T", "W", "T", "F", "S"])
    }

    func testOnlyALongRangeChartsByMonth() {
        XCTAssertFalse(log().summary(.month, today: date(6), calendar: calendar).chartsByMonth)
        XCTAssertFalse(log().summary(.all, today: date(6), calendar: calendar).chartsByMonth, "a month so far")
        XCTAssertTrue(log().summary(.all, today: date(6, month: 2).addingTimeInterval(365 * 86_400), calendar: calendar).chartsByMonth)
        XCTAssertTrue(log().summary(.year, today: date(6), calendar: calendar).chartsByMonth)
    }

    /// One very long day leaves the other days their shades.
    func testAnOutlierDoesntFadeTheOtherDays() {
        func day(_ n: Int, _ minutes: Double) -> LoggedDay {
            LoggedDay(day: date(n), key: "\(n)", reading: ReadingDay(seconds: minutes * 60))
        }
        let days = [day(1, 20), day(2, 0), day(3, 30), day(4, 40), day(5, 600)]
        let full = ReadingCalendar.fullShade(days)
        XCTAssertEqual(full, 40 * 60)
        XCTAssertEqual(days.map { ReadingCalendar.level($0.reading, full: full) }, [2, 0, 3, 4, 4])
        XCTAssertEqual(ReadingCalendar.fullShade([day(1, 20)]), 20 * 60)
        XCTAssertEqual(ReadingCalendar.fullShade([day(1, 0)]), 0)
    }

    func testMonthsAddUpTheirDays() {
        let all = log().summary(.all, today: date(6), calendar: calendar)
        let months = ReadingCalendar.months(all.days, calendar: calendar)
        XCTAssertEqual(months.map(\.month), [date(1, 0, month: 11), date(1, 0)])
        XCTAssertEqual(months.map(\.reading.seconds), [600, 2460])
        XCTAssertEqual(months.map(\.reading.pages), [10, 41])
    }

    func testShadesFollowTheFullDay() {
        XCTAssertEqual(ReadingCalendar.level(.zero, full: 2400), 0)
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(seconds: 60), full: 2400), 1)
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(seconds: 600), full: 2400), 1)
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(seconds: 601), full: 2400), 2)
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(seconds: 1800), full: 2400), 3)
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(seconds: 2400), full: 2400), 4)
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(seconds: 9000), full: 2400), 4)
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(pages: 3), full: 2400), 1, "pages with no time still count")
        XCTAssertEqual(ReadingCalendar.level(ReadingDay(seconds: 5), full: 0), 1)
    }

    // MARK: The day page

    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)

    private func series(_ id: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil)
    }

    private func stateWithADay() -> (AppState, UUID) {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.servers.append(server)
        for id in ["1", "2", "3"] {
            state.recordProgress(series(id).ref, chapterID: "c1", page: 2, completed: false, profile: me,
                                 now: date(5, 9), series: series(id))
        }
        // Series 2 in the morning, 1 at noon, 3 in the afternoon, 2 again at night.
        let sittings: [(String, Int, Double)] = [("2", 8, 10), ("1", 12, 30), ("3", 15, 5), ("2", 21, 20)]
        for (id, hour, minutes) in sittings {
            state.recordReading(ReadingDay(seconds: minutes * 60, pages: Int(minutes), chapters: 1),
                                series: series(id).ref, profile: me, at: date(5, hour, 30), calendar: calendar)
        }
        // Reading with no series (an older build's log) only counts toward the day.
        state.recordReading(ReadingDay(seconds: 300, pages: 5), profile: me, at: date(5, 23), calendar: calendar)
        return (state, me)
    }

    func testADayListsItsSeriesInTheOrderTheyWereOpened() {
        let (state, me) = stateWithADay()
        let day = state.dayReading(profile: me, gates: [:], on: date(5, 18), calendar: calendar)
        XCTAssertEqual(day.day.key, "2026-12-05")
        XCTAssertEqual(day.day.reading, ReadingDay(seconds: 70 * 60, pages: 70, chapters: 4))
        XCTAssertEqual(day.series.map(\.series.ref.seriesID), ["2", "1", "3"])
        XCTAssertEqual(day.series.map(\.reading.seconds), [1800.0, 1800.0, 300.0])
        XCTAssertEqual(day.series.map(\.sittings), [2, 1, 1])
        XCTAssertEqual(day.series.map(\.start), [8 * 60 + 20, 12 * 60, 15 * 60 + 25])
    }

    /// The rule Stats must never break: the day page names no hidden or
    /// blurred series; the day's total still counts them.
    func testADayNeverNamesHiddenOrBlurredSeries() {
        var (state, me) = stateWithADay()
        state.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Romance"])))
        let gates = [server.id: SeriesGate(hidden: ["2"], blurred: ["3"])]
        let day = state.dayReading(profile: me, gates: gates, on: date(5), calendar: calendar)
        XCTAssertEqual(day.series.map(\.series.ref.seriesID), ["1"])
        XCTAssertEqual(day.day.reading.seconds, 70 * 60)
        XCTAssertTrue(state.dayReading(profile: me, gates: [:], on: date(5), calendar: calendar).series.isEmpty,
                      "fails closed until the server's list of hidden series loads")
    }

    func testADayWithNothingReadIsEmpty() {
        let (state, me) = stateWithADay()
        let day = state.dayReading(profile: me, gates: [:], on: date(4), calendar: calendar)
        XCTAssertTrue(day.day.reading.isEmpty)
        XCTAssertTrue(day.series.isEmpty)
        XCTAssertTrue(state.dayReading(profile: UUID(), gates: [:], on: date(5), calendar: calendar).series.isEmpty)
    }
}
