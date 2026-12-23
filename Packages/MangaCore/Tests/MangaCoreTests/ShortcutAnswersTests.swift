import XCTest
@testable import MangaCore

/// What Siri and Shortcuts commands pick and say (docs/SHORTCUTS.md).
final class ShortcutAnswersTests: XCTestCase {
    private let server = UUID()

    private func series(_ id: String, unread: Int? = nil) -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: server, seriesID: id), title: "Series \(id)", coverURL: nil)
        s.unreadChapters = unread
        return s
    }

    private func stats(_ day: ReadingDay, streak: Int = 0) -> ReadingStats {
        ReadingStats(today: day, lastSevenDays: day, logged: day, streak: streak, recentDays: [day],
                     chaptersRead: 0, seriesStarted: 0, seriesCaughtUp: 0, favorites: 0, bookmarks: 0)
    }

    // MARK: Screens

    func testCollectionScreensOpenTheCollectionTab() {
        XCTAssertEqual(ShortcutScreen.stats.tab, "collection")
        XCTAssertEqual(ShortcutScreen.stats.collectionSection, "stats")
        XCTAssertEqual(ShortcutScreen.library.tab, "library")
        XCTAssertNil(ShortcutScreen.search.collectionSection)
    }

    // MARK: Continue reading

    func testContinueOpensTheNewestSeriesOnItsSavedPage() {
        let history = [HistoryEntry(series: series("a"), readAt: Date(), chaptersRead: 2),
                       HistoryEntry(series: series("b"), readAt: .distantPast, chaptersRead: 1)]
        let target = ShortcutAnswers.continueTarget(history: history) { ref in
            ref.seriesID == "a" ? SeriesProgress(chapterID: "c3", page: 7) : nil
        }
        XCTAssertEqual(target, ContinueTarget(series: series("a"), chapterID: "c3", page: 7))
    }

    func testContinueAfterAFinishedChapterLetsTheSeriesPickTheNextOne() {
        let history = [HistoryEntry(series: series("a"), readAt: Date(), chaptersRead: 3)]
        let target = ShortcutAnswers.continueTarget(history: history) { _ in
            SeriesProgress(chapterID: "c3", page: 20, readChapterIDs: ["c1", "c2", "c3"])
        }
        XCTAssertEqual(target?.chapterID, nil)
        XCTAssertEqual(target?.page, nil)
    }

    func testContinueWithNoHistoryHasNothing() {
        XCTAssertNil(ShortcutAnswers.continueTarget(history: []) { _ in nil })
    }

    // MARK: Today

    func testTodayWithNoReading() {
        XCTAssertEqual(ShortcutAnswers.today(stats(.zero)), "You haven't read anything today yet.")
    }

    func testTodaySaysTimePagesChaptersAndStreak() {
        let s = stats(ReadingDay(seconds: 65 * 60, pages: 120, chapters: 3), streak: 4)
        XCTAssertEqual(ShortcutAnswers.today(s),
                       "Today you read for 1 hour and 5 minutes: 120 pages and 3 chapters. That's a 4 day streak.")
    }

    func testTodaySingularAndNoStreakOfOne() {
        let s = stats(ReadingDay(seconds: 60, pages: 1, chapters: 0), streak: 1)
        XCTAssertEqual(ShortcutAnswers.today(s), "Today you read for 1 minute: 1 page.")
    }

    // MARK: Unread

    func testUnreadListsMostUnreadFirstAndCountsTheRest() {
        let favorites = ["a": 2, "b": 9, "c": 0, "d": 5, "e": 1].map { Favorite(series: series($0.key), unreadChapters: $0.value) }
        let answer = ShortcutAnswers.unread(favorites)
        XCTAssertEqual(answer.titles, ["Series b", "Series d", "Series a", "Series e"])
        XCTAssertEqual(answer.sentence,
                       "4 favorites have unread chapters: Series b (9), Series d (5), Series a (2), and 1 more.")
    }

    func testUnreadWhenCaughtUpOrEmpty() {
        XCTAssertEqual(ShortcutAnswers.unread([Favorite(series: series("a"), unreadChapters: 0)]).sentence,
                       "You're caught up on all your favorites.")
        XCTAssertEqual(ShortcutAnswers.unread([]).sentence, "You don't have any favorites yet.")
    }

    // MARK: New chapters

    func testNewChaptersFindsNewerChaptersAndMoreUnread() {
        let t0 = Date(timeIntervalSince1970: 1_000), t1 = Date(timeIntervalSince1970: 2_000)
        let before = [Favorite(series: series("a"), latestChapterAt: t0, unreadChapters: 0),
                      Favorite(series: series("b"), latestChapterAt: t0, unreadChapters: 1),
                      Favorite(series: series("c"), latestChapterAt: t0, unreadChapters: 0),
                      // Never refreshed before: its first values aren't news.
                      Favorite(series: series("d"))]
        let after = [Favorite(series: series("a"), latestChapterAt: t1, unreadChapters: 1),
                     Favorite(series: series("b"), latestChapterAt: t0, unreadChapters: 2),
                     Favorite(series: series("c"), latestChapterAt: t0, unreadChapters: 0),
                     Favorite(series: series("d"), latestChapterAt: t1, unreadChapters: 4)]
        let found = ShortcutAnswers.newChapters(before: before, after: after)
        XCTAssertEqual(found.map(\.title), ["Series a", "Series b"])
        XCTAssertEqual(ShortcutAnswers.newChaptersSentence(found, checked: 4), "New chapters in Series a and Series b.")
        XCTAssertEqual(ShortcutAnswers.newChaptersSentence([], checked: 4), "No new chapters in your 4 favorites.")
        XCTAssertEqual(ShortcutAnswers.newChaptersSentence([], checked: 0), "You don't have any favorites to check yet.")
    }

    // MARK: Random

    func testRandomPickIsOneOfTheSeries() {
        var rng = SystemRandomNumberGenerator()
        let pool = [series("a"), series("b"), series("a")]
        let pick = ShortcutAnswers.randomPick(from: pool, using: &rng)
        XCTAssertTrue(pick.map { ["a", "b"].contains($0.ref.seriesID) } ?? false)
        XCTAssertNil(ShortcutAnswers.randomPick(from: [], using: &rng))
    }

    func testContinueDoesNotNameABlurredSeries() {
        let target = ContinueTarget(series: series("a"), chapterID: "c3", page: 7)
        XCTAssertEqual(ShortcutAnswers.opening(target, blurred: false), "Opening Series a.")
        XCTAssertEqual(ShortcutAnswers.opening(target, blurred: true), "Opening where you left off.")
    }

    // MARK: Reader commands

    func testReaderCommandWording() {
        XCTAssertEqual(ReaderCommand.opened("Chapter 4"), "Opening Chapter 4.")
        XCTAssertEqual(ReaderCommand.opened(""), "Opening the chapter.")
        XCTAssertEqual(ReaderCommand.bookmarked(page: 12), "Bookmarked page 12.")
        XCTAssertEqual(ReaderCommand.allCases.count, 7)
    }
}
