import XCTest
@testable import MangaCore

/// Collection > Stats, Year in Review (TESTING_GUIDE FAV-23).
final class YearInReviewTests: XCTestCase {
    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testTheReviewIsOfferedInDecemberAndJanuary() {
        XCTAssertEqual(YearInReview.year(on: day(2026, 12, 1)), 2026)
        XCTAssertEqual(YearInReview.year(on: day(2027, 1, 31)), 2026)
        XCTAssertNil(YearInReview.year(on: day(2026, 11, 30)))
        XCTAssertNil(YearInReview.year(on: day(2027, 2, 1)))
        XCTAssertTrue(YearInReview.recapMonth(on: day(2027, 1, 7))! == (2026, 12))
        XCTAssertTrue(YearInReview.recapMonth(on: day(2026, 12, 1))! == (2026, 11))
        XCTAssertNil(YearInReview.recapMonth(on: day(2026, 12, 8)))
    }

    func testOnlyTheYearsReadingCounts() {
        var state = AppState.initial()
        state.servers.append(server)
        let me = state.activeProfile!.id
        func read(_ id: String, minutes: Double, on date: Date) {
            let s = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: id, coverURL: nil)
            state.recordProgress(s.ref, chapterID: "c1", page: 2, completed: false, profile: me, now: date, series: s)
            state.recordReading(ReadingDay(seconds: minutes * 60, pages: 10, chapters: 1), series: s.ref, profile: me, at: date)
        }
        read("old", minutes: 600, on: day(2025, 12, 31))
        read("a", minutes: 30, on: day(2026, 3, 10))
        read("a", minutes: 30, on: day(2026, 3, 11))
        read("b", minutes: 45, on: day(2026, 7, 4))
        read("next", minutes: 600, on: day(2027, 1, 2))

        let review = state.yearInReview(profile: me, gates: [:], year: 2026, today: day(2027, 1, 5))!
        XCTAssertEqual(review.summary.days.count, 365)
        XCTAssertEqual(review.summary.total.seconds, 105 * 60)
        XCTAssertEqual(review.summary.activeDays, 3)
        XCTAssertEqual(review.summary.longestStreak?.days, 2)
        XCTAssertEqual(review.busiestMonth?.month, Calendar.current.date(from: DateComponents(year: 2026, month: 3)))
        XCTAssertEqual(review.series.map(\.series.ref.seriesID), ["a", "b"])

        // While the year runs it ends today; a year without reading has none.
        XCTAssertEqual(state.yearInReview(profile: me, gates: [:], year: 2026, today: day(2026, 7, 1))?.summary.days.count, 182)
        XCTAssertNil(state.yearInReview(profile: me, gates: [:], year: 2024, today: day(2027, 1, 5)))
        XCTAssertTrue(state.hasReading(profile: me, inYear: 2026))
        XCTAssertFalse(state.hasReading(profile: me, inYear: 2024))

        // One month: only March's two days, no busiest month.
        let march = state.yearInReview(profile: me, gates: [:], year: 2026, month: 3, today: day(2027, 1, 5))!
        XCTAssertEqual(march.summary.days.count, 31)
        XCTAssertEqual(march.summary.total.seconds, 60 * 60)
        XCTAssertNil(march.busiestMonth)
        XCTAssertEqual(march.series.map(\.series.ref.seriesID), ["a"])
        XCTAssertTrue(state.hasReading(profile: me, inYear: 2026, month: 7))
        XCTAssertFalse(state.hasReading(profile: me, inYear: 2026, month: 8))
        XCTAssertNil(state.yearInReview(profile: me, gates: [:], year: 2026, month: 8, today: day(2027, 1, 5)))
    }
}
