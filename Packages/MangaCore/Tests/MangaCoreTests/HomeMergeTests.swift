import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Merged Home rows (`HomeMerge`), the Home server options in
/// `HomeLayout`, and where a series lives on its server (`SeriesPlacement`).
/// Titles are made up.
final class HomeMergeTests: XCTestCase {
    let a = UUID(), b = UUID(), c = UUID()

    private func s(_ server: UUID, _ id: String, _ date: TimeInterval? = nil) -> SeriesSummary {
        var series = SeriesSummary(ref: SeriesRef(serverID: server, seriesID: id), title: "Tide \(id)", coverURL: nil)
        series.feedDate = date.map { Date(timeIntervalSince1970: $0) }
        return series
    }

    private func ids(_ list: [SeriesSummary]) -> [String] { list.map(\.ref.seriesID) }

    // MARK: HomeMerge

    /// A server whose clock runs behind (Kavita read as UTC, five hours
    /// back) still interleaves by when this profile actually read.
    func testContinueReadingCountsThisProfilesOwnReads() {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "https://k.invalid")!),
                                         seriesCount: 1)
        let behind = HomeSource(server: server, localReadDates: ["a2": Date(timeIntervalSince1970: 900)])
        let mine = behind.tracked([s(a, "a1", 500), s(a, "a2", 300)], in: .continueReading)
        XCTAssertEqual(ids(mine), ["a2", "a1"], "read here last, so first on its server too")
        XCTAssertEqual(ids(HomeMerge.merge([mine, [s(b, "b1", 600)]])), ["a2", "b1", "a1"])
        XCTAssertEqual(ids(behind.tracked([s(a, "a1", 500), s(a, "a2", 300)], in: .newlyAdded)), ["a1", "a2"],
                       "only Continue Reading")
    }

    func testLocalContinueReadingIsDatedByTheRead() {
        var state = AppState.initial()
        let profile = state.profiles[0].id
        let ref = SeriesRef(serverID: a, seriesID: "x")
        state.recordProgress(ref, chapterID: "c1", page: 2, completed: false, profile: profile,
                             now: Date(timeIntervalSince1970: 700),
                             series: SeriesSummary(ref: ref, title: "Tide x", coverURL: nil))
        XCTAssertEqual(state.localContinueReading(server: a, profile: profile).first?.feedDate, Date(timeIntervalSince1970: 700))
        XCTAssertEqual(state.localReadDates(server: a, profile: profile), ["x": Date(timeIntervalSince1970: 700)])
    }

    func testMergeOrdersByDateAcrossServers() {
        let merged = HomeMerge.merge([
            [s(a, "a1", 500), s(a, "a2", 300), s(a, "a3", 100)],
            [s(b, "b1", 400), s(b, "b2", 200)],
        ])
        XCTAssertEqual(ids(merged), ["a1", "b1", "a2", "b2", "a3"])
    }

    func testMergeWithoutDatesInterleavesByRankAndKeepsEachServersOrder() {
        let merged = HomeMerge.merge([
            [s(a, "a1"), s(a, "a2"), s(a, "a3")],
            [s(b, "b1")],
            [s(c, "c1"), s(c, "c2")],
        ])
        XCTAssertEqual(ids(merged), ["a1", "b1", "c1", "a2", "c2", "a3"])
    }

    func testMergeNeverReordersOneServersList() {
        // A server whose own order disagrees with its dates keeps its order.
        let merged = HomeMerge.merge([
            [s(a, "a1", 100), s(a, "a2", 900)],
            [s(b, "b1", 500)],
        ])
        XCTAssertEqual(ids(merged), ["b1", "a1", "a2"])
    }

    func testMergeMixedDatesFallsBackToRank() {
        // Free Library has no dates for some rows: rank decides against it.
        let merged = HomeMerge.merge([
            [s(a, "a1", 100), s(a, "a2", 50)],
            [s(b, "b1"), s(b, "b2")],
        ])
        XCTAssertEqual(ids(merged), ["a1", "b1", "a2", "b2"])
    }

    func testMergeDropsRepeatsAndHonoursLimit() {
        let merged = HomeMerge.merge([[s(a, "1", 3), s(a, "1", 2)], [s(b, "1", 1)]], limit: 5)
        XCTAssertEqual(merged.map(\.ref), [s(a, "1").ref, s(b, "1").ref], "same id on two servers are two series")
        XCTAssertEqual(HomeMerge.merge([[s(a, "1"), s(a, "2")], [s(b, "3")]], limit: 2).count, 2)
        XCTAssertEqual(HomeMerge.merge([]), [])
        XCTAssertEqual(HomeMerge.merge([[], []]), [])
    }

    // MARK: HomeLoader

    func testLoaderHandsOverFastServersFirst() async {
        let slow = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Slow", baseURL: URL(string: "https://slow.invalid")!),
                                       seriesCount: 5, latency: .milliseconds(400))
        let fast = SampleLibraryServer(config: ServerConfig(kind: .suwayomi, name: "Fast", baseURL: URL(string: "https://fast.invalid")!),
                                       seriesCount: 5, latency: .milliseconds(10))
        var order: [Int] = []
        for await (index, section) in HomeLoader.each([HomeSource(server: slow), HomeSource(server: fast)]) {
            order.append(index)
            XCTAssertFalse(section.rows.isEmpty)
        }
        XCTAssertEqual(order, [1, 0], "the fast server's rows arrive without waiting for the slow one")
        let all = await HomeLoader.load([HomeSource(server: slow), HomeSource(server: fast)])
        XCTAssertEqual(all.map(\.server.name), ["Slow", "Fast"], "load keeps server order")
    }

    // MARK: HomeRowGrid (See All)

    func testSeeAllLoadsMoreThanTheHomeRowPerServer() async throws {
        let one = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "One", baseURL: URL(string: "https://one.invalid")!),
                                      seriesCount: 60, latency: .zero)
        let two = SampleLibraryServer(config: ServerConfig(kind: .suwayomi, name: "Two", baseURL: URL(string: "https://two.invalid")!),
                                      seriesCount: 8, latency: .zero)
        let lists = await HomeRowGrid.load(.recentlyUpdated, from: [HomeSource(server: one), HomeSource(server: two)], limit: 50)
        XCTAssertEqual(lists.count, 2)
        XCTAssertEqual(lists[0]?.count, 50, "past Home's 20")
        XCTAssertEqual(lists[1]?.count, 8)
        XCTAssertTrue(lists[0]?.allSatisfy { $0.ref.serverID == one.config.id } ?? false, "kept in server order")
    }

    func testSeeAllUsesLocalContinueReadingWhenNotSynced() async {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "One", baseURL: URL(string: "https://one.invalid")!),
                                         seriesCount: 5, latency: .zero)
        let local = [s(server.config.id, "7"), s(server.config.id, "8")]
        let lists = await HomeRowGrid.load(.continueReading,
                                           from: [HomeSource(server: server, includeContinueReading: false,
                                                             localContinueReading: local)])
        XCTAssertEqual(lists.first??.map(\.ref.seriesID), ["7", "8"])
    }

    func testSeeAllGivesUpOnASlowServer() async {
        let slow = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Slow", baseURL: URL(string: "https://slow.invalid")!),
                                       seriesCount: 5, latency: .seconds(5))
        let lists = await HomeRowGrid.load(.recentlyUpdated, from: [HomeSource(server: slow)], timeout: .milliseconds(50))
        XCTAssertEqual(lists.count, 1)
        XCTAssertNil(lists[0], "nil, so the grid keeps the Home row")
    }

    func testSeeAllStartsWithTheHomeRowAndShowsEachSeriesOnce() {
        let home = [[s(a, "3"), s(a, "1")], [s(b, "9")]]
        let loaded: [[SeriesSummary]?] = [[s(a, "1"), s(a, "2"), s(a, "3"), s(a, "4")], nil]
        let combined = HomeRowGrid.combine(loaded: loaded, home: home)
        XCTAssertEqual(ids(combined[0]), ["3", "1", "2", "4"], "Home's order first, then the rest")
        XCTAssertEqual(ids(combined[1]), ["9"], "a failed server keeps its Home row")
        XCTAssertEqual(HomeRowGrid.combine(loaded: [[s(c, "5")]], home: []).map(ids), [["5"]])
    }

    // MARK: HomeLayout

    func testServerOptionsDefaultToMergedAndUnderTitle() throws {
        let layout = HomeLayout()
        XCTAssertEqual(layout.serverRows, .merged)
        XCTAssertEqual(layout.serverLabel, .underTitle)
        XCTAssertTrue(layout.isDefault)
        // A layout saved before the options existed decodes to the defaults.
        let old = try JSONDecoder().decode(HomeLayout.self, from: Data(#"{"order":["newlyAdded"],"hidden":["caughtUp"]}"#.utf8))
        XCTAssertEqual(old.serverRows, .merged)
        XCTAssertEqual(old.serverLabel, .underTitle)
        XCTAssertEqual(old.order, [.newlyAdded])
        XCTAssertTrue(old.isHidden(.caughtUp))
        // Unknown values from a newer version don't break the layout.
        let newer = try JSONDecoder().decode(HomeLayout.self, from: Data(#"{"serverRows":"grid","serverLabel":"hover"}"#.utf8))
        XCTAssertEqual(newer.serverRows, .merged)
        XCTAssertEqual(newer.serverLabel, .underTitle)
    }

    /// "On Cover" was removed (John, 2026-12-08): a saved one reads as
    /// Under Title, which isn't written, and nothing else changes.
    func testRemovedOnCoverServerLabelReadsAsUnderTitle() throws {
        let json = #"{"order":["newlyAdded"],"hidden":[],"serverRows":"perServer","serverLabel":"onCover"}"#
        let layout = try JSONDecoder().decode(HomeLayout.self, from: Data(json.utf8))
        XCTAssertEqual(layout.serverLabel, .underTitle)
        XCTAssertEqual(layout.serverRows, .perServer)
        XCTAssertEqual(layout.order, [.newlyAdded])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(layout), as: UTF8.self).contains("serverLabel"))
        XCTAssertEqual(PosterServerLabel.allCases.map(\.title), ["Under Title", "Off"])
    }

    /// Row per Server splits Recently Updated and Newly Added, never
    /// Continue Reading (John, 2026-12-08).
    func testContinueReadingStaysOneRowWithRowPerServer() {
        var layout = HomeLayout()
        XCTAssertTrue(HomeRowKind.allCases.allSatisfy(layout.mergesServers))
        layout.serverRows = .perServer
        XCTAssertTrue(layout.mergesServers(.continueReading))
        XCTAssertFalse(layout.mergesServers(.recentlyUpdated))
        XCTAssertFalse(layout.mergesServers(.newlyAdded))
    }

    /// See All's grid/list switch: Grid by default and not written, List
    /// saved, kept by Reset Home Rows, and an unknown value reads as Grid.
    func testSeeAllLayoutDefaultsToGridAndRoundTrips() throws {
        var layout = HomeLayout()
        XCTAssertEqual(layout.seeAllLayout, .grid)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(layout), as: UTF8.self).contains("seeAllLayout"))
        layout.seeAllLayout = .list
        XCTAssertFalse(layout.isDefault)
        XCTAssertTrue(layout.rowsAreDefault)
        XCTAssertEqual(try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout)), layout)
        layout.setHidden(.favorites, true)
        layout.resetRows()
        XCTAssertEqual(layout.seeAllLayout, .list, "Reset Home Rows keeps the See All layout")
        let future = try JSONDecoder().decode(HomeLayout.self, from: Data(#"{"seeAllLayout":"carousel"}"#.utf8))
        XCTAssertEqual(future.seeAllLayout, .grid)
    }

    /// A profile that picked List as its poster size before 2026-12-08
    /// gets Normal posters and See All as a list; its libraries' own
    /// layouts stay, and the move is saved, so it happens once.
    func testSavedListPosterSizeMovesToSeeAll() throws {
        let json = #"{"posterLayout":"list","libraries":{"A|1":{"display":"list"}}}"#
        let prefs = try JSONDecoder().decode(BrowsePreferences.self, from: Data(json.utf8))
        XCTAssertEqual(prefs.gridDensity, .standard)
        XCTAssertEqual(prefs.home.seeAllLayout, .list)
        XCTAssertEqual(prefs.libraries["A|1"]?.display, .list, "a library's own List stays")
        let saved = String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self)
        XCTAssertFalse(saved.contains("posterLayout"), saved)
        XCTAssertEqual(try JSONDecoder().decode(BrowsePreferences.self, from: Data(saved.utf8)), prefs)
        // The old Small size ("compact") was a List too.
        let compact = try JSONDecoder().decode(BrowsePreferences.self, from: Data(#"{"posterLayout":"compact"}"#.utf8))
        XCTAssertEqual(compact.gridDensity, .standard)
        XCTAssertEqual(compact.home.seeAllLayout, .list)
        // Large stays Large, and See All stays a grid.
        let large = try JSONDecoder().decode(BrowsePreferences.self, from: Data(#"{"posterLayout":"large"}"#.utf8))
        XCTAssertEqual(large.gridDensity, .large)
        XCTAssertEqual(large.home.seeAllLayout, .grid)
        XCTAssertEqual(GridDensity.posterSizes.map(\.sizeTitle), ["Normal", "Large"])
    }

    func testServerOptionsRoundTripAndSurviveRowReset() throws {
        var layout = HomeLayout()
        layout.serverRows = .perServer
        layout.serverLabel = .off
        layout.move(.newlyAdded, by: -3)
        XCTAssertFalse(layout.isDefault)
        let decoded = try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(decoded, layout)

        layout.resetRows()
        XCTAssertTrue(layout.rowsAreDefault)
        XCTAssertEqual(layout.serverRows, .perServer, "Reset Home Rows keeps the server options")
        XCTAssertEqual(layout.serverLabel, .off)
        XCTAssertFalse(layout.isDefault)

        // Default options aren't written, so older builds read the same JSON.
        let json = String(decoding: try JSONEncoder().encode(HomeLayout()), as: UTF8.self)
        XCTAssertFalse(json.contains("serverRows"))
        XCTAssertFalse(json.contains("serverLabel"))
    }

    func testServerOptionsArePerProfileAndSynced() throws {
        var state = AppState.initial()
        let first = try XCTUnwrap(state.activeProfile?.id)
        let second = state.addProfile(name: "Guest")
        state.updateBrowse(profile: first) { $0.home.serverRows = .perServer }
        XCTAssertEqual(state.browse(profile: first).home.serverRows, .perServer)
        XCTAssertEqual(state.browse(profile: second.id).home.serverRows, .merged)

        // The browse sync domain carries the Home server options.
        let records = SyncMapper.payloads(from: state).map { key, item in
            SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: Date(), deviceID: "t")
        }
        var restored = AppState()
        SyncMapper.apply(SyncPatch(records: records), to: &restored)
        XCTAssertEqual(restored.browse(profile: first).home.serverRows, .perServer)
    }

    // MARK: SeriesPlacement

    func testPlacementResolvesIdsInServerOrder() {
        let categories = [MangaCategory(id: "9", name: "Webtoon", order: 2), MangaCategory(id: "0", name: "Default", order: 0),
                          MangaCategory(id: "4", name: "Reading", order: 1)]
        XCTAssertEqual(SeriesPlacement.resolve(ids: ["9", "4"], in: categories)?.categories, ["Reading", "Webtoon"])
        XCTAssertNil(SeriesPlacement.resolve(ids: ["77"], in: categories))
        XCTAssertNil(SeriesPlacement.resolve(ids: [], in: categories))
    }

    func testPlacementLine() {
        XCTAssertEqual(SeriesPlacement.line(server: "kavita.test", placement: SeriesPlacement(categories: ["Manga"])),
                       "kavita.test · Manga")
        XCTAssertEqual(SeriesPlacement.line(server: "suwayomi.test",
                                            placement: SeriesPlacement(categories: ["Reading", "Webtoon", "Reading", " "],
                                                                       source: "Example Source")),
                       "suwayomi.test · Reading, Webtoon · from Example Source")
        XCTAssertEqual(SeriesPlacement.line(server: "opds.test", placement: nil), "opds.test")
        XCTAssertNil(SeriesPlacement.line(server: nil, placement: SeriesPlacement(categories: [])))
    }

    func testPlacementFallsBackToTheServersCategories() async {
        let config = ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!)
        let server = SampleLibraryServer(config: config, seriesCount: 6, latency: .zero)
        let detail = try? await server.seriesDetail("3")
        let summary = SeriesSummary(ref: SeriesRef(serverID: config.id, seriesID: "3"), title: "x", coverURL: nil)
        let placement = await server.placement(for: summary, detail: detail)
        XCTAssertEqual(placement?.categories, ["All Series", "Every Third"], "a series in two libraries lists both")
        var known = detail
        known?.placement = SeriesPlacement(categories: ["From Detail"])
        let fromDetail = await server.placement(for: summary, detail: known)
        XCTAssertEqual(fromDetail?.categories, ["From Detail"])
    }
}
