import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

final class LibraryStatsTests: XCTestCase {
    let kavitaConfig = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
    let komgaConfig = ServerConfig(kind: .komga, name: "Komga", baseURL: URL(string: "http://komga.local:25600")!)
    let suwayomiConfig = ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: URL(string: "http://suwayomi.local:4567/")!)

    // MARK: Kavita

    func testKavitaReadsTotalFromPaginationHeader() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Series/v2", body: #"[{"id":5,"name":"A","libraryId":1}]"#,
                headers: ["Pagination": #"{"currentPage":1,"itemsPerPage":1,"totalItems":142,"totalPages":142}"#])
        let client = KavitaClient(config: kavitaConfig, apiKey: "KEY", transport: mock)
        let count = try await client.seriesCount(in: MangaCategory(id: "1", name: "Manga"))
        XCTAssertEqual(count, 142)
        let request = try XCTUnwrap(mock.lastRequest(containing: "api/Series/v2"))
        let url = try XCTUnwrap(request.url?.absoluteString)
        XCTAssertTrue(url.contains("pageSize=1"), url)
        XCTAssertTrue(url.contains("libraryId=1"), url)
        let statements = jsonBody(request)["statements"] as? [[String: Any]]
        XCTAssertEqual(statements?.first?["field"] as? Int, KavitaFilterV2.Field.libraries)
        XCTAssertEqual(statements?.first?["value"] as? String, "1")
    }

    func testKavitaWithoutHeaderCountsByListing() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Series/v2", body: #"[{"id":5,"name":"A"},{"id":6,"name":"B"},{"id":7,"name":"C"}]"#)
        let client = KavitaClient(config: kavitaConfig, apiKey: "KEY", transport: mock)
        let count = try await client.seriesCount(in: MangaCategory(id: "1", name: "Manga"))
        XCTAssertEqual(count, 3)
    }

    func testPaginationHeaderParsing() {
        XCTAssertEqual(KavitaClient.paginationTotal(#"{"TotalItems":7}"#), 7)
        XCTAssertEqual(KavitaClient.paginationTotal(#"{"totalItems":"12"}"#), 12)
        XCTAssertNil(KavitaClient.paginationTotal(nil))
        XCTAssertNil(KavitaClient.paginationTotal("not json"))
        XCTAssertNil(KavitaClient.paginationTotal(#"{"currentPage":1}"#))
    }

    // MARK: Komga

    func testKomgaReadsTotalElements() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/v1/series/list", body: #"{"content":[],"last":false,"number":0,"totalElements":57}"#)
        let client = KomgaClient(config: komgaConfig, apiKey: "KEY", username: nil, password: nil,
                                 categoryScope: nil, transport: mock)
        let count = try await client.seriesCount(in: MangaCategory(id: "LIB", name: "Manga"))
        XCTAssertEqual(count, 57)
        let url = try XCTUnwrap(mock.lastRequest(containing: "series/list")?.url?.absoluteString)
        XCTAssertTrue(url.contains("size=1"), url)
    }

    // MARK: Suwayomi

    func testSuwayomiCountsLibraryMangaAndSharesSeries() async throws {
        let mock = MockTransport()
        mock.onGraphQL("category(id", body: """
        {"data":{"category":{"mangas":{"nodes":[
          {"id":3,"title":"C","unreadCount":2,"inLibrary":true},
          {"id":1,"title":"A","unreadCount":0,"inLibrary":true},
          {"id":2,"title":"B","unreadCount":0,"inLibrary":false}
        ]}}}}
        """)
        let client = SuwayomiClient(config: suwayomiConfig, username: nil, password: nil, transport: mock)
        XCTAssertTrue(client.categoriesShareSeries)
        let ids = try await client.seriesIDs(in: MangaCategory(id: "1", name: "Manga"))
        XCTAssertEqual(ids.map(Set.init), ["3", "1"])
        let count = try await client.seriesCount(in: MangaCategory(id: "1", name: "Manga"))
        XCTAssertEqual(count, 2)
    }

    // MARK: Totals

    func testLoadAddsCountsOfSeparateLibraries() async throws {
        let server = CountingServer(counts: ["a": 10, "b": 5])
        let stats = try await LibraryStats.load(from: server)
        XCTAssertEqual(stats.categories, ["a": 10, "b": 5])
        XCTAssertEqual(stats.totalSeries, 15)
        XCTAssertEqual(stats.categoryCount, 2)
    }

    func testOneFailingLibraryLeavesOnlyItsCountAndTotalOut() async throws {
        let server = CountingServer(counts: ["a": 10], failing: ["b"])
        let stats = try await LibraryStats.load(from: server)
        XCTAssertEqual(stats.seriesCount(in: "a"), 10)
        XCTAssertNil(stats.seriesCount(in: "b"))
        XCTAssertNil(stats.totalSeries, "a partial sum would read as the server's total")
        XCTAssertEqual(stats.categoryCount, 2)
    }

    func testSharedCategoriesTotalIsTheUnion() async throws {
        let server = SampleLibraryServer(config: ServerConfig(kind: .suwayomi, name: "Demo", baseURL: URL(string: "http://demo")!),
                                         seriesCount: 90, latency: .zero)
        let stats = try await LibraryStats.load(from: server)
        XCTAssertEqual(stats.categories, ["all": 90, "short": 30])
        XCTAssertEqual(stats.totalSeries, 90, "Every Third is inside All Series")
    }

    /// OPDS sections mix folders and books, so they don't add up to a
    /// number of series: sections keep their counts, the server has none.
    func testServerThatCannotTotalShowsOnlyCategoryCounts() async throws {
        let server = CountingServer(counts: ["a": 10, "b": 5], countsTotal: false)
        let stats = try await LibraryStats.load(from: server)
        XCTAssertEqual(stats.categories, ["a": 10, "b": 5])
        XCTAssertNil(stats.totalSeries)
        XCTAssertEqual(stats.summary(for: .opds), "2 sections")
        let filtered = ContentFilteredServer.wrapping(server, filter: ContentFilter(hiddenGenres: ["X"]))
        XCTAssertFalse(filtered.countsServerTotal, "the wrapper forwards the base's answer")
    }

    func testOPDSShowsNoServerTotal() {
        let config = ServerConfig(kind: .opds, name: "OPDS", baseURL: URL(string: "http://opds.local/opds")!)
        let client = OPDSClient(config: config, username: nil, password: nil, transport: MockTransport())
        XCTAssertFalse(client.countsServerTotal)
    }

    func testScopeLimitsCategories() async throws {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "http://demo")!),
                                         seriesCount: 90, latency: .zero, categoryScope: ["short"])
        let stats = try await LibraryStats.load(from: server)
        XCTAssertEqual(stats.categories, ["short": 30])
        XCTAssertEqual(stats.totalSeries, 30)
        XCTAssertEqual(stats.categoryCount, 1)
    }

    // MARK: Content filters

    func testFilteredCountsLeaveHiddenSeriesOut() async throws {
        let base = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "http://demo")!),
                                       seriesCount: 90, latency: .zero)
        // Every fifth series is Horror.
        let filtered = ContentFilteredServer.wrapping(base, filter: ContentFilter(hiddenGenres: ["Horror"]))
        let all = try await filtered.seriesCount(in: MangaCategory(id: "all", name: "All Series"))
        XCTAssertEqual(all, 72)
        let short = try await filtered.seriesCount(in: MangaCategory(id: "short", name: "Every Third"))
        XCTAssertEqual(short, 24)
        let stats = try await LibraryStats.load(from: filtered)
        XCTAssertEqual(stats.totalSeries, 72)
        XCTAssertTrue(filtered.categoriesShareSeries, "the wrapper forwards the base's answer")
    }

    func testFilteredCountIgnoresTheServerTotal() async throws {
        // The base claims 100 by total but lists only three, one hidden.
        let base = CountingServer(counts: ["a": 100], listed: ["a": ["1", "2", "3"]], hidden: ["2"])
        let filtered = ContentFilteredServer.wrapping(base, filter: ContentFilter(hiddenGenres: ["X"]))
        let count = try await filtered.seriesCount(in: MangaCategory(id: "a", name: "A"))
        XCTAssertEqual(count, 2)
    }

    func testFilteredCountFailsClosedWhenHiddenIDsFail() async {
        let base = CountingServer(counts: ["a": 100], hiddenFails: true)
        let filtered = ContentFilteredServer.wrapping(base, filter: ContentFilter(hiddenGenres: ["X"]))
        do {
            _ = try await filtered.seriesCount(in: MangaCategory(id: "a", name: "A"))
            XCTFail("expected the count to fail rather than show the unfiltered total")
        } catch {}
    }

    func testFilteredCountIsNilWhenTheCategoryIsTooBigToList() async throws {
        let base = CountingServer(counts: ["a": 100], listed: [:], hidden: ["2"])
        let filtered = ContentFilteredServer.wrapping(base, filter: ContentFilter(hiddenGenres: ["X"]))
        let count = try await filtered.seriesCount(in: MangaCategory(id: "a", name: "A"))
        XCTAssertNil(count)
    }

    // MARK: Listing

    func testListingStopsOnARepeatedPage() async throws {
        let server = RepeatingServer()
        let ids = try await server.listSeriesIDs(in: MangaCategory(id: "a", name: "A"))
        XCTAssertEqual(ids, ["1", "2"])
    }

    func testListingGivesUpPastTheLimit() async throws {
        let server = SampleLibraryServer(config: ServerConfig(kind: .opds, name: "Big", baseURL: URL(string: "http://demo")!),
                                         seriesCount: SeriesListing.maxIDs + 10, latency: .zero)
        let count = try await server.seriesCount(in: MangaCategory(id: "all", name: "All"))
        XCTAssertNil(count)
    }

    func testSummaryLine() {
        XCTAssertEqual(LibraryStats(categories: [:], totalSeries: 128, categoryCount: 3).summary(for: .kavita),
                       "128 series · 3 libraries")
        XCTAssertEqual(LibraryStats(categories: [:], totalSeries: 1, categoryCount: 1).summary(for: .suwayomi),
                       "1 series · 1 category")
        XCTAssertEqual(LibraryStats(categories: [:], totalSeries: nil, categoryCount: 2).summary(for: .opds),
                       "2 sections")
        XCTAssertNil(LibraryStats().summary(for: .freeLibrary))
    }

    func testSeriesLabel() {
        XCTAssertEqual(LibraryStats.seriesLabel(1), "1 series")
        XCTAssertEqual(LibraryStats.seriesLabel(12), "12 series")
        XCTAssertEqual(LibraryStats.seriesLabel(1280), LibraryStats.grouped(1280) + " series")
    }
}

/// Fixed counts per category; `listed` answers `seriesIDs` (missing = too
/// many to list).
private final class CountingServer: MangaServer, @unchecked Sendable {
    let config = ServerConfig(kind: .kavita, name: "Counts", baseURL: URL(string: "http://counts")!)
    let counts: [String: Int]
    let failing: Set<String>
    let listed: [String: [String]]
    let hidden: Set<String>
    let hiddenFails: Bool
    let countsTotal: Bool

    init(counts: [String: Int], failing: Set<String> = [], listed: [String: [String]] = [:],
         hidden: Set<String> = [], hiddenFails: Bool = false, countsTotal: Bool = true) {
        self.counts = counts
        self.failing = failing
        self.listed = listed
        self.hidden = hidden
        self.hiddenFails = hiddenFails
        self.countsTotal = countsTotal
    }

    var countsServerTotal: Bool { countsTotal }
    func validate() async throws -> String { "" }
    func categories() async throws -> [MangaCategory] {
        (Set(counts.keys).union(failing)).sorted().map { MangaCategory(id: $0, name: $0) }
    }
    func seriesCount(in category: MangaCategory) async throws -> Int? {
        if failing.contains(category.id) { throw MangaError.notFound }
        return counts[category.id]
    }
    func seriesIDs(in category: MangaCategory) async throws -> [String]? { listed[category.id] }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        Paged(items: [], hasMore: false)
    }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { [] }
    func search(_ query: String) async throws -> [SeriesSummary] { [] }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { throw MangaError.notFound }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] { [] }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
    func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        if hiddenFails { throw MangaError.notFound }
        return hidden
    }
}

/// Says there's always more but repeats page 1.
private final class RepeatingServer: MangaServer, @unchecked Sendable {
    let config = ServerConfig(kind: .opds, name: "Loop", baseURL: URL(string: "http://loop")!)
    func validate() async throws -> String { "" }
    func categories() async throws -> [MangaCategory] { [] }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        Paged(items: ["1", "2"].map {
            SeriesSummary(ref: SeriesRef(serverID: config.id, seriesID: $0), title: $0, coverURL: nil)
        }, hasMore: true)
    }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { [] }
    func search(_ query: String) async throws -> [SeriesSummary] { [] }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { throw MangaError.notFound }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] { [] }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
}
