import XCTest
@testable import MangaCore

/// One series' totals from the reading log, and the pages left in it.
final class SeriesReadingTests: XCTestCase {
    private let server = UUID()

    private func day(_ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    func testTotalsCountOnlyThatSeriesSittings() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        let a = SeriesRef(serverID: server, seriesID: "a")
        let b = SeriesRef(serverID: server, seriesID: "b")
        state.recordReading(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: a, profile: me, at: day(3, 10))
        state.recordReading(ReadingDay(seconds: 900, pages: 30, chapters: 0), series: b, profile: me, at: day(4, 1))
        state.recordReading(ReadingDay(seconds: 300, pages: 10, chapters: 1), series: a, profile: me, at: day(5, 2))

        let totals = state.seriesReading(profile: me, series: a)!
        XCTAssertEqual(totals.reading, ReadingDay(seconds: 900, pages: 30, chapters: 2))
        XCTAssertEqual(totals.sittings, 2)
        XCTAssertEqual(totals.firstDay, Calendar.current.startOfDay(for: day(3, 10)))
        XCTAssertEqual(totals.lastDay, Calendar.current.startOfDay(for: day(5, 2)))
        XCTAssertNil(state.seriesReading(profile: me, series: SeriesRef(serverID: server, seriesID: "c")))
    }

    func testPagesLeftSkipReadChaptersAndBooks() {
        let ref = SeriesRef(serverID: server, seriesID: "a")
        var chapters = [
            Chapter(id: "1", seriesRef: ref, title: "1", number: 1, pageCount: 20, lastPageRead: 19, isRead: true),
            Chapter(id: "2", seriesRef: ref, title: "2", number: 2, pageCount: 20, lastPageRead: 5),
            Chapter(id: "3", seriesRef: ref, title: "3", number: 3, pageCount: 30),
        ]
        XCTAssertEqual(TimeLeft.seriesPagesLeft(chapters), 45)
        chapters[2].pageCount = 0
        XCTAssertNil(TimeLeft.seriesPagesLeft(chapters), "An unread chapter's pages aren't known")
        chapters[2].pageCount = 30
        chapters[2].format = .epub
        XCTAssertNil(TimeLeft.seriesPagesLeft(chapters))
    }
}
