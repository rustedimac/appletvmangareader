import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

final class ContentFilterTests: XCTestCase {
    func testInactiveByDefault() {
        XCTAssertFalse(ContentFilter().isActive)
        XCTAssertFalse(ContentFilter.none.hides(genres: ["Horror"], tags: ["Gore"], ageRating: .x18Plus))
        XCTAssertEqual(ContentFilter.none.cacheKey, "none")
        XCTAssertEqual(ContentFilter.none.summary, "Everything is shown")
    }

    func testGenresMatchIgnoringCaseAccentsAndSpaces() {
        let f = ContentFilter(hiddenGenres: ["Horror", " Écchi "])
        XCTAssertTrue(f.isActive)
        XCTAssertTrue(f.hides(genres: ["Action", "horror"]))
        XCTAssertTrue(f.hides(genres: ["ECCHI"]))
        XCTAssertFalse(f.hides(genres: ["Action", "Comedy"]))
        XCTAssertFalse(f.hides(genres: []))
        XCTAssertTrue(f.isGenreHidden("HORROR"))
    }

    func testTags() {
        let f = ContentFilter(hiddenTags: ["Gore"])
        XCTAssertTrue(f.hides(genres: [], tags: ["gore"]))
        XCTAssertFalse(f.hides(genres: ["Gore"], tags: []), "a tag filter doesn't match genres")
    }

    func testAgeLimit() {
        let f = ContentFilter(maxAgeRating: .teen)
        XCTAssertFalse(f.hides(genres: [], ageRating: .everyone))
        XCTAssertFalse(f.hides(genres: [], ageRating: .teen))
        XCTAssertTrue(f.hides(genres: [], ageRating: .mature17Plus))
        XCTAssertTrue(f.hides(genres: [], ageRating: .x18Plus))
        // Unrated shows unless asked otherwise.
        XCTAssertFalse(f.hides(genres: [], ageRating: .unknown))
        XCTAssertFalse(f.hides(genres: [], ageRating: nil))
        XCTAssertFalse(f.hides(genres: [], ageRating: .notApplicable))
        // Servers without ratings ignore the limit.
        XCTAssertFalse(f.hides(genres: [], ageRating: .x18Plus, supportsAgeRating: false))
    }

    func testHideUnrated() {
        let f = ContentFilter(maxAgeRating: .teen, hideUnrated: true)
        XCTAssertTrue(f.hides(genres: [], ageRating: .unknown))
        XCTAssertTrue(f.hides(genres: [], ageRating: .ratingPending))
        XCTAssertTrue(f.hides(genres: [], ageRating: nil))
        XCTAssertFalse(f.hides(genres: [], ageRating: .everyone))
        // Without a limit, hideUnrated alone does nothing.
        XCTAssertFalse(ContentFilter(hideUnrated: true).isActive)
    }

    func testSetGenreKeepsOneEntryPerName() {
        var f = ContentFilter()
        f.setGenre("Horror", hidden: true)
        f.setGenre("horror ", hidden: true)
        XCTAssertEqual(f.hiddenGenres.count, 1)
        f.setGenre("HORROR", hidden: false)
        XCTAssertTrue(f.hiddenGenres.isEmpty)
        f.setTag("Gore", hidden: true)
        XCTAssertEqual(f.hiddenTags, ["Gore"])
        f.setGenre("   ", hidden: true)
        XCTAssertTrue(f.hiddenGenres.isEmpty)
    }

    func testCacheKeyIgnoresOrderAndCase() {
        let a = ContentFilter(hiddenGenres: ["Horror", "Ecchi"], maxAgeRating: .teen)
        let b = ContentFilter(hiddenGenres: ["ecchi", "HORROR"], maxAgeRating: .teen)
        XCTAssertEqual(a.cacheKey, b.cacheKey)
        XCTAssertNotEqual(a.cacheKey, ContentFilter(hiddenGenres: ["Horror"], maxAgeRating: .teen).cacheKey)
        XCTAssertNotEqual(a.cacheKey, ContentFilter(hiddenGenres: ["Horror", "Ecchi"], maxAgeRating: .teen, hideUnrated: true).cacheKey)
    }

    func testSummary() {
        XCTAssertEqual(ContentFilter(hiddenGenres: ["A", "B"], hiddenTags: ["C"], maxAgeRating: .teen).summary,
                       "Hides 2 genres, 1 tag · Up to Teen")
        XCTAssertEqual(ContentFilter(hiddenGenres: ["A"]).summary, "Hides 1 genre")
    }

    func testCodableRoundTrip() throws {
        let f = ContentFilter(hiddenGenres: ["Horror"], hiddenTags: ["Gore"], maxAgeRating: .mature15Plus, hideUnrated: true)
        let back = try JSONDecoder().decode(ContentFilter.self, from: JSONEncoder().encode(f))
        XCTAssertEqual(back, f)
    }

    func testFacetsMergeDedupesAndKeepsHidden() {
        let a = ContentFacets(genres: ["Action", "horror"], tags: ["Gore"], supportsAgeRating: true)
        let b = ContentFacets(genres: ["Horror", "Comedy"], tags: [], supportsAgeRating: false)
        let merged = ContentFacets.merged([a, b], keeping: ContentFilter(hiddenGenres: ["Gone"], hiddenTags: ["gore"]))
        XCTAssertEqual(merged.genres, ["Action", "Comedy", "Gone", "horror"])
        XCTAssertEqual(merged.tags, ["Gore"])
        XCTAssertTrue(merged.supportsAgeRating)
    }

    /// A hidden genre no server lists any more (its library was switched
    /// off) leaves the checklist, unless a server couldn't be reached.
    func testFacetsForSettingsKeepHiddenOnlyWhileAServerIsMissing() {
        let filter = ContentFilter(hiddenGenres: ["Gone"])
        let a = ContentFacets(genres: ["Action"])
        XCTAssertEqual(ContentFacets.merged(loaded: [a, ContentFacets(genres: ["Comedy"])], filter: filter).genres,
                       ["Action", "Comedy"])
        XCTAssertEqual(ContentFacets.merged(loaded: [a, nil], filter: filter).genres, ["Action", "Gone"])
        XCTAssertEqual(ContentFacets.merged(loaded: [], filter: filter).genres, [])
    }

    func testDemoFacetsFollowTheLibrarySelection() async throws {
        let config = ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "http://demo")!)
        let server = SampleLibraryServer(config: config, latency: .zero)
        let all = try await server.contentFacets()
        XCTAssertEqual(all.genres, ["Adventure", "Comedy", "Demo", "Horror", "Mystery"])
        XCTAssertEqual(all.tags, ["Cliffhanger"])
        // "short" is every third series: all Adventure (n % 3 == 0).
        let short = try await server.scoped(to: ["short"]).contentFacets()
        XCTAssertEqual(short.genres, ["Adventure", "Demo", "Horror"])
        XCTAssertEqual(short.tags, ["Cliffhanger"])
        let none = try await server.scoped(to: []).contentFacets()
        XCTAssertEqual(none.genres, [])
        XCTAssertEqual(none.tags, [])
        XCTAssertTrue(none.supportsAgeRating)
    }

    func testVisibilityFailsClosed() {
        let s1 = UUID(), s2 = UUID()
        let series = [SeriesSummary(ref: SeriesRef(serverID: s1, seriesID: "1"), title: "A", coverURL: nil),
                      SeriesSummary(ref: SeriesRef(serverID: s1, seriesID: "2"), title: "B", coverURL: nil),
                      SeriesSummary(ref: SeriesRef(serverID: s2, seriesID: "1"), title: "C", coverURL: nil)]
        let filter = ContentFilter(hiddenGenres: ["Horror"])
        XCTAssertEqual(ContentVisibility.visible(series, filter: .none, hidden: [:]).count, 3)
        let shown = ContentVisibility.visible(series, filter: filter, hidden: [s1: ["2"]])
        XCTAssertEqual(shown.map(\.title), ["A"], "s2's hidden ids aren't known, so its series stay hidden")
    }
}

final class AppStateContentFilterTests: XCTestCase {
    func testFilterIsPerProfileAndPersists() throws {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        let kid = s.addProfile(name: "Kid").id
        s.setContentFilter(ContentFilter(hiddenGenres: ["Horror"], maxAgeRating: .teen), profile: kid)
        s.setRequiresPINToOpen(true, profile: me)
        XCTAssertFalse(s.contentFilter(profile: me).isActive)
        XCTAssertEqual(s.contentFilter(profile: kid).maxAgeRating, .teen)

        let store = StateStore(backing: InMemoryKeyValueStore())
        store.save(s)
        let back = store.load()
        XCTAssertEqual(back.contentFilter(profile: kid), s.contentFilter(profile: kid))
        XCTAssertTrue(back.requiresPINToOpen(profile: me))
        XCTAssertFalse(back.requiresPINToOpen(profile: kid))

        // Clearing stores nothing.
        s.setContentFilter(.none, profile: kid)
        XCTAssertNil(s.profileData[kid.uuidString]?.contentFilter)
    }

    func testOldStateWithoutFiltersDecodes() throws {
        let json = #"{"serverSettings":{},"favorites":[],"progress":{},"defaultReaderSettings":\#(String(decoding: try JSONEncoder().encode(ReaderSettings.default), as: UTF8.self)),"readerOverrides":{}}"#
        let data = try JSONDecoder().decode(ProfileData.self, from: Data(json.utf8))
        XCTAssertNil(data.contentFilter)
        XCTAssertNil(data.requiresPINToOpen)
    }

    func testVisibleFavoritesApplyFilter() {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        let server = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k")!)
        s.addServer(server)
        for id in ["1", "2", "3"] {
            s.setFavorite(SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: id, coverURL: nil),
                          true, profile: me)
        }
        XCTAssertEqual(s.visibleFavorites(profile: me, gates: [:]).count, 3, "no filter, nothing hidden")
        s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
        XCTAssertEqual(s.visibleFavorites(profile: me, gates: [:]).count, 0, "fails closed until ids load")
        XCTAssertEqual(Set(s.visibleFavorites(profile: me, gates: [server.id: SeriesGate(hidden: ["2"])])
            .map(\.series.ref.seriesID)), ["1", "3"])
    }
}

/// Counts calls so caching can be checked.
private final class CountingServer: MangaServer, @unchecked Sendable {
    let inner: SampleLibraryServer
    private let lock = NSLock()
    private var _hiddenCalls = 0
    var hiddenCalls: Int { lock.withLock { _hiddenCalls } }
    var failHidden = false
    /// The ids `hiddenSeriesIDs` answers with; nil asks the demo library.
    var hidden: Set<String>?

    init(seriesCount: Int = 90, kind: ServerKind = .kavita) {
        inner = SampleLibraryServer(config: ServerConfig(kind: kind, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                    seriesCount: seriesCount, latency: .zero)
    }

    var config: ServerConfig { inner.config }
    func validate() async throws -> String { try await inner.validate() }
    func categories() async throws -> [MangaCategory] { try await inner.categories() }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await inner.series(in: category, page: page, pageSize: pageSize)
    }
    private var _sorts: [LibrarySort] = []
    var sorts: [LibrarySort] { lock.withLock { _sorts } }
    private var _pages: [Int] = []
    var pages: [Int] { lock.withLock { _pages } }
    func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary> {
        lock.withLock { _sorts.append(sort); _pages.append(page) }
        return try await inner.series(in: category, page: page, pageSize: pageSize, sort: sort)
    }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { try await inner.feed(feed, limit: limit) }
    func search(_ query: String) async throws -> [SeriesSummary] { try await inner.search(query) }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { try await inner.seriesDetail(seriesID) }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] { try await inner.pages(for: chapter) }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
    func contentFacets() async throws -> ContentFacets { try await inner.contentFacets() }
    func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        lock.withLock { _hiddenCalls += 1 }
        if failHidden { throw MangaError.http(status: 500, body: "") }
        if let hidden { return hidden }
        return try await inner.hiddenSeriesIDs(for: filter)
    }
}

final class ContentFilteredServerTests: XCTestCase {
    let horror = ContentFilter(hiddenGenres: ["Horror"]) // multiples of 5

    func testInactiveFilterReturnsClientItself() {
        let base = CountingServer()
        XCTAssertTrue((ContentFilteredServer.wrapping(base, filter: .none) as AnyObject) === base)
        XCTAssertTrue(ContentFilteredServer.wrapping(base, filter: horror) is ContentFilteredServer)
    }

    func testSearchDropsHiddenSeries() async throws {
        let server = ContentFilteredServer(base: CountingServer(), filter: horror)
        // "Lantern" matches 3, 11, 19, 27, 35, 43, 51, 59, 67, 75, 83.
        let results = try await server.search("Lantern")
        XCTAssertEqual(results.count, 9)
        XCTAssertFalse(results.contains { $0.ref.seriesID == "35" || $0.ref.seriesID == "75" })
    }

    func testFeedStaysFullAfterFiltering() async throws {
        let server = ContentFilteredServer(base: CountingServer(), filter: horror)
        let row = try await server.feed(.recentlyUpdated, limit: 10)
        XCTAssertEqual(row.count, 10)
        XCTAssertFalse(row.contains { Int($0.ref.seriesID)! % 5 == 0 })
    }

    func testLibraryPagesSkipFullyHiddenPages() async throws {
        // Everything is hidden, so every page comes back empty.
        let filter = ContentFilter(hiddenGenres: ["Demo"])
        let base = CountingServer(seriesCount: 4)
        let server = ContentFilteredServer(base: base, filter: filter)
        let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 2)
        XCTAssertTrue(page.items.isEmpty)
        XCTAssertFalse(page.hasMore)

        // A page with one hidden and one shown series keeps just the shown one.
        let plain = CountingServer(seriesCount: 12)
        let some = ContentFilteredServer(base: plain, filter: ContentFilter(hiddenGenres: ["Horror"]))
        let all = MangaCategory(id: "all", name: "All")
        let isHorror = { (s: SeriesSummary) in Int(s.ref.seriesID)! % 5 == 0 }
        var mixedPage: Int?
        for n in 1...6 {
            let items = try await plain.series(in: all, page: n, pageSize: 2).items
            if items.contains(where: isHorror) && !items.allSatisfy(isHorror) { mixedPage = n; break }
        }
        let n = try XCTUnwrap(mixedPage, "the demo library should have a page with series 5 or 10 beside another")
        let expected = try await plain.series(in: all, page: n, pageSize: 2).items.filter { !isHorror($0) }
        let filtered = try await some.series(in: all, page: n, pageSize: 2)
        XCTAssertEqual(filtered.items.map(\.ref.seriesID), expected.map(\.ref.seriesID))
        XCTAssertEqual(filtered.items.count, 1)
    }

    /// A long run of hidden series neither ends the library nor asks for
    /// its pages twice.
    func testALongRunOfHiddenSeriesDoesNotEndTheLibrary() async throws {
        // Newest first, two a page: pages 2 to 14 are hidden whole.
        let base = CountingServer(seriesCount: 40)
        base.hidden = Set((13...38).map(String.init))
        let server = ContentFilteredServer(base: base, filter: horror)
        let all = MangaCategory(id: "all", name: "All")
        let shown = ([40, 39] + (1...12).reversed()).map(String.init)
        var pager = LibraryPager<SeriesSummary>(pageSize: 2)
        while let ticket = pager.beginLoad() {
            let page = try await server.series(in: all, page: ticket.page, pageSize: 2, sort: .recentlyAdded)
            pager.finish(ticket, page)
        }
        XCTAssertEqual(pager.items.map(\.ref.seriesID), shown)
        XCTAssertEqual(base.pages, Array(1...20), "each page once")

        let whole = try await WholeCategory.load(pageSize: 2) {
            try await server.series(in: all, page: $0, pageSize: $1, sort: .recentlyAdded)
        }
        XCTAssertEqual(whole.series.map(\.ref.seriesID), shown)
        // Pages 2 and 3 are asked for at once, and each finds page 15.
        XCTAssertLessThan(base.pages.count - 20, 40, "the rest of the run isn't asked for")
    }

    /// A genre's list goes on after hidden series, each page asked for once.
    func testAGenreListGoesOnAfterHiddenSeries() async throws {
        // Newest first, 60 a page: pages 2 to 4 of All Series are hidden whole.
        let base = CountingServer(seriesCount: 360)
        base.hidden = Set((121...300).map(String.init))
        let server = ContentFilteredServer(base: base, filter: horror)
        let found = await GenreSearch.run(filter: .empty, on: server, limit: 1_000, sort: .recentlyAdded)
        XCTAssertNil(found.errorMessage)
        XCTAssertEqual(Set(found.series.map(\.ref.seriesID)), Set((Array(1...120) + Array(301...360)).map(String.init)))
        XCTAssertEqual(base.pages, Array(1...6) + [1, 2], "All Series, then Every Third")
    }

    func testSortedPagesKeepTheSortAndFilter() async throws {
        let base = CountingServer(seriesCount: 12)
        let server = ContentFilteredServer(base: base, filter: horror)
        let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 12,
                                           sort: .recentlyAdded)
        XCTAssertEqual(base.sorts, [.recentlyAdded], "the sort didn't reach the server")
        XCTAssertEqual(page.items.count, 10)
        XCTAssertFalse(page.items.contains { $0.ref.seriesID == "5" || $0.ref.seriesID == "10" })
    }

    func testUnfilteredReachesTheClientForCapabilities() {
        let base = CountingServer()
        let wrapped = ContentFilteredServer.wrapping(base, filter: horror)
        XCTAssertTrue((wrapped.unfiltered as AnyObject) === base)
        XCTAssertTrue((base.unfiltered as AnyObject) === base)
    }

    func testCollectionsAndReadingListsAreForwardedAndFiltered() async throws {
        let config = ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!)
        let base = SampleLibraryServer(config: config, latency: .zero)
        // Series 2 is the Mystery one in reading list rl-1 (series 1, 2, 3, 1).
        let server = ContentFilteredServer(base: base, filter: ContentFilter(hiddenGenres: ["Mystery", "Horror"]))
        XCTAssertEqual(server.collectionSupport, base.collectionSupport)
        XCTAssertFalse(server.collectionSupport.kinds.isEmpty)

        let lists = try await server.collections(.readingList)
        let rl = try XCTUnwrap(lists.first { $0.collectionID == "rl-1" })
        let entries = try await server.readingListEntries(rl)
        XCTAssertEqual(entries.map(\.seriesRef.seriesID), ["1", "3", "1"])

        // Smart filter sf-1 holds only multiples of 5, every one of them Horror.
        let smartFilters = try await server.collections(.smartFilter)
        let sf = try XCTUnwrap(smartFilters.first)
        let page = try await server.series(in: sf, page: 1, pageSize: 50)
        XCTAssertTrue(page.items.isEmpty)
    }

    func testDetailOfHiddenSeriesIsNotFound() async throws {
        let server = ContentFilteredServer(base: CountingServer(), filter: horror)
        _ = try await server.seriesDetail("4")
        do {
            _ = try await server.seriesDetail("5")
            XCTFail("hidden series opened")
        } catch {
            XCTAssertEqual(error as? MangaError, .notFound)
        }
    }

    func testHiddenIDsAreCachedAndShared() async throws {
        let base = CountingServer()
        let server = ContentFilteredServer(base: base, filter: horror)
        async let a = server.search("Ember")
        async let b = server.feed(.newlyAdded, limit: 5)
        _ = try await (a, b)
        _ = try await server.search("Harbor")
        XCTAssertEqual(base.hiddenCalls, 1)

        let expiring = ContentFilteredServer(base: base, filter: horror, ttl: 0)
        _ = try await expiring.search("Ember")
        _ = try await expiring.search("Ember")
        XCTAssertEqual(base.hiddenCalls, 3)
    }

    func testFailsClosedWhenHiddenIDsFail() async {
        let base = CountingServer()
        base.failHidden = true
        let server = ContentFilteredServer(base: base, filter: horror)
        do {
            _ = try await server.search("Lantern")
            XCTFail("unfiltered results were returned")
        } catch {}
    }

    /// While a server doesn't answer, saved lists and open pages go by what
    /// it said last; its own lists still fail rather than guess.
    func testTheLastLevelsCountWhileTheServerDoesNotAnswer() async throws {
        let base = CountingServer()
        let server = ContentFilteredServer(base: base, filter: horror, ttl: 0)
        let known = try await server.seriesGate(for: horror)
        XCTAssertTrue(known.hidden.contains("5"))
        base.failHidden = true
        let kept = try await server.seriesGate(for: horror)
        XCTAssertEqual(kept, known)
        do {
            _ = try await server.search("Lantern")
            XCTFail("listed by an old answer")
        } catch {}
    }

    func testDemoServerAgeRatingsOnlyOnKavita() async throws {
        let limit = ContentFilter(maxAgeRating: .teen) // hides multiples of 7
        let kavita = try await CountingServer(kind: .kavita).hiddenSeriesIDs(for: limit)
        XCTAssertTrue(kavita.contains("7"))
        XCTAssertFalse(kavita.contains("11"), "unrated shows by default")
        let suwayomi = try await CountingServer(kind: .suwayomi).hiddenSeriesIDs(for: limit)
        XCTAssertTrue(suwayomi.isEmpty)
    }

    func testDefaultImplementationFailsClosed() async throws {
        struct Bare: MangaServer {
            var config = ServerConfig(kind: .kavita, name: "B", baseURL: URL(string: "http://b")!)
            func validate() async throws -> String { "" }
            func categories() async throws -> [MangaCategory] { [] }
            func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> { Paged(items: [], hasMore: false) }
            func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { [] }
            func search(_ query: String) async throws -> [SeriesSummary] { [] }
            func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { throw MangaError.notFound }
            func pages(for chapter: Chapter) async throws -> [PageDescriptor] { [] }
            func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
            func markUnread(chapters: [Chapter]) async throws {}
            func markSeriesUnread(_ seriesID: String) async throws {}
            func authorize(_ request: URLRequest) -> URLRequest { request }
        }
        let none = try await Bare().hiddenSeriesIDs(for: .none)
        XCTAssertTrue(none.isEmpty)
        do {
            _ = try await Bare().hiddenSeriesIDs(for: horror)
            XCTFail("expected an error")
        } catch {}
    }
}

final class KavitaContentFilterTests: XCTestCase {
    let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
    var mock: MockTransport!

    override func setUp() {
        mock = MockTransport()
        mock.on("POST", "api/Plugin/authenticate", body: #"{"username":"john","token":"jwt-1"}"#)
        mock.on("GET", "api/Metadata/genres", body: #"[{"id":4,"title":"Horror"},{"id":9,"title":"Comedy"},{"id":12,"title":"horror "}]"#)
        mock.on("GET", "api/Metadata/tags", body: #"[{"id":2,"title":"Gore"}]"#)
        mock.on("POST", "api/Series/v2", body: #"[{"id":31,"name":"A"},{"id":32,"name":"B"}]"#)
    }

    var client: KavitaClient { KavitaClient(config: config, apiKey: "KEY", transport: mock) }

    func testFacets() async throws {
        let facets = try await client.contentFacets()
        XCTAssertEqual(facets.genres, ["Horror", "Comedy", "horror "])
        XCTAssertEqual(facets.tags, ["Gore"])
        XCTAssertTrue(facets.supportsAgeRating)
    }

    func testFacetsOnlyFromImportedLibraries() async throws {
        _ = try await client.contentFacets()
        let all = try XCTUnwrap(mock.lastRequest(containing: "api/Metadata/genres")?.url?.absoluteString)
        XCTAssertFalse(all.contains("libraryIds"), all)

        let scoped = KavitaClient(config: config, apiKey: "KEY", categoryScope: ["3", "1"], transport: mock)
        _ = try await scoped.contentFacets()
        for path in ["api/Metadata/genres", "api/Metadata/tags"] {
            let url = try XCTUnwrap(mock.lastRequest(containing: path)?.url?.absoluteString)
            XCTAssertTrue(url.contains("libraryIds=1%2C3") || url.contains("libraryIds=1,3"), url)
        }

        let before = mock.requests.count
        let nothing = KavitaClient(config: config, apiKey: "KEY", categoryScope: [], transport: mock)
        let facets = try await nothing.contentFacets()
        XCTAssertEqual(facets.genres, [])
        XCTAssertEqual(facets.tags, [])
        XCTAssertEqual(mock.requests.count, before, "no libraries, nothing to ask")
    }

    func testHiddenIDsSendOneOrFilter() async throws {
        let filter = ContentFilter(hiddenGenres: ["HORROR"], hiddenTags: ["gore", "Missing"], maxAgeRating: .teen, hideUnrated: true)
        let ids = try await client.hiddenSeriesIDs(for: filter)
        XCTAssertEqual(ids, ["31", "32"])

        let request = try XCTUnwrap(mock.lastRequest(containing: "api/Series/v2"))
        let url = try XCTUnwrap(request.url?.absoluteString)
        XCTAssertTrue(url.contains("pageSize=500"), url)
        XCTAssertTrue(url.contains("pageNumber=1"), url)
        let body = jsonBody(request)
        XCTAssertEqual(body["combination"] as? Int, 0, "statements are or-ed")
        let statements = try XCTUnwrap(body["statements"] as? [[String: Any]])
        let pairs = statements.map { "\($0["field"] as! Int)/\($0["comparison"] as! Int)/\($0["value"] as! String)" }
        XCTAssertEqual(pairs, ["18/5/4,12", "6/5/2", "4/1/8", "4/4/1"])
    }

    func testNothingToMatchSkipsTheQuery() async throws {
        let none = try await client.hiddenSeriesIDs(for: .none)
        XCTAssertTrue(none.isEmpty)
        XCTAssertTrue(mock.requests.isEmpty, "an inactive filter costs nothing")
        let ids = try await client.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["Not On Server"]))
        XCTAssertTrue(ids.isEmpty)
        XCTAssertNil(mock.lastRequest(containing: "api/Series/v2"))
    }

    func testAgeOnlyDoesNotFetchGenres() async throws {
        _ = try await client.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .everyone))
        XCTAssertNil(mock.lastRequest(containing: "api/Metadata/genres"))
        let statements = try XCTUnwrap(jsonBody(mock.lastRequest(containing: "api/Series/v2"))["statements"] as? [[String: Any]])
        XCTAssertEqual(statements.count, 1)
        XCTAssertEqual(statements[0]["value"] as? String, "3")
    }
}

final class SuwayomiContentFilterTests: XCTestCase {
    let config = ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "http://suwayomi.local:4567")!)

    func testFacetsAndHiddenIDsUseGenres() async throws {
        let mock = MockTransport()
        mock.onGraphQL("nodes { id genre", body: #"{"data":{"mangas":{"nodes":[{"id":1,"genre":["Action","Horror"]},{"id":2,"genre":["action"," Comedy"]},{"id":3,"genre":[]},{"id":4}]}}}"#)
        let client = SuwayomiClient(config: config, username: nil, password: nil, transport: mock)

        let facets = try await client.contentFacets()
        XCTAssertEqual(facets.genres, ["Action", "Comedy", "Horror"])
        XCTAssertTrue(facets.supportsAgeRating, "the age limit hides NSFW sources")

        let hidden = try await client.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["horror", "Comedy"]))
        XCTAssertEqual(hidden, ["1", "2"])

        // Tags don't apply, and don't cost a request.
        let before = mock.requests.count
        let none = try await client.hiddenSeriesIDs(for: ContentFilter(hiddenTags: ["Gore"]))
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(mock.requests.count, before)
    }

    /// An age limit hides manga from NSFW sources; unrated manga stay, even
    /// with "hide unrated", since Suwayomi rates nothing.
    func testAgeLimitHidesNSFWSources() async throws {
        let mock = MockTransport()
        mock.onGraphQL("source { isNsfw }", body: loadFixture("suwayomi-mangas-nsfw-sources"))
        let client = SuwayomiClient(config: config, username: nil, password: nil, transport: mock)
        let teen = try await client.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen, hideUnrated: true))
        XCTAssertEqual(teen, ["1"])
        let adults = try await client.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .adultsOnly))
        XCTAssertEqual(adults, ["1"], "NSFW counts as X18+, above every limit")
        let both = try await client.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["Horror"], maxAgeRating: .teen))
        XCTAssertEqual(both, ["1", "4"])
        let noLimit = try await client.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["Comedy"]))
        XCTAssertTrue(noLimit.isEmpty, "no age limit, NSFW sources show")
        do {
            _ = try await client.hiddenSeriesIDs(for: .unreadable)
            XCTFail("Suwayomi has no age ratings to apply it with")
        } catch { XCTAssertEqual(error as? MangaError, .contentFilterUnsupported) }
    }

    /// Only genres of manga in the ticked categories are offered; a manga in
    /// no category is in Default (id 0). Hiding still covers every manga.
    func testFacetsOnlyFromImportedCategories() async throws {
        let mock = MockTransport()
        mock.onGraphQL("nodes { id genre", body: loadFixture("suwayomi-mangas-genres"))
        func facets(_ scope: Set<String>?) async throws -> [String] {
            try await SuwayomiClient(config: config, username: nil, password: nil, categoryScope: scope, transport: mock)
                .contentFacets().genres
        }
        let all = try await facets(nil)
        XCTAssertEqual(all, ["Action", "Comedy", "Horror", "Slice of Life"])
        let two = try await facets(["2"])
        XCTAssertEqual(two, ["Action", "Comedy"])
        let defaultOnly = try await facets(["0"])
        XCTAssertEqual(defaultOnly, ["Slice of Life"])

        let before = mock.requests.count
        let none = try await facets([])
        XCTAssertEqual(none, [])
        XCTAssertEqual(mock.requests.count, before)

        let scoped = SuwayomiClient(config: config, username: nil, password: nil, categoryScope: ["2"], transport: mock)
        let hidden = try await scoped.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["Horror"]))
        XCTAssertEqual(hidden, ["2"], "hiding isn't limited to the ticked categories")
    }

    func testUnreadableAgeLimitBecomesTheStrictest() throws {
        let json = #"{"hiddenGenres":["Horror"],"hiddenTags":[],"maxAgeRating":99,"hideUnrated":false}"#
        let f = try JSONDecoder().decode(ContentFilter.self, from: Data(json.utf8))
        XCTAssertEqual(f.maxAgeRating, AgeRating.allCases.min())
        XCTAssertEqual(f.hiddenGenres, ["Horror"])
        let none = try JSONDecoder().decode(ContentFilter.self, from: Data(#"{"hiddenGenres":["Gore"]}"#.utf8))
        XCTAssertNil(none.maxAgeRating)
        XCTAssertEqual(none.hiddenGenres, ["Gore"])
    }
}
