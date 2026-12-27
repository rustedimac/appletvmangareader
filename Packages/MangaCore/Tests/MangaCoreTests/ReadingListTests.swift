import XCTest
@testable import MangaCore

/// The app's own lists of series (Collection > Lists): making and
/// arranging them, sorting and shuffling, what a profile may see, and that
/// they survive saving, sync, backups and removing a server.
final class ReadingListTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    /// One profile, one Kavita server, series "1"..."4"; "1" is a favorite.
    private func fixture() -> (state: AppState, me: UUID, server: UUID, series: [SeriesSummary]) {
        let state = SyncFixtures.populated()
        let server = state.servers[0].id
        let titles = ["Star Harbor", "Paper Comet", "Quiet Orchard", "Amber Tide"]
        let series = titles.enumerated().map { SyncFixtures.series(server, "\($0.offset + 1)", $0.element) }
        return (state, state.activeProfile!.id, server, series)
    }

    private func titles(_ s: AppState, _ list: UUID, _ me: UUID) -> [String] {
        s.sorted(s.visibleReadingListEntries(list, profile: me), list: list, profile: me).map(\.series.title)
    }

    // MARK: Lists

    func testCreateRenameDeleteAndNames() throws {
        var (s, me, _, _) = fixture()
        let a = try XCTUnwrap(s.createReadingList(named: "  Rainy Day\nRereads ", profile: me, now: t0))
        XCTAssertEqual(a.name, "Rainy Day Rereads")
        XCTAssertNil(s.createReadingList(named: "rainy day rereads", profile: me), "names are unique, whatever the case")
        XCTAssertNil(s.createReadingList(named: "   ", profile: me))
        let b = try XCTUnwrap(s.createReadingList(named: "Try Next", profile: me, now: at(1)))
        XCTAssertEqual(s.readingLists(profile: me).map(\.order), [0, 1])

        XCTAssertFalse(s.renameReadingList(b.id, to: "Rainy Day Rereads", profile: me))
        XCTAssertTrue(s.renameReadingList(b.id, to: "try next", profile: me, now: at(2)), "its own name in another case is fine")
        XCTAssertEqual(s.readingList(b.id, profile: me)?.modifiedAt, at(2))
        XCTAssertEqual(ReadingList.cleanName(String(repeating: "x", count: 200))?.count, ReadingList.maxNameLength)

        s.deleteReadingList(a.id, profile: me)
        XCTAssertEqual(s.readingLists(profile: me).map(\.name), ["try next"])
        XCTAssertEqual(s.readingLists(profile: me).map(\.order), [0])
        s.deleteReadingList(b.id, profile: me)
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists, "nothing is saved once the last list goes")
    }

    func testMoveAndDuplicateLists() throws {
        var (s, me, _, series) = fixture()
        let ids = ["A", "B", "C"].map { s.createReadingList(named: $0, profile: me, now: t0)!.id }
        s.setSeries(series[1], inReadingList: ids[0], true, profile: me, now: at(1))
        s.setReadingListSort(.shuffled(seed: 5), list: ids[0], profile: me, now: at(2))

        s.moveReadingList(ids[2], to: 0, profile: me, now: at(3))
        XCTAssertEqual(s.readingLists(profile: me).map(\.name), ["C", "A", "B"])
        XCTAssertEqual(s.readingLists(profile: me).map(\.order), [0, 1, 2])

        let copy = try XCTUnwrap(s.duplicateReadingList(ids[0], profile: me, now: at(4)))
        XCTAssertEqual(s.readingLists(profile: me).map(\.name), ["C", "A", "A 2", "B"])
        XCTAssertEqual(copy.items.map(\.ref), [series[1].ref])
        XCTAssertEqual(copy.sort, .shuffled(seed: 5))
        XCTAssertNotEqual(copy.id, ids[0])
    }

    // MARK: Series

    func testAddRemoveAndOrderSeries() throws {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        let other = s.createReadingList(named: "Other", profile: me, now: t0)!.id
        for (i, one) in series.enumerated() { s.setSeries(one, inReadingList: list, true, profile: me, now: at(Double(i))) }
        s.setSeries(series[0], inReadingList: list, true, profile: me, now: at(50))
        XCTAssertEqual(s.readingList(list, profile: me)?.items.count, 4, "a series is in a list once")
        s.setSeries(series[1], inReadingList: other, true, profile: me, now: at(5))

        // Being listed doesn't favorite a series, and the other way round.
        XCTAssertFalse(s.isFavorite(series[1].ref, profile: me))
        XCTAssertEqual(s.readingListIDs(containing: series[1].ref, profile: me), [list, other])
        XCTAssertEqual(s.readingListIDs(containing: series[2].ref, profile: me), [list])
        // The title is saved once, however many lists hold the series.
        XCTAssertEqual(s.profileData[me.uuidString]?.readingLists?.series.count, 4)

        s.setReadingListSort(ReadingListSort(key: .listOrder, ascending: true), list: list, profile: me)
        s.moveSeries(series[3].ref, before: series[0].ref, inReadingList: list, profile: me)
        XCTAssertEqual(titles(s, list, me), ["Amber Tide", "Star Harbor", "Paper Comet", "Quiet Orchard"])
        s.moveSeries(series[3].ref, before: nil, inReadingList: list, profile: me)
        XCTAssertEqual(titles(s, list, me), ["Star Harbor", "Paper Comet", "Quiet Orchard", "Amber Tide"])

        s.setSeries(series[1], inReadingList: list, false, profile: me)
        XCTAssertEqual(titles(s, list, me), ["Star Harbor", "Quiet Orchard", "Amber Tide"])
        XCTAssertNotNil(s.profileData[me.uuidString]?.readingLists?.series[series[1].ref.storageKey], "still in Other")
        s.setSeries(series[1], inReadingList: other, false, profile: me)
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists?.series[series[1].ref.storageKey])
        XCTAssertTrue(s.isFavorite(series[0].ref, profile: me), "lists never touch Favorites")
    }

    /// Undo for Remove from List: the series goes back in its old place,
    /// with its saved title even when no other list held it.
    /// (Undo re-inserts the one item, so other edits to the list stay.)
    func testRestoringAListPutsTheSeriesBackInItsPlace() throws {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        for (i, one) in series.enumerated() { s.setSeries(one, inReadingList: list, true, profile: me, now: at(Double(i))) }
        s.setReadingListSort(ReadingListSort(key: .listOrder, ascending: true), list: list, profile: me)
        let before = try XCTUnwrap(s.readingList(list, profile: me))

        s.setSeries(series[1], inReadingList: list, false, profile: me, now: at(10))
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists?.series[series[1].ref.storageKey])
        s.restoreSeries(series[1], inReadingList: before, profile: me)

        XCTAssertEqual(s.readingList(list, profile: me)?.items, before.items, "same place, same date added")
        XCTAssertEqual(titles(s, list, me), ["Star Harbor", "Paper Comet", "Quiet Orchard", "Amber Tide"])
    }

    /// The Mac takes several out at once; they go back in the list's order.
    func testRestoringSeveralKeepsTheOrder() throws {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        for (i, one) in series.enumerated() { s.setSeries(one, inReadingList: list, true, profile: me, now: at(Double(i))) }
        let before = try XCTUnwrap(s.readingList(list, profile: me))
        for i in [0, 2] { s.setSeries(series[i], inReadingList: list, false, profile: me, now: at(10)) }
        for i in [0, 2] { s.restoreSeries(series[i], inReadingList: before, profile: me) }
        XCTAssertEqual(s.readingList(list, profile: me)?.items, before.items)
    }

    func testMoveToTheSamePlaceDoesNotStampTheList() {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        s.setSeries(series[0], inReadingList: list, true, profile: me, now: at(1))
        s.setSeries(series[1], inReadingList: list, true, profile: me, now: at(2))
        s.moveSeries(series[0].ref, before: series[1].ref, inReadingList: list, profile: me, now: at(9))
        XCTAssertEqual(s.readingList(list, profile: me)?.modifiedAt, at(2))
    }

    func testMovesFromTheHoldMenu() {
        let r = (1...4).map { SeriesRef(serverID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, seriesID: "\($0)") }
        // First to Last: Up is earlier in the list.
        XCTAssertEqual(ReadingListMove.available(for: r[0], in: r, ascending: true), [.down, .bottom])
        XCTAssertEqual(ReadingListMove.available(for: r[3], in: r, ascending: true), [.top, .up])
        XCTAssertEqual(ReadingListMove.available(for: r[1], in: r, ascending: true), ReadingListMove.allCases)
        XCTAssertEqual(ReadingListMove.up.target(of: r[2], in: r, ascending: true), .before(r[1]))
        XCTAssertEqual(ReadingListMove.down.target(of: r[1], in: r, ascending: true), .before(r[3]))
        XCTAssertEqual(ReadingListMove.down.target(of: r[2], in: r, ascending: true), .end)
        XCTAssertEqual(ReadingListMove.top.target(of: r[2], in: r, ascending: true), .before(r[0]))
        XCTAssertNil(ReadingListMove.top.target(of: r[0], in: r, ascending: true))
        // Last to First: the page shows 4 3 2 1, so Up on the page is later in the list.
        XCTAssertEqual(ReadingListMove.available(for: r[3], in: r, ascending: false), [.down, .bottom])
        XCTAssertEqual(ReadingListMove.up.target(of: r[1], in: r, ascending: false), .before(r[3]))
        XCTAssertEqual(ReadingListMove.top.target(of: r[1], in: r, ascending: false), .end)
        XCTAssertNil(ReadingListMove.up.target(of: SeriesRef(serverID: UUID(), seriesID: "x"), in: r, ascending: true))
    }

    func testDragsOnTheReorderPage() {
        let r = (1...4).map { SeriesRef(serverID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, seriesID: "\($0)") }
        XCTAssertNil(ReadingListMoveTarget.drag(from: 1, to: 1, in: r, ascending: true))
        XCTAssertNil(ReadingListMoveTarget.drag(from: 1, to: 2, in: r, ascending: true), "dropped right below itself")
        XCTAssertEqual(ReadingListMoveTarget.drag(from: 3, to: 0, in: r, ascending: true), .before(r[0]))
        XCTAssertEqual(ReadingListMoveTarget.drag(from: 0, to: 4, in: r, ascending: true), .end)
        XCTAssertEqual(ReadingListMoveTarget.drag(from: 0, to: 3, in: r, ascending: true), .before(r[3]))
        // Shown Last to First (4 3 2 1): dragging 1 (row 3) to the top puts it after 4 in the list.
        let shown = Array(r.reversed())
        XCTAssertEqual(ReadingListMoveTarget.drag(from: 3, to: 0, in: shown, ascending: false), .end)
        XCTAssertEqual(ReadingListMoveTarget.drag(from: 0, to: 4, in: shown, ascending: false), .before(r[0]))
        XCTAssertEqual(ReadingListMoveTarget.drag(from: 0, to: 2, in: shown, ascending: false), .before(r[2]))
    }

    func testMovingByHandSwitchesToListOrderAndKeepsHiddenPlaces() {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        for (i, one) in series.enumerated() { s.setSeries(one, inReadingList: list, true, profile: me, now: at(Double(i))) }
        s.shuffleReadingList(list, profile: me, seed: 3)
        // Series 2 isn't shown (say it's Hidden): moving 4 up past 3 keeps 2 where it was.
        let shown = [series[0], series[2], series[3]].map(\.ref)
        let target = ReadingListMove.up.target(of: series[3].ref, in: shown, ascending: true)!
        s.moveSeries(series[3].ref, to: target, inReadingList: list, profile: me, now: at(10))
        XCTAssertEqual(s.readingListSort(list, profile: me), ReadingListSort(key: .listOrder, ascending: true))
        XCTAssertEqual(s.readingList(list, profile: me)?.items.map(\.ref.seriesID), ["1", "2", "4", "3"])
        XCTAssertEqual(s.readingList(list, profile: me)?.modifiedAt, at(10))

        // Already in List Order, Last to First: the direction stays.
        s.setReadingListSort(ReadingListSort(key: .listOrder, ascending: false), list: list, profile: me)
        s.moveSeries(series[0].ref, to: .end, inReadingList: list, profile: me, now: at(11))
        XCTAssertEqual(s.readingListSort(list, profile: me).ascending, false)
        XCTAssertEqual(s.readingList(list, profile: me)?.items.map(\.ref.seriesID), ["2", "4", "3", "1"])
    }

    func testFreshTitlesComeFromFavoritesAndRefreshes() {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        s.setSeries(series[0], inReadingList: list, true, profile: me, now: at(1))
        s.setSeries(series[1], inReadingList: list, true, profile: me, now: at(2))
        var renamed = series[1]
        renamed.title = "Paper Comet: Second Edition"
        renamed.unreadCount = 4
        s.refreshListedSeries(renamed, profile: me)
        s.refreshListedSeries(series[2], profile: me)
        let entries = s.readingListEntries(list, profile: me)
        XCTAssertEqual(entries.map(\.series.title), ["Star Harbor", "Paper Comet: Second Edition"])
        XCTAssertEqual(entries[1].unreadChapters, 4)
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists?.series[series[2].ref.storageKey],
                     "a series in no list isn't saved")
    }

    // MARK: Sort

    func testSorts() {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        for (i, one) in [series[2], series[0], series[3], series[1]].enumerated() {
            s.setSeries(one, inReadingList: list, true, profile: me, now: at(Double(i)))
        }
        // A new list follows the default: newest added first.
        XCTAssertEqual(titles(s, list, me), ["Paper Comet", "Amber Tide", "Star Harbor", "Quiet Orchard"])

        s.setReadingListDefaultSort(ReadingListSort(key: .title, ascending: true), profile: me)
        XCTAssertEqual(titles(s, list, me), ["Amber Tide", "Paper Comet", "Quiet Orchard", "Star Harbor"])

        // The list's own sort wins over the default, and can be reset.
        s.setReadingListSort(ReadingListSort(key: .listOrder, ascending: false), list: list, profile: me)
        XCTAssertEqual(titles(s, list, me), ["Paper Comet", "Amber Tide", "Star Harbor", "Quiet Orchard"])
        // Only Star Harbor (the fixture's favorite) was read: it leads, the rest by title.
        s.setReadingListSort(ReadingListSort(key: .lastRead, ascending: false), list: list, profile: me)
        XCTAssertEqual(titles(s, list, me), ["Star Harbor", "Amber Tide", "Paper Comet", "Quiet Orchard"])
        s.setReadingListSort(nil, list: list, profile: me)
        XCTAssertEqual(titles(s, list, me), ["Amber Tide", "Paper Comet", "Quiet Orchard", "Star Harbor"])

        s.setReadingListDefaultSort(.default, profile: me)
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists?.defaultSort)
    }

    func testNewlyAddedAndNewlyUpdatedUseTheServersDates() {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        var dated = series
        dated[1].serverAddedAt = at(300); dated[1].latestChapterAt = at(10)
        dated[2].serverAddedAt = at(100); dated[2].latestChapterAt = at(900)
        for (i, one) in dated.enumerated() { s.setSeries(one, inReadingList: list, true, profile: me, now: at(Double(i))) }
        s.setReadingListSort(ReadingListSort(key: .serverAdded, ascending: false), list: list, profile: me)
        XCTAssertEqual(Array(titles(s, list, me).prefix(2)), ["Paper Comet", "Quiet Orchard"], "unknown dates go last")
        s.setReadingListSort(ReadingListSort(key: .latestChapter, ascending: false), list: list, profile: me)
        XCTAssertEqual(Array(titles(s, list, me).prefix(2)), ["Quiet Orchard", "Paper Comet"])

        // Series detail refreshes the dates saved with a listed series.
        var summary = series[3]
        summary.serverAddedAt = at(999)
        let detail = SeriesDetail(summary: summary, synopsis: nil, authors: [], genres: [], status: nil, chapters: [])
        s.updateFavorite(from: detail, profile: me)
        s.setReadingListSort(ReadingListSort(key: .serverAdded, ascending: false), list: list, profile: me)
        XCTAssertEqual(titles(s, list, me).first, "Amber Tide")
        XCTAssertEqual(ReadingListSortKey.serverAdded.title, "Date Added")
        XCTAssertEqual(ReadingListSortKey.latestChapter.title, "Last Updated")
    }

    /// Start Reading passes over finished series unless the list (or
    /// Settings > Lists) says otherwise, and opens the first one when every
    /// series is finished.
    func testStartReadingSkipsFinishedSeries() {
        var (s, me, _, series) = fixture()
        var done = series
        // Star Harbor is the fixture's favorite, with no counts: not finished.
        done[1].unreadChapters = 0
        done[1].chapterCount = 3
        done[2].unreadChapters = 4
        done[3].unreadChapters = 0
        done[3].chapterCount = 12
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        for one in done { s.setSeries(one, inReadingList: list, true, profile: me, now: t0) }
        s.setReadingListSort(ReadingListSort(key: .title, ascending: true), list: list, profile: me)
        func start() -> String? {
            s.readingListStart(s.sorted(s.visibleReadingListEntries(list, profile: me), list: list, profile: me),
                               list: list, profile: me)?.series.title
        }
        // A to Z: Amber Tide (finished), Paper Comet (finished), Quiet Orchard, Star Harbor.
        XCTAssertTrue(s.readingListSkipsFinished(list, profile: me), "on by default")
        XCTAssertEqual(start(), "Quiet Orchard")

        s.setReadingListDefaultSkipsFinished(false, profile: me)
        XCTAssertEqual(start(), "Amber Tide")
        s.setReadingListSkipsFinished(true, list: list, profile: me, now: at(1))
        XCTAssertEqual(start(), "Quiet Orchard", "the list's own choice wins")
        XCTAssertEqual(s.readingList(list, profile: me)?.modifiedAt, at(1))
        s.setReadingListSkipsFinished(nil, list: list, profile: me, now: at(2))
        XCTAssertEqual(start(), "Amber Tide", "back to the default")

        s.setReadingListDefaultSkipsFinished(true, profile: me)
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists?.skipsFinished, "the built-in default isn't saved")
        XCTAssertTrue(s.readingListOffersFavorites(profile: me), "asks by default")
        s.setReadingListOffersFavorites(false, profile: me)
        XCTAssertFalse(s.readingListOffersFavorites(profile: me))
        s.setReadingListOffersFavorites(true, profile: me)
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists?.offersFavorites, "the built-in default isn't saved")

        // No unread chapters but none known at all: not finished.
        var empty = series[2]
        empty.unreadChapters = 0
        empty.chapterCount = 0
        XCTAssertFalse(ListedSeries(series: empty, addedAt: t0, unreadChapters: 0).isFinished)

        // Every series finished: Start Reading still opens the first.
        let all = s.createReadingList(named: "Done", profile: me, now: t0)!.id
        s.setSeries(done[1], inReadingList: all, true, profile: me, now: t0)
        XCTAssertEqual(s.readingListStart(s.sorted(s.visibleReadingListEntries(all, profile: me), list: all, profile: me),
                                          list: all, profile: me)?.series.title, "Paper Comet")
    }

    /// A list can move on to its next series after a number of chapters
    /// (John, 2026-12-21): the list's own choice, else Settings > Lists,
    /// else after the last chapter. Every n-th chapter read from where the
    /// list opened the series offers the next one.
    func testListsMoveOnAfterANumberOfChapters() {
        var (s, me, _, _) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        XCTAssertEqual(s.readingListMoveOnAfter(list, profile: me), ListMoveOn.afterLastChapter, "after the last chapter by default")
        s.setReadingListDefaultMoveOnAfter(3, profile: me)
        XCTAssertEqual(s.readingListMoveOnAfter(list, profile: me), 3)
        s.setReadingListMoveOnAfter(1, list: list, profile: me, now: at(1))
        XCTAssertEqual(s.readingListMoveOnAfter(list, profile: me), 1, "the list's own choice wins")
        XCTAssertEqual(s.readingList(list, profile: me)?.modifiedAt, at(1))
        s.setReadingListMoveOnAfter(0, list: list, profile: me, now: at(2))
        XCTAssertEqual(s.readingListMoveOnAfter(list, profile: me), 0, "after the last chapter, though the default says 3")
        s.setReadingListMoveOnAfter(nil, list: list, profile: me, now: at(3))
        XCTAssertEqual(s.readingListMoveOnAfter(list, profile: me), 3, "back to the default")
        s.setReadingListDefaultMoveOnAfter(0, profile: me)
        XCTAssertNil(s.profileData[me.uuidString]?.readingLists?.moveOnAfter, "the built-in default isn't saved")
        s.setReadingListMoveOnAfter(500, list: list, profile: me, now: at(4))
        XCTAssertEqual(s.readingListMoveOnAfter(list, profile: me), ListMoveOn.maximum)

        // Opened at chapter index 4, moving on after 2: after index 5, 7, 9.
        let offers = (0..<10).filter { ListMoveOn.movesOn(after: $0, start: 4, chapters: 2) }
        XCTAssertEqual(offers, [5, 7, 9])
        XCTAssertEqual((0..<5).filter { ListMoveOn.movesOn(after: $0, start: 0, chapters: 1) }, [0, 1, 2, 3, 4])
        XCTAssertFalse(ListMoveOn.movesOn(after: 3, start: 0, chapters: 0), "after the last chapter counts nothing")
        XCTAssertEqual(ListMoveOn.label(0), "Last Chapter")
        XCTAssertEqual(ListMoveOn.label(1), "1 Chapter")
        XCTAssertEqual(ListMoveOn.label(5), "5 Chapters")
    }

    /// After a series' last chapter, Start Reading moves on to the next
    /// series in the order it saw, passing over finished ones when the list
    /// skips them, and stops after the last.
    func testStartReadingMovesOnToTheNextSeries() {
        var (s, me, _, series) = fixture()
        var done = series
        done[1].unreadChapters = 0
        done[1].chapterCount = 3
        let queue = done.map { ListedSeries(series: $0, addedAt: t0, unreadChapters: $0.unreadChapters) }
        func next(after i: Int, skips: Bool, isFinished: (ListedSeries) -> Bool = { $0.isFinished }) -> SeriesRef? {
            AppState.readingListNext(queue, after: queue[i].series.ref, skipsFinished: skips,
                                     isFinished: isFinished)?.series.ref
        }
        XCTAssertEqual(next(after: 0, skips: true), queue[2].series.ref, "passes over the finished one")
        XCTAssertEqual(next(after: 0, skips: false), queue[1].series.ref, "Include Finished Series")
        XCTAssertEqual(next(after: 2, skips: true), queue[3].series.ref)
        XCTAssertNil(next(after: 3, skips: true), "nothing after the last; it doesn't go round")
        // Reading done since the list saved its counts decides, as the app
        // passes (the poster's check).
        XCTAssertEqual(next(after: 0, skips: true, isFinished: { $0.series.ref == queue[2].series.ref }),
                       queue[1].series.ref)
        XCTAssertNil(AppState.readingListNext(queue, after: SeriesRef(serverID: UUID(), seriesID: "gone"),
                                              skipsFinished: true))
        // Start Reading takes the same answer about finished series: one
        // the list still counts as unread, but read since, is passed over.
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        for one in done { s.setSeries(one, inReadingList: list, true, profile: me, now: t0) }
        s.setReadingListSort(ReadingListSort(key: .title, ascending: true), list: list, profile: me)
        let sorted = s.sorted(s.visibleReadingListEntries(list, profile: me), list: list, profile: me)
        // A to Z: Amber Tide, Paper Comet (finished), Quiet Orchard, Star Harbor.
        XCTAssertEqual(s.readingListStart(sorted, list: list, profile: me)?.series.title, "Amber Tide")
        XCTAssertEqual(s.readingListStart(sorted, list: list, profile: me,
                                          isFinished: { $0.isFinished || $0.series.title == "Amber Tide" })?.series.title,
                       "Quiet Orchard")
    }

    func testShuffleKeepsItsOrderUntilReshuffled() {
        var (s, me, server, _) = fixture()
        let list = s.createReadingList(named: "Big", profile: me, now: t0)!.id
        for i in 0..<40 {
            s.setSeries(SyncFixtures.series(server, "s\(i)", "Series \(i)"), inReadingList: list, true, profile: me, now: at(Double(i)))
        }
        s.shuffleReadingList(list, profile: me, seed: 11)
        let first = titles(s, list, me)
        XCTAssertEqual(titles(s, list, me), first, "the same seed gives the same order")
        XCTAssertEqual(Set(first).count, 40)
        XCTAssertNotEqual(first, (0..<40).map { "Series \($0)" })
        s.shuffleReadingList(list, profile: me, seed: 12)
        XCTAssertNotEqual(titles(s, list, me), first)

        let sort = s.readingListSort(list, profile: me)
        XCTAssertEqual(sort.reversed(), sort, "Random has no direction")
        XCTAssertNil(sort.directionLabel)
        XCTAssertEqual(sort.selecting(.random, newSeed: { 99 }), .shuffled(seed: 99), "picking Random again reshuffles")
        XCTAssertEqual(sort.selecting(.title), ReadingListSort(key: .title, ascending: true))
        XCTAssertNil(sort.selecting(.title).seed)
        XCTAssertEqual(ReadingListSort(key: .title, ascending: true).selecting(.title), ReadingListSort(key: .title, ascending: true))
    }

    // MARK: What a profile may see

    func testHiddenAndBlurredSeries() {
        var (s, me, server, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        for (i, one) in series.enumerated() { s.setSeries(one, inReadingList: list, true, profile: me, now: at(Double(i))) }
        s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Romance"])))
        let gates = [server: SeriesGate(hidden: ["1"], blurred: ["2"])]

        // The list page shows Blurred series (drawn blurred), never Hidden ones.
        XCTAssertEqual(Set(s.visibleReadingListEntries(list, profile: me, gates: gates).map(\.series.ref.seriesID)), ["2", "3", "4"])
        // Covers and Home leave Blurred ones out too.
        XCTAssertEqual(Set(s.visibleReadingListEntries(list, profile: me, gates: gates, upTo: .visible).map(\.series.ref.seriesID)),
                       ["3", "4"])
        XCTAssertTrue(s.visibleReadingListEntries(list, profile: me, gates: [:]).isEmpty, "fails closed until gates load")
        // Hidden series stay saved and come back when the level changes.
        XCTAssertEqual(s.readingList(list, profile: me)?.items.count, 4)
        s.setContentRules(.none)
        XCTAssertEqual(s.visibleReadingListEntries(list, profile: me, gates: [:]).count, 4)
    }

    func testListsBelongToOneProfile() {
        var (s, me, _, series) = fixture()
        let kid = s.addProfile(name: "Kid").id
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        s.setSeries(series[0], inReadingList: list, true, profile: me, now: t0)
        XCTAssertEqual(s.readingLists(profile: kid), [])
        XCTAssertNotNil(s.createReadingList(named: "Mine", profile: kid), "another profile may reuse a name")
    }

    func testRemovingAServerTakesItsSeriesOutOfLists() {
        var (s, me, server, series) = fixture()
        let second = ServerConfig(kind: .suwayomi, name: "Shelf", baseURL: SyncFixtures.suwayomiURL)
        s.addServer(second)
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        s.setSeries(series[0], inReadingList: list, true, profile: me, now: t0)
        s.setSeries(SyncFixtures.series(second.id, "9", "Lantern Road"), inReadingList: list, true, profile: me, now: at(1))
        s.removeServer(server)
        XCTAssertEqual(s.readingListEntries(list, profile: me).map(\.series.title), ["Lantern Road"])
        XCTAssertEqual(s.profileData[me.uuidString]?.readingLists?.series.count, 1)
        s.removeServer(second.id)
        XCTAssertEqual(s.readingLists(profile: me).map(\.name), ["Mine"], "the list itself stays")
    }

    // MARK: Saving, sync and backup

    func testSavedStateRoundTrips() throws {
        var (s, me, _, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        s.setSeries(series[1], inReadingList: list, true, profile: me, now: at(1))
        s.shuffleReadingList(list, profile: me, seed: UInt64.max - 3, now: at(2))
        s.setReadingListDefaultSort(ReadingListSort(key: .unread, ascending: false), profile: me)
        let decoded = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(decoded, s)
        XCTAssertEqual(decoded.readingList(list, profile: me)?.sort?.seed, UInt64.max - 3)
    }

    func testAListWithABadItemKeepsTheRest() throws {
        let json = """
        {"lists":[{"id":"9C4E7A10-0000-4B6D-8E2F-0000000000E1","name":"Mine","order":0,
                   "items":[{"ref":{"serverID":"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A","seriesID":"12"}},{"ref":"junk"}],
                   "sort":{"key":"fromANewerBuild","ascending":true}},
                  {"name":"no id"}],
         "series":{"x":"junk"}}
        """
        let lists = try JSONDecoder().decode(ReadingLists.self, from: Data(json.utf8))
        XCTAssertEqual(lists.lists.map(\.name), ["Mine"])
        XCTAssertEqual(lists.lists[0].items.count, 1)
        XCTAssertEqual(lists.lists[0].items[0].addedAt, .distantPast)
        XCTAssertEqual(lists.lists[0].sort, ReadingListSort(key: .dateAdded, ascending: true))
        XCTAssertTrue(lists.series.isEmpty)
    }

    func testListsSyncToAnotherDevice() {
        var (source, me, _, series) = fixture()
        let a = source.createReadingList(named: "A", profile: me, now: t0)!.id
        let b = source.createReadingList(named: "B", profile: me, now: at(1))!.id
        let c = source.createReadingList(named: "C", profile: me, now: at(2))!.id
        source.setSeries(series[1], inReadingList: a, true, profile: me, now: at(3))
        source.setSeries(series[0], inReadingList: a, true, profile: me, now: at(4))
        source.setSeries(series[1], inReadingList: c, true, profile: me, now: at(5))
        source.shuffleReadingList(a, profile: me, seed: 3, now: at(6))
        source.setReadingListDefaultSort(ReadingListSort(key: .title, ascending: true), profile: me)
        source.setReadingListDefaultSkipsFinished(false, profile: me)
        source.setReadingListSkipsFinished(true, list: c, profile: me, now: at(7))
        source.setReadingListDefaultMoveOnAfter(4, profile: me)
        source.setReadingListMoveOnAfter(1, list: b, profile: me, now: at(8))

        func records(_ state: AppState) -> [SyncRecord] {
            SyncMapper.payloads(from: state).map { key, item in
                SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: at(10), deviceID: "t")
            }
        }
        // Lists arrive in any order and still land in theirs.
        for order in [records(source).sorted { $0.key < $1.key }, records(source).sorted { $0.key > $1.key }] {
            var target = AppState.initial()
            target.profiles = source.profiles
            target.activeProfileID = source.activeProfileID
            SyncMapper.apply(SyncPatch(records: order), to: &target)
            XCTAssertEqual(target.profileData[me.uuidString]?.readingLists, source.profileData[me.uuidString]?.readingLists)
            XCTAssertEqual(target.readingListEntries(a, profile: me).map(\.series.title), ["Paper Comet", "Star Harbor"])
        }

        // A list deleted elsewhere goes, with titles nothing else uses.
        var target = source
        let gone = SyncRecord(key: SyncRecord.key(.readingList, "\(me.uuidString)/\(a.uuidString)"), kind: .readingList,
                              payload: nil, modifiedAt: at(20), deviceID: "t")
        SyncMapper.apply(SyncPatch(records: [gone]), to: &target)
        XCTAssertEqual(target.readingLists(profile: me).map(\.name), ["B", "C"])
        // Places aren't renumbered by sync, so this device sends nothing back.
        XCTAssertEqual(target.readingLists(profile: me).map(\.order), [1, 2])
        // The next list made here goes last and tidies the numbers.
        target.createReadingList(named: "D", profile: me, now: at(30))
        XCTAssertEqual(target.readingLists(profile: me).map(\.name), ["B", "C", "D"])
        XCTAssertEqual(target.readingLists(profile: me).map(\.order), [0, 1, 2])
        XCTAssertEqual(target.profileData[me.uuidString]?.readingLists?.series.keys.sorted(), [series[1].ref.storageKey])
        XCTAssertNotNil(target.readingList(b, profile: me))
    }

    func testBackupRestoresListsAndDeletesNothing() throws {
        var (source, me, _, series) = fixture()
        let list = source.createReadingList(named: "Mine", profile: me, now: t0)!.id
        source.setSeries(series[1], inReadingList: list, true, profile: me, now: at(1))
        source.shuffleReadingList(list, profile: me, seed: UInt64.max - 3, now: at(2))
        let backup = try MangaBackup.parse(MangaBackup.export(state: source, now: at(100)))

        var local = source
        local.deleteReadingList(list, profile: me)
        let mine = local.createReadingList(named: "Local Only", profile: me, now: at(50))!.id
        let effects = SyncMapper.apply(MangaBackup.restorePatch(state: local, backup: backup), to: &local)
        XCTAssertEqual(MangaBackup.summary(effects), "1 list")
        XCTAssertEqual(Set(local.readingLists(profile: me).map(\.name)), ["Mine", "Local Only"])
        XCTAssertNotNil(local.readingList(mine, profile: me))
        XCTAssertEqual(local.readingList(list, profile: me)?.sort, .shuffled(seed: UInt64.max - 3))
        XCTAssertEqual(local.readingListEntries(list, profile: me).map(\.series.title), ["Paper Comet"])
    }

    func testServerRemapCarriesLists() {
        var (s, me, server, series) = fixture()
        let list = s.createReadingList(named: "Mine", profile: me, now: t0)!.id
        s.setSeries(series[1], inReadingList: list, true, profile: me, now: at(1))
        let replacement = UUID()
        var remap = SyncRemap()
        remap.servers[server] = replacement
        remap.apply(to: &s)
        let entry = s.readingListEntries(list, profile: me).first
        XCTAssertEqual(entry?.series.ref, SeriesRef(serverID: replacement, seriesID: "2"))
        XCTAssertEqual(entry?.series.title, "Paper Comet")
    }

    func testDeletingTheOpenListGoesToTheNextOne() {
        let (a, b, c) = (UUID(), UUID(), UUID())
        XCTAssertEqual(ReadingList.next(after: b, of: [a, b, c], left: [a, c]), c)
        XCTAssertEqual(ReadingList.next(after: c, of: [a, b, c], left: [a, b]), b)
        XCTAssertEqual(ReadingList.next(after: a, of: [a, b, c], left: [c]), c)
        XCTAssertNil(ReadingList.next(after: a, of: [a], left: []))
    }
}
