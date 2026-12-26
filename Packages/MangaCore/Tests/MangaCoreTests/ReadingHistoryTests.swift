import XCTest
@testable import MangaCore

/// Collection > History and Stats, built from saved progress and the
/// reading log.
final class ReadingHistoryTests: XCTestCase {
    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
    private var state = AppState.initial()
    private var me: UUID { state.activeProfile!.id }

    override func setUp() {
        state = AppState.initial()
        state.servers.append(server)
    }

    private func series(_ id: String, unread: Int? = nil) -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil)
        s.unreadChapters = unread
        return s
    }

    private func read(_ id: String, chapter: String = "c1", completed: Bool = false, at seconds: TimeInterval,
                      unread: Int? = nil) {
        let s = series(id, unread: unread)
        state.recordProgress(s.ref, chapterID: chapter, page: 2, completed: completed, profile: me,
                             now: Date(timeIntervalSince1970: seconds), series: s)
    }

    private var history: [String] { state.history(profile: me, gates: [:]).map(\.series.ref.seriesID) }

    func testNewestFirst() {
        read("1", at: 100)
        read("2", at: 300)
        read("3", at: 200)
        XCTAssertEqual(history, ["2", "3", "1"])
    }

    /// Every word must be in the title, an author or the server's name.
    func testSearch() {
        var pond = series("1")
        pond.title = "Café Pond"
        pond.authors = ["Mina Hale"]
        let entry = HistoryEntry(series: pond, readAt: Date(), chaptersRead: 1)
        for query in ["", "  ", "cafe", "POND hale", "shelf pond"] {
            XCTAssertTrue(entry.matches(query, serverName: "Shelf"), "“\(query)” should match")
        }
        XCTAssertFalse(entry.matches("pond river", serverName: "Shelf"))
        XCTAssertFalse(entry.matches("shelf", serverName: nil))
    }

    func testMarkingUnreadAloneIsNotReading() {
        state.markUnread(series("1").ref, chapterIDs: ["c1"], profile: me, now: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(history, [])
    }

    func testRemovedUntilReadAgainAndProgressStays() {
        read("1", at: 100)
        read("2", at: 200)
        state.hideFromHistory(series("1").ref, profile: me, now: Date(timeIntervalSince1970: 150))
        XCTAssertEqual(history, ["2"])
        XCTAssertEqual(state.progress(series("1").ref, profile: me)?.page, 2, "progress untouched")
        read("1", at: 400)
        XCTAssertEqual(history, ["1", "2"], "reading again brings it back")
    }

    /// Hide Activity keeps a series out of History, also when it's read
    /// again, and out of the read-state numbers, until it's turned off.
    func testHideActivityStaysOutOfHistoryUntilTurnedOff() {
        read("1", completed: true, at: 100)
        read("2", completed: true, at: 200)
        state.setHidesActivity(true, of: series("1").ref, profile: me)
        read("1", chapter: "c2", completed: true, at: 300)
        XCTAssertEqual(history, ["2"])
        XCTAssertEqual(state.readSeries(profile: me, gates: [:]).map(\.series.ref.seriesID), ["2"])
        XCTAssertEqual(state.progress(series("1").ref, profile: me)?.chapterID, "c2", "its place is still saved")
        state.setHidesActivity(false, of: series("1").ref, profile: me)
        XCTAssertEqual(history, ["1", "2"])
    }

    func testClearEmptiesHistoryAndLogButKeepsProgress() {
        read("1", completed: true, at: 100)
        state.recordReading(ReadingDay(seconds: 60, pages: 5, chapters: 1), profile: me)
        state.clearHistoryAndStats(profile: me, now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(history, [])
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.total, .zero)
        XCTAssertEqual(state.progress(series("1").ref, profile: me)?.readChapterIDs, ["c1"])
        read("2", at: 300)
        XCTAssertEqual(history, ["2"])
    }

    func testHiddenServersAndUnselectedLibrariesStayOut() {
        read("1", at: 100)
        state.removeServer(server.id)
        XCTAssertEqual(history, [])
    }

    func testStatsCountReadStateAndTheLog() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = Date(timeIntervalSince1970: 1_764_500_000)
        read("1", chapter: "c1", completed: true, at: 100, unread: 0)
        read("2", chapter: "c1", completed: true, at: 200, unread: 3)
        read("2", chapter: "c2", completed: true, at: 300, unread: 3)
        state.recordReading(ReadingDay(seconds: 120, pages: 10), profile: me, at: today, calendar: calendar)
        state.recordReading(ReadingDay(seconds: 60, pages: 4),
                            profile: me, at: today.addingTimeInterval(-86_400 * 3), calendar: calendar)
        state.hideFromHistory(series("1").ref, profile: me)

        let stats = state.readingStats(profile: me, gates: [:], favorites: 2, bookmarks: 5,
                                       today: today, calendar: calendar)
        XCTAssertEqual(stats.chaptersRead, 3, "hidden from History still counts")
        XCTAssertEqual(stats.seriesStarted, 2)
        XCTAssertEqual(stats.seriesCaughtUp, 1)
        XCTAssertEqual(stats.today, ReadingDay(seconds: 120, pages: 10))
        XCTAssertEqual(stats.lastSevenDays.pages, 14)
        XCTAssertEqual(stats.logged.seconds, 180)
        XCTAssertEqual(stats.streak, 1)
        XCTAssertEqual(stats.recentDays.count, ReadingStats.recentDayCount)
        XCTAssertEqual(stats.recentDays.last?.pages, 10)
        XCTAssertEqual(stats.favorites, 2)
        XCTAssertEqual(stats.bookmarks, 5)
        // 2025-11-30 is a Sunday: the first day of a Sunday week, the last of a Monday one.
        XCTAssertEqual(stats.thisWeek.map { $0?.pages }, [10, nil, nil, nil, nil, nil, nil])
        calendar.firstWeekday = 2
        let monday = state.readingStats(profile: me, gates: [:], favorites: 0, bookmarks: 0,
                                        today: today, calendar: calendar)
        XCTAssertEqual(monday.thisWeek.map { $0?.pages }, [0, 0, 0, 4, 0, 0, 10])
    }

    /// Up to Date in Stats is the number of finished series, also for one
    /// whose saved listing has no counts.
    func testAnUpToDateSeriesCountsInStats() {
        read("1", completed: true, at: 100)
        read("2", completed: true, at: 100)
        state.updateBrowse(profile: me) { prefs in
            prefs.caughtUp = [CaughtUpEntry(series: self.series("1"), chapterCount: 1, caughtUpAt: Date(timeIntervalSince1970: 200))]
        }
        let stats = state.readingStats(profile: me, gates: [:], favorites: 0, bookmarks: 0)
        XCTAssertEqual(stats.seriesCaughtUp, 1)
        XCTAssertEqual(stats.seriesCaughtUp, state.seriesStates(profile: me, gates: [:]).finished)
    }

    /// Where the clock goes forward at midnight, that day starts at 01:00.
    func testAWeekThatStartsAtOneKeepsToday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Santiago")!
        calendar.firstWeekday = 1
        let wednesday = calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12))!
        state.recordReading(ReadingDay(seconds: 60, pages: 4), profile: me, at: wednesday, calendar: calendar)
        let week = state.readingStats(profile: me, gates: [:], favorites: 0, bookmarks: 0, today: wednesday,
                                      calendar: calendar).thisWeek
        XCTAssertEqual(week.map { $0?.pages }, [0, 0, 0, 4, nil, nil, nil])
    }
}
