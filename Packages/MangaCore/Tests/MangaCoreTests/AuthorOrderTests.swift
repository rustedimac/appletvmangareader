import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// The Author library sort (`AuthorOrder`), the author line text, the
/// Favorites Author key, and where each server's authors come from.
/// Titles and names are generated.
final class AuthorOrderTests: XCTestCase {
    let server = UUID()

    func series(_ id: Int, _ title: String, _ authors: [String]?) -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: server, seriesID: String(id)), title: title, coverURL: nil)
        s.authors = authors
        return s
    }

    func testSortsByFirstAuthorThenTitleWithNoAuthorLast() {
        let list = [
            series(1, "Zeta Tale", ["Bryn Oak"]),
            series(2, "Alpha Tale", nil),
            series(3, "Beta Tale", ["Ada Quill", "Bryn Oak"]),
            series(4, "Gamma Tale", ["bryn oak"]),
            series(5, "Delta Tale", []),
            series(6, "Echo Tale", ["  "]),
        ]
        let sorted = AuthorOrder.sorted(list).map(\.title)
        // Ada, then Bryn's two by title (case ignored), then no author by title.
        XCTAssertEqual(sorted, ["Beta Tale", "Gamma Tale", "Zeta Tale", "Alpha Tale", "Delta Tale", "Echo Tale"])
    }

    func testArrayLibrarySortUsesAuthorOrder() {
        let list = [series(1, "B", ["Yu Ren"]), series(2, "A", ["Ana Lis"])]
        XCTAssertEqual(list.sorted(by: .authorAscending).map(\.title), ["A", "B"])
        XCTAssertTrue(LibrarySort.authorAscending.isLocalOrder)
        XCTAssertFalse(LibrarySort.authorAscending.isTitleOrder)
        XCTAssertEqual(LibrarySort.authorAscending.title, "Author A–Z")
    }

    func testLoadPagesFillsAuthorsThenSorts() async throws {
        let all = [series(1, "A", nil), series(2, "B", ["Ana Lis"]), series(3, "C", nil)]
        var fetched: [Int] = []
        let result = try await AuthorOrder.load(pageSize: 2) { page, size in
            fetched.append(page)
            let start = (page - 1) * size
            let items = Array(all[start..<min(all.count, start + size)])
            return Paged(items: items, hasMore: start + size < all.count)
        } fill: { list in
            list.map { s in
                var s = s
                if s.ref.seriesID == "3" { s.authors = ["Aaron Bel"] }
                return s
            }
        }
        XCTAssertEqual(fetched, [1, 2])
        XCTAssertEqual(result.series.map(\.title), ["C", "B", "A"])
        XCTAssertFalse(result.truncated)
    }

    func testFailedFillStillSortsWhatIsKnown() async throws {
        struct Boom: Error {}
        let result = try await AuthorOrder.load { _, _ in
            Paged(items: [self.series(1, "A", nil), self.series(2, "B", ["Ana Lis"])], hasMore: false)
        } fill: { _ in throw Boom() }
        XCTAssertEqual(result.series.map(\.title), ["B", "A"])
    }

    func testAuthorLine() {
        XCTAssertEqual(series(1, "A", ["Ana Lis", " Yu Ren "]).authorLine, "Ana Lis, Yu Ren")
        XCTAssertNil(series(1, "A", []).authorLine)
        XCTAssertNil(series(1, "A", nil).authorLine)
    }

    func testCountFillsAuthorsOnlyWhenTheListingLeftThemOut() {
        let count = SeriesCount(count: 3, authors: ["Ana Lis"])
        XCTAssertEqual(series(1, "A", nil).withCount(count).authors, ["Ana Lis"])
        XCTAssertEqual(series(1, "A", ["Yu Ren"]).withCount(count).authors, ["Yu Ren"])
    }

    func testFavoritesAuthorKeyPutsNoAuthorLastBothWays() {
        let now = Date()
        let favorites = [
            Favorite(series: series(1, "One", ["Yu Ren"]), addedAt: now),
            Favorite(series: series(2, "Two", nil), addedAt: now),
            Favorite(series: series(3, "Three", ["Ana Lis"]), addedAt: now),
        ]
        let up = FavoritesSort(key: .author, ascending: true)
            .sorted(favorites, lastRead: { _ in nil }, serverName: { _ in "" })
        XCTAssertEqual(up.map(\.series.title), ["Three", "One", "Two"])
        let down = FavoritesSort(key: .author, ascending: false)
            .sorted(favorites, lastRead: { _ in nil }, serverName: { _ in "" })
        XCTAssertEqual(down.map(\.series.title), ["One", "Three", "Two"])
        XCTAssertEqual(FavoritesSort.default.selecting(.author), FavoritesSort(key: .author, ascending: true))
    }

    func testBrowsePreferencesShowsAuthorDefaultsOnAndSavesOnlyWhenOff() throws {
        let on = BrowsePreferences()
        XCTAssertTrue(on.showsAuthor)
        let onJSON = String(decoding: try JSONEncoder().encode(on), as: UTF8.self)
        XCTAssertFalse(onJSON.contains("showsAuthor"), onJSON)
        var off = on
        off.showsAuthor = false
        let decoded = try JSONDecoder().decode(BrowsePreferences.self, from: JSONEncoder().encode(off))
        XCTAssertFalse(decoded.showsAuthor)
        XCTAssertTrue(try JSONDecoder().decode(BrowsePreferences.self, from: Data("{}".utf8)).showsAuthor)
    }

    // MARK: Servers

    func testKavitaCountReadsChapterWriters() throws {
        let json = #"""
        [{"id":1,"minNumber":1,"chapters":[{"id":10,"minNumber":1,"pages":20,"writers":[{"name":"Ana Lis"},{"name":"Yu Ren"}]},
                                           {"id":11,"minNumber":2,"pages":20,"writers":[{"name":"ana lis"}]}]},
         {"id":2,"minNumber":2,"chapters":[{"id":12,"minNumber":3,"pages":20}]}]
        """#
        let volumes = try JSONDecoder().decode([KavitaVolumeDTO].self, from: Data(json.utf8))
        XCTAssertEqual(KavitaClient.writers(volumes), ["Ana Lis", "Yu Ren"])
        XCTAssertEqual(KavitaClient.writers([]), [])
    }

    func testKavitaWithAuthorsAsksOnceForEachWriter() async throws {
        let mock = MockTransport()
        let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
        let client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        // 0.8: people without roles, writers from people-by-role.
        mock.on("GET", "api/Metadata/people?", body: #"[{"id":11,"name":"Ana Lis"},{"id":12,"name":"Yu Ren"},{"id":13,"name":"Colorist Person"}]"#)
        mock.on("GET", "api/Metadata/people-by-role", body: #"[{"id":11,"name":"Ana Lis"},{"id":12,"name":"Yu Ren"},{"id":99,"name":"Elsewhere"}]"#)
        mock.onBody("POST", "api/Series/v2", bodyContains: #""value":"11""#, body: #"[{"id":5,"name":"Five"},{"id":6,"name":"Six"}]"#)
        mock.onBody("POST", "api/Series/v2", bodyContains: #""value":"12""#, body: #"[{"id":6,"name":"Six"}]"#)
        let category = MangaCategory(id: "1", name: "Manga")
        let list = [5, 6, 7].map { id -> SeriesSummary in
            SeriesSummary(ref: SeriesRef(serverID: config.id, seriesID: String(id)), title: "T\(id)", coverURL: nil)
        }
        let filled = try await client.withAuthors(list, in: category)
        XCTAssertEqual(filled.map(\.authors), [["Ana Lis"], ["Ana Lis", "Yu Ren"], []])
        let writerQueries = mock.requests.filter { $0.url?.absoluteString.contains("api/Series/v2") == true }
        XCTAssertEqual(writerQueries.count, 2, "one query per writer in the library, none for the colorist")
        let body = jsonBody(writerQueries.first)
        let statements = try XCTUnwrap(body["statements"] as? [[String: Any]])
        XCTAssertEqual(statements.compactMap { $0["field"] as? Int }.sorted(), [KavitaFilterV2.Field.writers, KavitaFilterV2.Field.libraries].sorted())
    }

    func testKavitaWithAuthorsSkipsCallsWhenEverySeriesKnows() async throws {
        let mock = MockTransport()
        let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
        let client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        let known = [series(1, "A", ["Ana Lis"])]
        _ = try await client.withAuthors(known, in: MangaCategory(id: "1", name: "Manga"))
        XCTAssertTrue(mock.requests.isEmpty)
    }

    func testSuwayomiAuthorThenDistinctArtist() throws {
        let both = try JSONDecoder().decode(SuwayomiMangaDTO.self, from: Data(#"{"id":1,"title":"T","author":"Ana Lis","artist":"Yu Ren"}"#.utf8))
        XCTAssertEqual(both.authors, ["Ana Lis", "Yu Ren"])
        let same = try JSONDecoder().decode(SuwayomiMangaDTO.self, from: Data(#"{"id":1,"title":"T","author":"Ana Lis","artist":"ana lis"}"#.utf8))
        XCTAssertEqual(same.authors, ["Ana Lis"])
        let none = try JSONDecoder().decode(SuwayomiMangaDTO.self, from: Data(#"{"id":1,"title":"T","author":""}"#.utf8))
        XCTAssertEqual(none.authors, [])
        XCTAssertTrue(SuwayomiMangaDTO.fields.contains("author artist"))
    }

    func testDemoVariedAuthors() {
        defer { SampleLibraryServer.variedAuthors = false }
        XCTAssertEqual(SampleLibraryServer.authors(for: 13), ["Demo Author"])
        SampleLibraryServer.variedAuthors = true
        XCTAssertEqual(SampleLibraryServer.authors(for: 13), [])
        XCTAssertEqual(SampleLibraryServer.authors(for: 1).count, 1)
        XCTAssertNotEqual(SampleLibraryServer.authors(for: 1), ["Demo Author"])
    }

    /// A feed whose next link points back at itself repeats the same page:
    /// loading stops after a page with nothing new instead of looping.
    func testWholeCategoryStopsWhenAPageRepeats() async throws {
        var calls = 0
        let result = try await WholeCategory.load(maxItems: 500, pageSize: 2) { _, _ in
            calls += 1
            return Paged(items: [self.series(1, "A", nil), self.series(2, "B", nil)], hasMore: true)
        }
        XCTAssertEqual(result.series.map(\.title), ["A", "B"])
        XCTAssertEqual(calls, 2)
    }
}
