import XCTest
@testable import MangaCore

/// Home's Pick Up Again row: started, not read for 60 days, not finished
/// (TESTING_GUIDE HOM-13).
final class PickUpAgainTests: XCTestCase {
    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
    private var state = AppState.initial()
    private var me: UUID { state.activeProfile!.id }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        state = AppState.initial()
        state.servers.append(server)
    }

    private func series(_ id: String, unread: Int? = nil, chapters: Int? = nil) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil,
                      unreadCount: unread, chapterCount: chapters)
    }

    private func read(_ s: SeriesSummary, daysAgo: Int) {
        state.recordProgress(s.ref, chapterID: "c1", page: 2, completed: false, profile: me,
                             now: now.addingTimeInterval(-Double(daysAgo) * 86_400), series: s)
    }

    private var row: [String] { state.pickUpAgain(profile: me, gates: [:], now: now).map(\.ref.seriesID) }

    func testListsWhatWasLeftSixtyDaysAgoMostRecentFirst() {
        read(series("recent"), daysAgo: 59)
        read(series("old"), daysAgo: 200)
        read(series("just"), daysAgo: 61)
        XCTAssertEqual(row, ["just", "old"])
        read(series("old"), daysAgo: 0)
        XCTAssertEqual(row, ["just"], "read again: back in Continue Reading, out of this row")
    }

    func testLeavesOutFinishedAndRemovedOnes() {
        read(series("done", unread: 0, chapters: 10), daysAgo: 90)
        read(series("upToDate"), daysAgo: 90)
        read(series("removed"), daysAgo: 90)
        read(series("waiting", unread: 3, chapters: 10), daysAgo: 90)
        state.updateBrowse(profile: me) { prefs in
            prefs.caughtUp = [CaughtUpEntry(series: self.series("upToDate"), chapterCount: 3, caughtUpAt: self.now)]
            prefs.dismissFromContinueReading(self.series("removed").ref, at: self.now)
        }
        XCTAssertEqual(row, ["waiting"])
        // Read after it was removed, then left again: offered again.
        read(series("removed"), daysAgo: -1)
        XCTAssertTrue(state.pickUpAgain(profile: me, gates: [:], now: now.addingTimeInterval(62 * 86_400)).contains { $0.ref.seriesID == "removed" })
    }

    /// Only Visible series, like Home's other rows, and none from a server
    /// that hasn't said yet.
    func testListsOnlyVisibleSeries() {
        for id in ["1", "2", "3"] { read(series(id), daysAgo: 90) }
        state.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Drama"])))
        let gates = [server.id: SeriesGate(hidden: ["1"], blurred: ["2"])]
        XCTAssertEqual(state.pickUpAgain(profile: me, gates: gates, now: now).map(\.ref.seriesID), ["3"])
        XCTAssertEqual(state.pickUpAgain(profile: me, gates: [:], now: now), [])
    }

    /// The listing saved with a series' progress is from before the
    /// reading: pages (Kavita), chapters (Suwayomi) or books (Komga).
    func testAFinishedSeriesStaysOutAndCounts() {
        var pages = series("pages"), books = series("books", unread: 0, chapters: 2)
        (pages.pageCount, pages.pagesRead) = (40, 20)
        books.countUnit = .book
        let listed = [pages, series("chapters", unread: 1, chapters: 2), books]
        func detail(_ s: SeriesSummary, lastRead: Bool) -> SeriesDetail {
            let chapters = ["c1", "c2"].map { Chapter(id: $0, seriesRef: s.ref, title: $0, number: 1, pageCount: 20,
                                                      isRead: $0 == "c1" || lastRead) }
            return SeriesDetail(summary: s, synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
        }
        func finished() -> Int {
            state.readingStats(profile: me, gates: [:], favorites: 0, bookmarks: 0, today: now).seriesCaughtUp
        }
        for s in listed {
            state.recordProgress(s.ref, chapterID: "c2", page: 19, completed: true, profile: me,
                                 now: now.addingTimeInterval(-90 * 86_400), series: s)
            XCTAssertTrue(state.noteOwnCounts(of: detail(s, lastRead: true), profile: me), s.title)
            XCTAssertFalse(state.noteOwnCounts(of: detail(s, lastRead: true), profile: me), "nothing new to save")
        }
        XCTAssertEqual(row, [])
        XCTAssertEqual(finished(), 3)

        // Marked unread again: offered again.
        XCTAssertTrue(state.noteOwnCounts(of: detail(books, lastRead: false), profile: me))
        XCTAssertEqual(row, ["books"])
        XCTAssertEqual(finished(), 2)
        XCTAssertEqual(state.progress(books.ref, profile: me)?.updatedAt, now.addingTimeInterval(-90 * 86_400))
        XCTAssertFalse(state.noteOwnCounts(of: detail(series("never read"), lastRead: true), profile: me))
    }

    func testAServerThatIsGoneTakesItsSeriesAlong() {
        read(series("1"), daysAgo: 90)
        state.servers = []
        XCTAssertEqual(row, [])
    }
}
