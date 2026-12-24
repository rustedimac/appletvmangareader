import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Smart lists with Only Favorites off (`SmartListLibrary`), against the
/// demo server's 90 series.
final class SmartListLibraryTests: XCTestCase {
    private typealias Demo = SampleLibraryServer
    private let byTitle = ReadingListSort(key: .title, ascending: true)

    private func demo(_ kind: ServerKind = .kavita, _ name: String = "Attic") -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: kind, name: name, baseURL: URL(string: "https://demo.invalid")!),
                            latency: .zero)
    }

    private func run(_ rules: SmartListRules, on servers: [MangaServer], sort: ReadingListSort? = nil,
                     previous: SmartListMatches? = nil, local: SmartListLibrary.Local = .init()) async -> SmartListMatches {
        await SmartListLibrary.run(rules, sort: sort ?? byTitle,
                                   on: servers.map { .init(server: $0, key: $0.config.id.uuidString) },
                                   key: "k", previous: previous, local: local)
    }

    private func ids(_ matches: SmartListMatches) -> Set<Int> { Set(matches.series.compactMap { Int($0.ref.seriesID) }) }

    private func library(_ rules: [SmartListRule], match: SmartListRules.Match = .all, limit: Int = 200) -> SmartListRules {
        SmartListRules(match: match, rules: rules, limit: limit, onlyFavorites: false)
    }

    func testAllAndAnyRulesOverTheWholeLibrary() async {
        let mystery = SmartListRule(field: .genre, values: ["mystery"])
        let noHorror = SmartListRule(field: .genre, comparison: .isNone, values: ["Horror"])
        let hiatus = SmartListRule(field: .status, values: ["Hiatus"])
        let japanese = SmartListRule(field: .language, values: ["Japanese"])
        let all = await run(library([mystery, noHorror, japanese]), on: [demo()])
        XCTAssertEqual(ids(all), Set((1...90).filter { $0 % 3 == 2 && $0 % 5 != 0 && $0 % 4 == 0 }))
        XCTAssertEqual(all.total, all.series.count)
        XCTAssertFalse(all.isEstimate)

        let any = await run(library([hiatus, japanese], match: .any), on: [demo()])
        XCTAssertEqual(ids(any), Set((1...90).filter { Demo.status(for: $0) == .hiatus || $0 % 4 == 0 }))

        // Only "is not": the rest of the library.
        let rest = await run(library([noHorror]), on: [demo()])
        XCTAssertEqual(ids(rest), Set((1...90).filter { $0 % 5 != 0 }))

        // A name no server has matches nothing, not everything.
        let none = await run(library([SmartListRule(field: .language, values: ["Welsh"])]), on: [demo()])
        XCTAssertEqual(none.total, 0)
        let unfinished = await run(library([SmartListRule(field: .genre)]), on: [demo()])
        XCTAssertEqual(unfinished.total, 0)
    }

    func testTheLimitCutsAfterTheSort() async {
        let rules = library([SmartListRule(field: .author, values: ["demo author"])], limit: 10)
        let found = await run(rules, on: [demo(), demo(.suwayomi, "Cellar")])
        XCTAssertEqual(found.total, 180)
        XCTAssertEqual(found.series.count, 10)
        let titles = AlphabetIndex.sortedByTitle(Array(1...90)) { Demo.title(for: $0) }.prefix(5)
        XCTAssertEqual(ids(found), Set(titles), "the first by title, from both servers")
        XCTAssertEqual(SmartListMatches.label(total: 180, limit: 10), "10 of 180 series")
        XCTAssertEqual(SmartListMatches.label(total: 43, limit: 100, isEstimate: true), "About 43 series")
    }

    func testServersThatCantAnswerAreNamedNotErrors() async {
        let kavita = demo(), suwayomi = demo(.suwayomi, "Cellar"), down = demo(.kavita, "Shed")
        down.isUnreachable = true
        var kept = Demo(config: down.config).summary(4)
        kept.title = "Kept from last time"
        let rules = library([SmartListRule(field: .language, values: ["Japanese"])])
        let found = await run(rules, on: [kavita, suwayomi, down], previous: SmartListMatches(key: "k", series: [kept], total: 1))
        XCTAssertEqual(found.leftOutLine(servers: [kavita.config, suwayomi.config, down.config]),
                       "Not included: Cellar (can't filter by Language), Shed (didn't answer).")
        XCTAssertEqual(Set(found.series.map(\.ref.serverID)), [kavita.config.id, down.config.id])
        XCTAssertTrue(found.isEstimate)

        let rating = await run(library([SmartListRule(field: .rating, number: 4)]), on: [kavita])
        XCTAssertEqual(rating.leftOut, [kavita.config.id: "can't filter by Rating"])
    }

    func testUnreadChaptersAreFetchedAndUnknownOnesMakeItAnEstimate() async {
        // Lists pages, like Kavita: chapter counts are asked for.
        let server = PagesOnlyServer(base: demo(), count: 200)
        let two = library([SmartListRule(field: .unread, comparison: .atLeast, number: 2)], limit: 500)
        var saved: [SeriesRef: SeriesCount] = [:]
        let first = await run(two, on: [server], local: .init(saveCounts: { saved = $0 }))
        XCTAssertEqual(first.total, OperatorSearch.countLimit)
        XCTAssertTrue(first.isEstimate)
        let second = await run(two, on: [server], local: .init(counts: saved))
        XCTAssertEqual(second.total, 200, "a second run gets further")
        XCTAssertFalse(second.isEstimate)

        let one = library([SmartListRule(field: .unread, comparison: .atLeast, number: 1)], limit: 500)
        let any = await run(one, on: [server])
        XCTAssertEqual(any.total, 200)
        XCTAssertFalse(any.isEstimate, "pages left say that at least one chapter is unread")
    }

    func testARecentEstimateIsRecentButNotFresh() {
        var matches = SmartListMatches(key: "k")
        XCTAssertTrue(matches.isFresh())
        matches.isEstimate = true
        XCTAssertFalse(matches.isFresh())
        XCTAssertTrue(matches.isRecent())
        XCTAssertFalse(matches.isRecent(now: matches.savedAt.addingTimeInterval(301)))
    }

    func testServerFormatAndDateRules() async {
        let attic = demo(), cellar = demo(.suwayomi, "Cellar")
        // A server another rule leaves out isn't asked, nor named.
        let onAttic = library([SmartListRule(field: .server, values: ["attic"]), SmartListRule(field: .language, values: ["Japanese"])])
        let found = await run(onAttic, on: [attic, cellar])
        XCTAssertEqual(ids(found), Set((1...90).filter { $0 % 4 == 0 }))
        XCTAssertEqual(found.leftOut, [:])

        let pictures = await run(library([SmartListRule(field: .format, values: ["Comics and Manga"])]), on: [attic])
        XCTAssertEqual(pictures.total, 90)

        // The demo gives no dates, so it can't say.
        let dated = await run(library([SmartListRule(field: .dateAdded, number: 30)]), on: [attic])
        XCTAssertEqual(dated.leftOut, [attic.config.id: "can't filter by Date Added"])

        // Reading dates are the app's own.
        let read = SeriesRef(serverID: attic.config.id, seriesID: "7")
        let recent = await run(library([SmartListRule(field: .lastRead, number: 7)]), on: [attic],
                               local: .init(lastRead: [read: Date()]))
        XCTAssertEqual(ids(recent), [7])
        let longAgo = await run(library([SmartListRule(field: .lastRead, comparison: .notInLast, number: 7)]), on: [attic],
                                local: .init(lastRead: [read: Date()]))
        XCTAssertEqual(longAgo.total, 89)
    }

    /// Kavita has no plain text: asking for it finds nothing, not everything.
    func testAFormatKavitaLacksMatchesNothing() async {
        let mock = MockTransport()
        mock.on("POST", "api/Plugin/authenticate", body: #"{"username":"u","token":"jwt"}"#)
        mock.on("GET", "api/Library/libraries", body: #"[{"id":1,"name":"L"}]"#)
        mock.on("POST", "api/Series/v2", body: #"[{"id":5,"name":"Harbor Lights","libraryId":1}]"#)
        let kavita = KavitaClient(config: ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k.local")!),
                                  apiKey: "KEY", transport: mock)
        let text = await run(library([SmartListRule(field: .format, values: ["Text"])]), on: [kavita])
        XCTAssertEqual(text.total, 0)
        let notText = await run(library([SmartListRule(field: .format, comparison: .isNone, values: ["Text"])]), on: [kavita])
        XCTAssertEqual(ids(notText), [5])
        XCTAssertEqual(notText.leftOut, [:])
    }

    func testProgressAndChaptersOverTheLibrary() async {
        let server = PagesOnlyServer(base: demo(), count: 20)
        let half = await run(library([SmartListRule(field: .progress, comparison: .atMost, number: 50)]), on: [server])
        XCTAssertEqual(half.total, 20)
        // Only the server's chapter lists count chapters.
        let six = await run(library([SmartListRule(field: .chapters, comparison: .atLeast, number: 5)]), on: [server])
        XCTAssertEqual(six.total, 20)
        XCTAssertFalse(six.isEstimate)
    }

    func testHiddenSeriesAreNeitherListedNorCounted() async {
        let filtered = ContentFilteredServer(base: demo(), filter: ContentFilter(hiddenGenres: ["Horror"]))
        let found = await run(library([SmartListRule(field: .genre, values: ["Demo"])]), on: [filtered])
        XCTAssertEqual(ids(found), Set((1...90).filter { $0 % 5 != 0 }))
        XCTAssertEqual(found.total, 72)
    }

    func testTheListShowsTheServersAnswerAndSavesNoneOfIt() throws {
        var state = AppState.initial()
        let me = state.activeProfileID!
        let rules = library([SmartListRule(field: .genre, values: ["Mystery"])], limit: 1)
        let list = try XCTUnwrap(state.createSmartList(named: "All Mysteries", rules: rules, profile: me))
        // Nothing was favorited: that sort falls back to Date Added.
        XCTAssertEqual(state.readingListSort(list.id, profile: me), ReadingListSort(key: .serverAdded, ascending: false))
        XCTAssertFalse(ReadingListSortKey.offered(smart: true, library: true).contains(.dateAdded))
        XCTAssertTrue(state.readingListEntries(list.id, profile: me).isEmpty)
        let found = [2, 5].map(demo().summary)
        let shown = state.sorted(state.readingListEntries(list.id, profile: me, library: found), list: list.id, profile: me)
        XCTAssertEqual(shown.count, 1)
        let saved = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        XCTAssertFalse(saved.contains(Demo.title(for: 2)))
    }

    // MARK: Save as Smart List

    private func saved(_ text: String) -> (rules: SmartListRules, isPartial: Bool)? {
        SearchQuery(text).smartListRules(people: ["Demo Author", "Mira Okafor"], servers: ["Attic", "Attic Books", "Cellar"])
    }

    func testASavedSearchFindsWhatTheSearchFound() async throws {
        let attic = demo()
        for text in ["genre:mystery -genre:horror", "genre:mystery OR genre:horror", "(genre:mystery OR genre:horror) is:completed",
                     "genre:horror OR is:hiatus", "author:demo genre:horror", "is:unread genre:demo",
                     "genre:demo chapters:>5", "genre:demo -chapters:>5", "server:attic genre:horror"] {
            let search = await OperatorSearch.run(SearchQuery(text), on: [attic], local: .init(state: { state, s in
                let read = PosterBadges.readFraction(s) ?? 0
                return state == .unread ? read == 0 : nil
            }))
            let query = try XCTUnwrap(saved(text), text)
            XCTAssertFalse(query.isPartial, text)
            var rules = query.rules
            rules.limit = 1000
            let list = await run(rules, on: [attic])
            XCTAssertFalse(list.series.isEmpty, text)
            XCTAssertEqual(list.leftOut, [:], text)
            XCTAssertEqual(ids(list), Set(search.flatMap(\.series).compactMap { Int($0.ref.seriesID) }), text)
        }
    }

    func testTypedFiltersAsRules() throws {
        func summary(_ text: String) -> String? { saved(text)?.rules.summary }
        XCTAssertEqual(summary("lastread:2w -added:1y progress:>=50 chapters:<20"),
                       "From your library where Last Read in the last 14 days and Date Added not in the last 1 year and "
                       + "Progress at least 50% and Chapters at most 19, up to 100 series")
        XCTAssertEqual(summary("server:attic format:epub"),
                       "From your library where Server is Attic or Attic Books and Format is EPUB, up to 100 series")
        XCTAssertEqual(summary("author:okafor OR is:unread"),
                       "From your library where any of: Author is Mira Okafor; Progress at most 0%, up to 100 series")
        XCTAssertEqual(summary("is:finished"), "From your library where Progress at least 100%, up to 100 series")
        XCTAssertEqual(summary("is:favorite genre:drama"), "From Favorites where Genre is drama, up to 100 series")

        // Words, and what only Search knows, are left out and said so.
        XCTAssertEqual(saved("lantern genre:drama")?.isPartial, true)
        XCTAssertNil(saved("author:nobody"), "a rule with part of a name finds nobody")
        XCTAssertNil(SearchQuery("author:kim").smartListRules(people: (1...51).map { "Kim \($0)" }))
        XCTAssertNotNil(SearchQuery("author:kim").smartListRules(), "the button shows before the names are loaded")
        XCTAssertEqual(saved("genre:drama OR chapters:5")?.isPartial, true, "two rules can't be one of Any Rule's")
        XCTAssertEqual(saved("genre:drama -(genre:horror is:completed)")?.isPartial, true)
        for text in ["lantern", "\"lantern\"", "has:notes", "list:weekend", "is:favorite", ""] { XCTAssertNil(saved(text), text) }
    }

    func testOnlyFavoritesOffAlwaysHasALimit() throws {
        var rules = SmartListRules(rules: [SmartListRule(field: .genre, values: ["Drama"])])
        XCTAssertTrue(rules.onlyFavorites)
        rules.setOnlyFavorites(false)
        XCTAssertEqual(rules.limit, 100)
        XCTAssertEqual(rules.limitChoices, [10, 25, 50, 100, 200, 500, 1000])
        XCTAssertEqual(rules.summary, "From your library where Genre is Drama, up to 100 series")
        rules.limit = 25
        rules.setOnlyFavorites(true)
        XCTAssertEqual(rules.limit, 25)
        let decoded = try JSONDecoder().decode(SmartListRules.self, from: Data(#"{"onlyFavorites":false,"rules":[]}"#.utf8))
        XCTAssertEqual(decoded.limit, 100)
    }
}

/// Lists `count` half-read series by pages alone and counts chapters one
/// series at a time, like Kavita.
private struct PagesOnlyServer: MangaServer {
    let base: SampleLibraryServer
    let count: Int
    var config: ServerConfig { base.config }

    func categories() async throws -> [MangaCategory] { [MangaCategory(id: "all", name: "All", order: 0)] }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        let all = (1...count).map { n in
            var s = SeriesSummary(ref: SeriesRef(serverID: config.id, seriesID: String(n)), title: "Series \(n)",
                                  coverURL: nil, libraryID: "all")
            s.pageCount = 100
            s.pagesRead = 50
            return s
        }
        return RandomOrder.page(page, of: all, pageSize: pageSize)
    }
    func chapterCount(seriesID: String) async throws -> SeriesCount { SeriesCount(count: 6, unread: 3) }

    func validate() async throws -> String { try await base.validate() }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { [] }
    func search(_ query: String) async throws -> [SeriesSummary] { [] }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { try await base.seriesDetail(seriesID) }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] { [] }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
}
