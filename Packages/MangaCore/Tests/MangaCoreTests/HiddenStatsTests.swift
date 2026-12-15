import XCTest
@testable import MangaCore

/// Collection > Stats, Hidden Stats (TESTING_GUIDE FAV-16).
final class HiddenStatsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func testMilestonesUnlockAndUncountedSeriesStayOut() {
        var log = ReadingActivity(deviceID: "tv")
        // Each is logged at its end. Night: 3 h from 1 and 2 h from 1.
        // Early: 1 h from 6. Day: 21 chapters.
        log.add(ReadingDay(seconds: 3 * 3600, pages: 10, chapters: 1), series: "a", at: date(7, 4), calendar: calendar)
        log.add(ReadingDay(seconds: 2 * 3600, pages: 10, chapters: 1), series: "a", at: date(8, 3), calendar: calendar)
        log.add(ReadingDay(seconds: 3600, pages: 10, chapters: 1), series: "b", at: date(9, 7), calendar: calendar)
        log.add(ReadingDay(seconds: 600, pages: 10, chapters: 21), series: "b", at: date(10, 13), calendar: calendar)
        // A series that doesn't count: longer and later than everything.
        log.add(ReadingDay(seconds: 9 * 3600, pages: 10, chapters: 40), series: "hidden", at: date(11, 5), calendar: calendar)

        let all = log.hiddenStats { $0 != "hidden" }
        XCTAssertEqual(all.map(\.stat), HiddenStat.allCases)
        XCTAssertEqual(all.map(\.value), [5 * 3600, 3600, 3 * 3600, 21] as [Double])
        XCTAssertEqual(all.map(\.isUnlocked), [true, false, true, true])

        XCTAssertEqual(ReadingActivity(deviceID: "tv").hiddenStats { _ in true }.map(\.isUnlocked),
                       [false, false, false, false])
    }
}
