import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Search looks in titles, authors and genres, best title match first
/// (John, 2026-11-30). All names here are made up.
final class SearchMatchTests: XCTestCase {
    private func item(_ title: String, _ id: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, seriesID: id),
                      title: title, coverURL: nil)
    }

    func testTitleRank() {
        XCTAssertEqual(SearchMatch.titleRank("Lantern", query: "lantern"), 0)
        XCTAssertEqual(SearchMatch.titleRank("Lantern Road", query: "LANTERN"), 1)
        XCTAssertEqual(SearchMatch.titleRank("The Lantern Road", query: "lantern"), 2)
        XCTAssertEqual(SearchMatch.titleRank("Firelantern", query: "lantern"), 3)
        XCTAssertEqual(SearchMatch.titleRank("Glimmer-lantern", query: "lantern"), 2, "after punctuation is a word start")
        XCTAssertEqual(SearchMatch.titleRank("Café Lumière", query: "lumiere"), 2, "accents don't matter")
        XCTAssertEqual(SearchMatch.titleRank("ＬＡＮＴＥＲＮ", query: "lantern"), 0, "full-width letters match")
        XCTAssertEqual(SearchMatch.titleRank("등불의 길", query: "등불"), 1)
        XCTAssertNil(SearchMatch.titleRank("Harbor", query: "lantern"))
        XCTAssertNil(SearchMatch.titleRank("Harbor", query: "  "))
    }

    /// Korean keeps whole syllables when folded, typed as syllables or as
    /// separate letters (John, 2026-12-09), and still matches titles.
    func testFoldKeepsHangulSyllables() {
        let syllables = "한국"
        XCTAssertEqual(Array(SearchMatch.fold(syllables).unicodeScalars), Array(syllables.unicodeScalars))
        let letters = "\u{1112}\u{1161}\u{11AB}\u{1100}\u{116E}\u{11A8}"
        XCTAssertEqual(Array(SearchMatch.fold(letters).unicodeScalars), Array(syllables.unicodeScalars))
        XCTAssertEqual(SearchMatch.fold("Café Ｌｕｍｉèｒｅ"), "cafe lumiere", "accents and width still fold")
        XCTAssertEqual(SearchMatch.titleRank("한국의 등불", query: letters), 1)
        XCTAssertTrue(SearchMatch.nameMatches("김하늘", query: "하늘"))
    }

    func testGenreNeedsWholeNameOrThreeLetters() {
        XCTAssertTrue(SearchMatch.genreMatches("Romance", query: "romance"))
        XCTAssertTrue(SearchMatch.genreMatches("Romance", query: "rom"))
        XCTAssertFalse(SearchMatch.genreMatches("Romance", query: "ro"), "two letters would pull in every romance")
        XCTAssertFalse(SearchMatch.genreMatches("Chromatic", query: "rom"), "only the start of a genre")
        XCTAssertTrue(SearchMatch.genreMatches("BL", query: "bl"), "a short genre by its whole name")
        XCTAssertTrue(SearchMatch.nameMatches("Hana Sorami", query: "sorami"))
        XCTAssertFalse(SearchMatch.nameMatches("Hana Sorami", query: ""))
    }

    func testRankPutsBestTitleFirstAndKeepsAuthorThenGenreOrder() {
        // A client's order: title matches, then by author, then by genre.
        let found = [item("Firelantern", "1"), item("The Lantern Road", "2"), item("Lantern", "3"),
                     item("Lantern Road", "4"), item("Quiet Tides", "5"), item("Amber Fields", "6")]
        XCTAssertEqual(SearchMatch.rank(found, query: "lantern").map(\.ref.seriesID),
                       ["3", "4", "2", "1", "5", "6"])
    }

    func testRankTiesGoByTitleNumbersInOrder() {
        let found = [item("Lantern 11", "a"), item("Lantern 3", "b"), item("Lantern 2", "c")]
        XCTAssertEqual(SearchMatch.rank(found, query: "lantern").map(\.title), ["Lantern 2", "Lantern 3", "Lantern 11"])
    }

    func testMergeDropsRepeats() {
        let merged = SearchMatch.merge([item("A", "1")], [item("A", "1"), item("B", "2")], [item("B", "2"), item("C", "3")])
        XCTAssertEqual(merged.map(\.ref.seriesID), ["1", "2", "3"])
    }
}

final class KavitaSearchTests: XCTestCase {
    let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
    var mock: MockTransport!

    override func setUp() {
        mock = MockTransport()
        mock.on("POST", "api/Plugin/authenticate", body: #"{"username":"john","token":"jwt-1"}"#)
    }

    func client(_ scope: Set<String>? = nil) -> KavitaClient {
        KavitaClient(config: config, apiKey: "KEY", categoryScope: scope, transport: mock)
    }

    /// Kavita's search lists matching people and genres apart from series;
    /// their series come from FilterV2 (writers or pencillers, genres or tags).
    func testAuthorSearchReturnsTheAuthorsSeries() async throws {
        mock.on("GET", "api/Search/search", body: #"{"series":[],"persons":[{"id":41,"name":"오오하나 소라"}],"genres":[],"tags":[]}"#)
        mock.on("POST", "api/Series/v2", body: #"[{"id":7,"name":"Paper Moons","libraryId":1},{"id":8,"name":"Quiet Tides","libraryId":1}]"#)
        let found = try await client().search("오오하나 소라")
        XCTAssertEqual(found.map(\.title), ["Paper Moons", "Quiet Tides"])
        // Writers and pencillers asked apart, so search can tell the roles apart.
        let statements = mock.requests.filter { $0.url?.path.hasSuffix("api/Series/v2") == true }
            .flatMap { (jsonBody($0)["statements"] as? [[String: Any]]) ?? [] }
        XCTAssertEqual(statements.compactMap { $0["field"] as? Int }.sorted(), [16, 17], "penciller and writer")
        XCTAssertEqual(statements.compactMap { $0["value"] as? String }, ["41", "41"])
        XCTAssertEqual(found.first?.writers, ["오오하나 소라"])
        XCTAssertEqual(found.first?.artists, ["오오하나 소라"])
        let query = try XCTUnwrap(mock.lastRequest(containing: "api/Search/search")?.url?.absoluteString)
        XCTAssertTrue(query.contains("queryString=%EC%98%A4"), "the name goes to Kavita as typed: \(query)")
    }

    func testTitlesThenAuthorThenGenre() async throws {
        mock.on("GET", "api/Search/search", body: loadFixture("kavita-search"))
        mock.routesPeopleAndGenres(people: #"[{"id":2,"name":"Night Kite","libraryId":1},{"id":1,"name":"Ember Gate","libraryId":1}]"#,
                                   genres: #"[{"id":3,"name":"Amber Fields","libraryId":1}]"#)
        let found = try await client().search("ember")
        XCTAssertEqual(found.map(\.title), ["Ember Gate", "Night Kite", "Amber Fields"])
        let genreBody = try XCTUnwrap(mock.requests.last { String(decoding: $0.httpBody ?? Data(), as: UTF8.self).contains("\"field\":18") })
        let statements = try XCTUnwrap(jsonBody(genreBody)["statements"] as? [[String: Any]])
        XCTAssertEqual(statements.count, 1, "the tag \"Em\" is shorter than the query, not a match")
        XCTAssertEqual(statements[0]["value"] as? String, "9,10", "a genre starting with the query matches")
    }

    func testAuthorMatchesRespectLibraryScope() async throws {
        mock.on("GET", "api/Search/search", body: #"{"series":[],"persons":[{"id":5,"name":"Hana Sorami"}]}"#)
        mock.on("POST", "api/Series/v2", body: #"[{"id":2,"name":"Kept","libraryId":3},{"id":4,"name":"Other Library","libraryId":4}]"#)
        let found = try await client(["3"]).search("sorami")
        XCTAssertEqual(found.map(\.title), ["Kept"])
    }

    func testOlderKavitaWithoutPeopleStillFindsTitles() async throws {
        mock.on("GET", "api/Search/search", body: #"{"series":[{"seriesId":1,"name":"Ember Gate","libraryId":1}]}"#)
        let found = try await client().search("ember")
        XCTAssertEqual(found.map(\.title), ["Ember Gate"])
        XCTAssertNil(mock.lastRequest(containing: "api/Series/v2"), "nothing else to ask for")
    }
}

private extension MockTransport {
    /// FilterV2 answers: writer statements (field 17) get `people`, artist
    /// ones (16) none, genre
    /// and tag statements (18, 6) get `genres`.
    func routesPeopleAndGenres(people: String, genres: String) {
        onBody("POST", "api/Series/v2", bodyContains: "\"field\":17", body: people)
        onBody("POST", "api/Series/v2", bodyContains: "\"field\":16", body: "[]")
        onBody("POST", "api/Series/v2", bodyContains: "\"field\":18", body: genres)
    }
}

final class SuwayomiSearchTests: XCTestCase {
    let config = ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: URL(string: "http://suwayomi.local:4567")!)
    var mock: MockTransport!

    override func setUp() {
        mock = MockTransport()
    }

    func client() -> SuwayomiClient {
        SuwayomiClient(config: config, username: nil, password: nil, categoryScope: nil, transport: mock)
    }

    func testAuthorSearchReturnsTheAuthorsSeries() async throws {
        mock.onGraphQL("{title: {includesInsensitive", body: #"{"data":{"mangas":{"nodes":[]}}}"#)
        mock.onGraphQL("{author: {includesInsensitive", body: loadFixture("suwayomi-mangas-by-author"))
        mock.onGraphQL("{genre: {includesInsensitive", body: #"{"data":{"mangas":{"nodes":[]}}}"#)
        let found = try await client().search("오오하나 소라")
        XCTAssertEqual(found.map(\.title), ["Paper Moons", "Quiet Tides"], "author and artist, by title")
        XCTAssertEqual(found.first?.artists, ["오오하나 소라"], "roles kept for artist:")
        XCTAssertNil(found.last?.artists, "no artist named: roles unknown")
        let author = (jsonBody(mock.lastRequest(containing: "{author: {includesInsensitive"))["query"] as? String) ?? ""
        XCTAssertTrue(author.contains("{or: [{author: {includesInsensitive: $q}}, {artist: {includesInsensitive: $q}}]}"), author)
        XCTAssertTrue(author.contains("author artist genre"), author)
    }

    func testGenreMatchesWholeGenreNotPartOfAnother() async throws {
        mock.onGraphQL("{title: {includesInsensitive", body: #"{"data":{"mangas":{"nodes":[{"id":1,"title":"Romance Bureau"}]}}}"#)
        mock.onGraphQL("{author: {includesInsensitive", body: #"{"data":{"mangas":{"nodes":[]}}}"#)
        mock.onGraphQL("{genre: {includesInsensitive", body: loadFixture("suwayomi-mangas-by-genre"))
        let found = try await client().search("rom")
        XCTAssertEqual(found.map(\.title), ["Romance Bureau", "Amber Fields"])
    }

    func testOneLetterSkipsGenresAndOldServersStillAnswer() async throws {
        mock.onGraphQL("{title: {includesInsensitive", body: #"{"data":{"mangas":{"nodes":[{"id":1,"title":"Kite"}]}}}"#)
        // A server whose filter has no author field answers with an error.
        mock.onGraphQL("{author: {includesInsensitive", body: #"{"errors":[{"message":"Field 'author' is not defined"}]}"#)
        let found = try await client().search("k")
        XCTAssertEqual(found.map(\.title), ["Kite"])
        XCTAssertNil(mock.lastRequest(containing: "{genre: {includesInsensitive"))
    }
}

final class CrossServerSearchRankingTests: XCTestCase {
    /// Titles are "Harbor Chronicles 2": the servers look for the words as one piece.
    func testSeveralWordsAreFoundApart() async throws {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "https://demo.invalid")!), latency: .zero)
        func titles(_ query: String, splitsWords: Bool = true) async -> [String] {
            await CrossServerSearch.run(query, on: [server], splitsWords: splitsWords).flatMap(\.series).map(\.title)
        }
        let found = await titles("2 HARBOR")
        XCTAssertTrue(found.contains("Harbor Chronicles 2"))
        XCTAssertTrue(found.allSatisfy { $0.contains("Harbor") && $0.contains("2") }, "\(found)")
        let whole = await titles("Harbor Chronicles 2")
        XCTAssertEqual(whole.first, "Harbor Chronicles 2", "found as it is typed")
        let none = [await titles("\u{201C}harbor 2\u{201D}"), await titles("harbor 2", splitsWords: false), await titles("harbor zzz")]
        XCTAssertEqual(none, [[], [], []])
        let one = try await CrossServerSearch.words(of: "harbor", on: server)
        XCTAssertTrue(one.isEmpty, "one word isn't asked for twice")
    }

    /// Kavita's search stops at 15 series; its libraries' filter doesn't.
    func testKavitaFindsWordsApartWithTheLibraryFilter() async throws {
        let mock = MockTransport()
        mock.on("GET", "api/Search/search", body: #"{"series":[]}"#)
        mock.on("GET", "api/Library/libraries", body: #"[{"id":1,"name":"Manga","type":0},{"id":2,"name":"Hidden","type":0}]"#)
        mock.on("POST", "api/Series/v2", body: #"[{"id":5,"name":"Harbor Chronicles 12","libraryId":1}]"#)
        let server = KavitaClient(config: ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k")!),
                                  apiKey: "KEY", categoryScope: ["1"], transport: mock)
        let results = await CrossServerSearch.run("harbor 12", on: [server])
        XCTAssertEqual(results.flatMap(\.series).map(\.title), ["Harbor Chronicles 12"])
        let filters = mock.requests.filter { $0.url?.path.hasSuffix("api/Series/v2") == true }
        XCTAssertEqual(filters.count, 1, "only the libraries the profile picked")
        let sent = String(decoding: try XCTUnwrap(filters.first?.httpBody), as: UTF8.self)
        XCTAssertTrue(sent.contains("harbor") && sent.contains("\"12\""), sent)
        XCTAssertEqual(mock.requests.filter { $0.url?.path.contains("Search") == true }.count, 1, "the longest word isn't asked for")
    }

    func testEachServersResultsAreRanked() async throws {
        let mock = MockTransport()
        mock.onGraphQL("{title: {includesInsensitive", body: loadFixture("suwayomi-mangas-by-title"))
        mock.onGraphQL("{author: {includesInsensitive", body: #"{"data":{"mangas":{"nodes":[{"id":4,"title":"Amber Fields","author":"Lantern Hollis"}]}}}"#)
        mock.onGraphQL("{genre: {includesInsensitive", body: #"{"data":{"mangas":{"nodes":[]}}}"#)
        let server = SuwayomiClient(config: ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "http://s")!),
                                    username: nil, password: nil, categoryScope: nil, transport: mock)
        let results = await CrossServerSearch.run("lantern", on: [server])
        XCTAssertEqual(results.first?.series.map(\.title), ["Lantern", "The Lantern Road", "Firelantern", "Amber Fields"])
    }
}
