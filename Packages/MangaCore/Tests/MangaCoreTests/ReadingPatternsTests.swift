import XCTest
@testable import MangaCore

/// Collection > Stats, Reading Patterns (TESTING_GUIDE FAV-13).
final class ReadingPatternsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 2 // Monday
        return c
    }()

    /// 2026-12-`day` (the 7th is a Monday) at `hour`:`minute` UTC.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testWeekdaysDayPartsAndSittings() {
        var log = ReadingActivity(deviceID: "tv")
        // Monday morning 20 min, Monday night 40 min, Wednesday afternoon 10 min.
        log.add(ReadingDay(seconds: 1200, pages: 40, chapters: 1), series: "a", at: date(7, 8), calendar: calendar)
        log.add(ReadingDay(seconds: 2400, pages: 60, chapters: 2), series: "b", at: date(7, 23), calendar: calendar)
        log.add(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: "a", at: date(9, 13), calendar: calendar)
        // Chapters finished in a book: on the day, in no sitting.
        log.add(ReadingDay(chapters: 1), at: date(9, 14), calendar: calendar)

        let p = log.patterns(log.days(from: date(7, 0), through: date(13, 0), calendar: calendar), calendar: calendar)
        XCTAssertEqual(p.weekdays.map(\.name), ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"])
        XCTAssertEqual(p.weekdays.map(\.seconds), [3600, 0, 600, 0, 0, 0, 0])
        XCTAssertEqual(p.dayParts.map(\.seconds), [1200, 600, 0, 2400], "morning, afternoon, evening, night")
        XCTAssertEqual(p.sittings, 3)
        XCTAssertEqual(p.averageSitting, 1400)
        XCTAssertEqual(p.longestSitting, 2400)
        XCTAssertEqual(p.longestSittingDay, date(7, 0))
        XCTAssertEqual(p.pagesPerMinute ?? 0, 120.0 / 70, accuracy: 0.001)
        XCTAssertFalse(p.isEmpty)
    }

    /// Weekday by Hour: each sitting's time is spread over the hours it spanned.
    func testWeekdayByHourSpreadsSittings() {
        var log = ReadingActivity(deviceID: "tv")
        log.add(ReadingDay(seconds: 2400, pages: 40, chapters: 1), series: "a", at: date(7, 8, 20), calendar: calendar)
        log.add(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: "a", at: date(9, 13), calendar: calendar)
        let p = log.patterns(log.days(from: date(7, 0), through: date(13, 0), calendar: calendar), calendar: calendar)
        XCTAssertEqual(p.hours.count, 7)
        XCTAssertEqual(p.hours[0][7], 1200, "Monday 7:40 to 8:00")
        XCTAssertEqual(p.hours[0][8], 1200, "Monday 8:00 to 8:20")
        XCTAssertEqual(p.hours[2][12], 600, "Wednesday 12:50 to 13:00")
        XCTAssertEqual(p.hours.joined().reduce(0, +), 3000)
    }

    func testNoReadingIsEmpty() {
        let log = ReadingActivity(deviceID: "tv")
        let p = log.patterns(log.days(from: date(7, 0), through: date(13, 0), calendar: calendar), calendar: calendar)
        XCTAssertTrue(p.isEmpty)
        XCTAssertNil(p.pagesPerMinute)
        XCTAssertEqual(p.weekdays.count, 7)
    }

    func testDayPartEdges() {
        XCTAssertEqual(DayPart(minuteOfDay: 4 * 60 + 59), .night)
        XCTAssertEqual(DayPart(minuteOfDay: 5 * 60), .morning)
        XCTAssertEqual(DayPart(minuteOfDay: 12 * 60), .afternoon)
        XCTAssertEqual(DayPart(minuteOfDay: 17 * 60), .evening)
        XCTAssertEqual(DayPart(minuteOfDay: 22 * 60), .night)
    }
}
