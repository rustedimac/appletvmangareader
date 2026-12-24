import XCTest
@testable import MangaCore

/// Libraries and categories set to Not Tracked in Content & PIN
/// (`ContentRules.untrackedCategories`, TESTING_GUIDE CNT-20): their series
/// keep no History and stay out of Continue Reading (the profile's own and
/// the server's), and the choice saves, merges and drops with its server.
final class UntrackedCategoryTests: XCTestCase {
    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
    private var state = AppState.initial()
    private var me: UUID { state.activeProfile!.id }

    override func setUp() {
        state = AppState.initial()
        state.servers.append(server)
    }

    /// A series in library `library` (Kavita: `libraryID`).
    private func series(_ id: String, library: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil,
                      libraryID: library)
    }

    private func untrack(_ library: String) {
        var rules = state.rules
        rules.setUntracked(true, category: library, server: server.id)
        state.setContentRules(rules)
    }

    private func read(_ s: SeriesSummary, at seconds: TimeInterval) {
        state.recordProgress(s.ref, chapterID: "c1", page: 3, completed: false, profile: me,
                             now: Date(timeIntervalSince1970: seconds), series: s)
    }

    func testSeriesInAnUntrackedLibraryIsUntracked() {
        untrack("2")
        XCTAssertTrue(state.isUntracked(series("1", library: "2")))
        XCTAssertFalse(state.isUntracked(series("1", library: "3")))
        var unknown = series("1", library: "2")
        unknown.libraryID = nil
        XCTAssertFalse(state.isUntracked(unknown), "a series whose library isn't known is tracked")
        var other = series("1", library: "2")
        other.ref = SeriesRef(serverID: UUID(), seriesID: "1")
        XCTAssertFalse(state.isUntracked(other), "the choice is per server")
        // Suwayomi: a manga in several categories, one of them untracked.
        var manga = series("5", library: "x")
        manga.libraryID = nil
        manga.categoryIDs = ["3", "2"]
        XCTAssertTrue(state.isUntracked(manga))
    }

    func testUntrackedSeriesKeepNoHistoryButKeepThePage() {
        read(series("1", library: "2"), at: 100)
        read(series("2", library: "3"), at: 200)
        untrack("2")
        XCTAssertEqual(state.history(profile: me, gates: [:]).map(\.series.ref.seriesID), ["2"])
        XCTAssertEqual(state.progress(series("1", library: "2").ref, profile: me)?.page, 3,
                       "the page is kept so the series opens where it was left")
        var rules = state.rules
        rules.setUntracked(false, category: "2", server: server.id)
        state.setContentRules(rules)
        XCTAssertEqual(state.history(profile: me, gates: [:]).map(\.series.ref.seriesID), ["2", "1"])
    }

    func testUntrackedSeriesStayOutOfTheLocalContinueReading() {
        read(series("1", library: "2"), at: 100)
        read(series("2", library: "3"), at: 200)
        untrack("2")
        XCTAssertEqual(state.localContinueReading(server: server.id, profile: me).map(\.ref.seriesID), ["2"])
    }

    /// Hide Activity (the series page's "…" menu) does the same for one
    /// series: gone from every Home row of what was read and from the Top
    /// Shelf, the place kept, and back when it's turned off.
    func testHideActivityTakesOneSeriesOffHomesReadingRows() {
        let hidden = series("1", library: "2"), other = series("2", library: "2")
        read(hidden, at: 100)
        read(other, at: 200)
        for s in [hidden, other] { state.noteRecentSeries(s, profile: me) }
        state.setHidesActivity(true, of: hidden.ref, profile: me)
        XCTAssertEqual(state.filterContinueReading([hidden, other], profile: me).map(\.ref.seriesID), ["2"])
        XCTAssertEqual(state.pickUpAgain(profile: me, gates: [:]).map(\.ref.seriesID), ["2"])
        XCTAssertEqual(TopShelfSnapshot.make(from: state, hidden: [server.id: []]).sections.flatMap(\.items).map(\.title), ["Series 2"])
        XCTAssertEqual(state.progress(hidden.ref, profile: me)?.page, 3, "the place is kept")
        state.setHidesActivity(false, of: hidden.ref, profile: me)
        XCTAssertEqual(state.filterContinueReading([hidden, other], profile: me).count, 2)
        XCTAssertEqual(state.pickUpAgain(profile: me, gates: [:]).count, 2)
    }

    func testUntrackedSeriesStayOutOfTheServersContinueReading() async {
        let feed = [series("1", library: "2"), series("2", library: "3"), series("3", library: "2")]
        let stub = FeedServer(config: server, continueReading: feed, newlyAdded: feed)
        let section = await HomeLoader.load(HomeSource(server: stub, untrackedCategoryIDs: ["2"]), limit: 10)
        XCTAssertEqual(section.rows.first { $0.feed == .continueReading }?.series.map(\.ref.seriesID), ["2"])
        XCTAssertEqual(section.rows.first { $0.feed == .newlyAdded }?.series.count, 3, "other rows keep them")

        let grid = await HomeRowGrid.load(.continueReading, from: [HomeSource(server: stub, untrackedCategoryIDs: ["2"])])
        XCTAssertEqual(grid.first??.map(\.ref.seriesID), ["2"])
    }

    /// One switch for the whole server: every series there, a known
    /// library or not, and nothing on another server. The libraries' own
    /// switches come back as they were.
    func testAWholeServerCanBeUntracked() async throws {
        untrack("2")
        var rules = state.rules
        rules.setServerUntracked(true, server: server.id)
        state.setContentRules(rules)
        XCTAssertTrue(state.isUntracked(series("1", library: "3")))
        let unknown = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: "9"), title: "Loose", coverURL: nil)
        XCTAssertTrue(state.isUntracked(unknown))
        let other = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "Other", coverURL: nil, libraryID: "2")
        XCTAssertFalse(state.isUntracked(other))

        let feed = [series("1", library: "3"), unknown]
        let stub = FeedServer(config: server, continueReading: feed, newlyAdded: feed)
        let source = HomeSource(server: stub, untrackedCategoryIDs: state.rules.untrackedCategoryIDs(server: server.id))
        let section = await HomeLoader.load(source, limit: 10)
        XCTAssertEqual(section.rows.first { $0.feed == .continueReading }?.series ?? [], [])

        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: JSONEncoder().encode(state.rules)), state.rules)
        rules.setServerUntracked(false, server: server.id)
        XCTAssertFalse(rules.isServerUntracked(server.id))
        XCTAssertTrue(ContentRules.isUntracked(memberOf: ["2"], in: rules.untrackedCategoryIDs(server: server.id)), "the library's own switch is kept")
        XCTAssertFalse(ContentRules.isUntracked(memberOf: ["3"], in: rules.untrackedCategoryIDs(server: server.id)))
    }

    func testRulesSaveMergeAndDropWithTheServer() throws {
        var rules = ContentRules()
        rules.setUntracked(true, category: "2", server: server.id)
        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: JSONEncoder().encode(rules)), rules)
        XCTAssertTrue(rules.isUntracked(category: "2", server: server.id))
        XCTAssertFalse(rules.isActive, "Not Tracked hides and blurs nothing")

        // Saved before Not Tracked existed: everything is tracked.
        let old = #"{"filter":{"hiddenGenres":[],"hiddenTags":[],"hideUnrated":false}}"#
        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: Data(old.utf8)).untrackedCategories, [:])

        let other = ContentRules(untrackedCategories: ["t": ["9"], server.id.uuidString: ["4"]])
        XCTAssertEqual(ContentRules.strictest([rules, other]).untrackedCategories,
                       [server.id.uuidString: ["2", "4"], "t": ["9"]])

        rules.setUntracked(false, category: "2", server: server.id)
        XCTAssertEqual(rules.untrackedCategories, [:], "an empty set isn't stored")
        rules.setUntracked(true, category: "2", server: server.id)
        rules.removeServer(server.id)
        XCTAssertEqual(rules.untrackedCategories, [:])
    }
}

/// A server with fixed Home feeds.
private struct FeedServer: MangaServer {
    var config: ServerConfig
    var continueReading: [SeriesSummary]
    var newlyAdded: [SeriesSummary]
    func validate() async throws -> String { "ok" }
    func categories() async throws -> [MangaCategory] { [] }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        Paged(items: [], hasMore: false)
    }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        switch feed {
        case .continueReading: Array(continueReading.prefix(limit))
        case .newlyAdded: Array(newlyAdded.prefix(limit))
        default: []
        }
    }
    func search(_ query: String) async throws -> [SeriesSummary] { [] }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { throw MangaError.notFound }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] { [] }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
}
