import XCTest
@testable import MangaCore

private let serverID = UUID(uuidString: "3F2A1B4C-5D6E-4F70-8192-A3B4C5D6E7F8")!

private func series(_ id: String, _ title: String, unread: Int? = nil, pages: Int? = nil, read: Int? = nil,
                    chapters: Int? = nil, unit: SeriesCountUnit? = nil) -> SeriesSummary {
    SeriesSummary(ref: SeriesRef(serverID: serverID, seriesID: id), title: title, coverURL: nil, unreadCount: unread,
                  pageCount: pages, pagesRead: read, chapterCount: chapters, countUnit: unit)
}

/// Finished series leave Continue Reading (TESTING_GUIDE HOM-10, John
/// 2026-12-09: "once finished, it should be dropped from continue reading").
final class FinishedContinueReadingTests: XCTestCase {
    func testFinishedFromWhatTheListingSays() {
        XCTAssertTrue(series("1", "Kavita done", pages: 200, read: 200).isFinished, "every page read")
        XCTAssertFalse(series("2", "Kavita reading", pages: 200, read: 120).isFinished)
        XCTAssertFalse(series("3", "Kavita empty", pages: 0, read: 0).isFinished, "no pages isn't finished")
        var counted = series("4", "Kavita poster count", chapters: 12)
        counted.unreadChapters = 0
        XCTAssertTrue(counted.isFinished, "unread chapters fetched per poster")
        counted.unreadChapters = 1
        XCTAssertFalse(counted.isFinished)
        XCTAssertTrue(series("5", "Suwayomi done", unread: 0, chapters: 30).isFinished)
        XCTAssertFalse(series("6", "Suwayomi reading", unread: 3, chapters: 30).isFinished)
        XCTAssertFalse(series("7", "No chapter count", unread: 0).isFinished, "unknown size isn't finished")
        XCTAssertFalse(series("8", "No counts").isFinished)
        XCTAssertFalse(series("9", "Komga", unread: 0, chapters: 5, unit: .book).isFinished,
                       "Komga's unread count leaves out books in progress")
    }

    func testFinishedSeriesLeaveContinueReading() {
        let prefs = BrowsePreferences()
        let done = series("1", "Done", unread: 0, chapters: 10)
        let reading = series("2", "Reading", unread: 2, chapters: 10)
        let unknown = series("3", "Unknown")
        XCTAssertEqual(prefs.filterContinueReading([done, reading, unknown], lastRead: { _ in nil }).map(\.title),
                       ["Reading", "Unknown"])
        XCTAssertEqual(prefs.filterContinueReading([done, reading], lastRead: { _ in nil },
                                                   listingIsOwn: { _ in false }).map(\.title),
                       ["Done", "Reading"], "another reader's counts don't finish it for this profile")
        let newChapter = series("1", "Done", unread: 1, chapters: 11)
        XCTAssertEqual(prefs.filterContinueReading([newChapter], lastRead: { _ in nil }).map(\.title), ["Done"],
                       "a new chapter brings it back")
    }

    /// Finished from Home: the listing still has the counts from before.
    func testUpToDateKeepsTheCountsOfTheFinishedSeries() {
        var prefs = BrowsePreferences()
        let listed = series("1", "Willow", unread: 20, pages: 400, read: 380, chapters: 20)
        let chapters = (0..<20).map { Chapter(id: "\($0)", seriesRef: listed.ref, title: "\($0 + 1)", number: Double($0 + 1),
                                              pageCount: 20, isRead: true) }
        let detail = SeriesDetail(summary: listed, synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
        prefs.noteCaughtUp(detail, summary: listed, now: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(prefs.caughtUp.first?.series.pagesRead, 400)
        XCTAssertEqual(prefs.caughtUp.first?.series.unreadChapters, 0)
        XCTAssertEqual(prefs.caughtUp.first.map { PosterBadges(series: $0.series).corner }, .finished)
    }

    func testUpToDateSeriesLeaveContinueReadingUntilReadAgain() {
        var prefs = BrowsePreferences()
        // A summary with no counts, as this profile's own Continue Reading keeps it.
        let s = series("1", "Willow")
        let chapters = (0..<3).map { Chapter(id: "\($0)", seriesRef: s.ref, title: "\($0 + 1)", number: Double($0 + 1),
                                             pageCount: 20, isRead: true) }
        let detail = SeriesDetail(summary: s, synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
        prefs.noteCaughtUp(detail, now: Date(timeIntervalSince1970: 200))

        XCTAssertTrue(prefs.filterContinueReading([s], lastRead: { _ in Date(timeIntervalSince1970: 150) }).isEmpty,
                      "finished the last chapter, then the series page saw every chapter read")
        XCTAssertTrue(prefs.filterContinueReading([s], lastRead: { _ in nil }).isEmpty)
        XCTAssertEqual(prefs.filterContinueReading([s], lastRead: { _ in Date(timeIntervalSince1970: 300) }).map(\.title),
                       ["Willow"], "read again after it was Up to Date")

        // A new chapter shows up in a feed: out of Up to Date, back in Continue Reading.
        prefs.pruneCaughtUp(seenIn: [series("1", "Willow", unread: 1, chapters: 4)])
        XCTAssertEqual(prefs.filterContinueReading([s], lastRead: { _ in Date(timeIntervalSince1970: 150) }).map(\.title),
                       ["Willow"])
    }

    func testAnotherReadersCountsDontEndUpToDate() {
        var prefs = BrowsePreferences()
        let s = series("1", "Willow")
        let chapters = (0..<3).map { Chapter(id: "\($0)", seriesRef: s.ref, title: "\($0 + 1)", number: Double($0 + 1),
                                             pageCount: 20, isRead: true) }
        prefs.noteCaughtUp(SeriesDetail(summary: s, synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters),
                           now: Date(timeIntervalSince1970: 200))
        XCTAssertFalse(prefs.pruneCaughtUp(seenIn: [series("1", "Willow", unread: 3, chapters: 3)], listingIsOwn: { _ in false }))
        XCTAssertFalse(prefs.pruneCaughtUp(seenIn: [series("1", "Willow", unread: 3)], listingIsOwn: { _ in false }),
                       "a listing without a chapter count says nothing")
        XCTAssertTrue(prefs.pruneCaughtUp(seenIn: [series("1", "Willow", unread: 0, chapters: 4)], listingIsOwn: { _ in false }),
                      "a fourth chapter came, whoever read it")
    }

    func testProfileFilterUsesServerCountsOnlyWhereItSyncs() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        let done = series("1", "Done", unread: 0, chapters: 10)
        XCTAssertTrue(state.filterContinueReading([done], profile: p).isEmpty, "syncing profiles go by the server")

        var settings = state.serverSettings(profile: p, server: serverID)
        settings.syncProgressToServer = false
        state.setServerSettings(settings, profile: p, server: serverID)
        XCTAssertEqual(state.filterContinueReading([done], profile: p).map(\.title), ["Done"],
                       "a profile that keeps its progress here isn't finished by the server's counts")
    }

    func testDismissedStillWorksBesideFinished() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        let a = series("1", "A", unread: 2, chapters: 5), b = series("2", "B", unread: 0, chapters: 5)
        state.recordProgress(a.ref, chapterID: "c1", page: 2, completed: false, profile: p,
                             now: Date(timeIntervalSince1970: 100))
        state.updateBrowse(profile: p) { $0.dismissFromContinueReading(a.ref, at: Date(timeIntervalSince1970: 200)) }
        XCTAssertTrue(state.filterContinueReading([a, b], profile: p).isEmpty)
        state.recordProgress(a.ref, chapterID: "c1", page: 3, completed: false, profile: p,
                             now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(state.filterContinueReading([a, b], profile: p).map(\.title), ["A"])
    }
}
