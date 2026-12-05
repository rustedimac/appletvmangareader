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

    func testAWeekIsSevenCellsEndingToday() {
        let week = log().summary(.week, today: date(5, 23), calendar: calendar)
        XCTAssertEqual(week.days.map(\.key), ["2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02",
                                             "2026-12-03", "2026-12-04", "2026-12-05"])
        XCTAssertEqual(week.total.seconds, (15 + 30 + 45 + 25) * 60)
        XCTAssertEqual(week.activeDays, 4)
        XCTAssertEqual(week.bestDay?.key, "2026-12-01")
        XCTAssertEqual(week.secondsPerActiveDay, 115 * 60 / 4)
    }

    func testAMonthAndAYearCountTheirDays() {
        let a = log()
        XCTAssertEqual(a.summary(.month, today: date(5), calendar: calendar).days.count, 30)
        XCTAssertEqual(a.summary(.month, today: date(5), calendar: calendar).days.first?.key, "2026-11-06")
        XCTAssertEqual(a.summary(.year, today: date(5), calendar: calendar).days.count, 365)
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
        let streak = a.summary(.week, today: date(6), calendar: calendar).longestStreak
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
        let week = a.summary(.week, today: date(4, month: 11), calendar: calendar)
        XCTAssertEqual(week.days.map(\.key), ["2026-10-29", "2026-10-30", "2026-10-31", "2026-11-01",
                                             "2026-11-02", "2026-11-03", "2026-11-04"])
        XCTAssertEqual(week.activeDays, 1)
    }

    func testDevicesAddUpInADay() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 600), at: date(5), calendar: calendar)
        var b = ReadingActivity(deviceID: "phone")
        b.add(ReadingDay(seconds: 300), at: date(5), calendar: calendar)
        let merged = ReadingActivity.merged(a, b)!
        XCTAssertEqual(merged.summary(.week, today: date(5), calendar: calendar).bestDay?.reading.seconds, 900)
    }

    func testTheProfilesSummaryComesFromItsOwnLog() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.recordReading(ReadingDay(seconds: 120, pages: 4), profile: me, at: date(5), calendar: calendar)
        XCTAssertEqual(state.readingSummary(profile: me, range: .week, today: date(5), calendar: calendar).total.pages, 4)
        XCTAssertEqual(state.readingSummary(profile: UUID(), range: .week, today: date(5), calendar: calendar).activeDays, 0)
    }
}
