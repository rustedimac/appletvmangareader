import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Fixtures were recorded from a real Stump 0.1.16; titles and people are
/// invented.
final class StumpClientTests: XCTestCase {
    let config = ServerConfig(kind: .stump, name: "Stump", baseURL: URL(string: "http://stump.local:10801")!)
    let library = MangaCategory(id: "lib-comics", name: "Comics")
    var mock: MockTransport!

    override func setUp() {
        mock = MockTransport()
    }

    func client(apiKey: String? = "stump_key", username: String? = nil, password: String? = nil,
                scope: Set<String>? = nil) -> StumpClient {
        StumpClient(config: config, apiKey: apiKey, username: username, password: password,
                    categoryScope: scope, transport: mock)
    }

    func book(_ id: String = "b1", pages: Int = 5, format: ContentFormat? = nil) -> Chapter {
        Chapter(id: id, seriesRef: SeriesRef(serverID: config.id, seriesID: "s1"), title: "x", number: 1,
                pageCount: pages, format: format)
    }

    private func variables(_ text: String) -> [String: Any] {
        jsonBody(mock.lastRequest(containing: text))["variables"] as? [String: Any] ?? [:]
    }

    // MARK: Login

    func testValidateWithAPIKey() async throws {
        mock.onGraphQL("me { username }", body: #"{"data":{"me":{"username":"reader"}}}"#)
        mock.on("POST", "api/v2/version", body: #"{"semver":"0.1.16"}"#)
        let message = try await client(apiKey: " stump_key ").validate()
        XCTAssertEqual(message, "Signed in to Stump 0.1.16 as reader")
        XCTAssertEqual(mock.lastRequest(containing: "graphql")?.value(forHTTPHeaderField: "Authorization"), "Bearer stump_key")
    }

    func testPasswordSignsInOnceAndAgainWhenTheTokenExpires() async throws {
        mock.on("POST", "api/v2/auth/login", body: #"{"accessToken":"token","expiresAt":"2026-12-22T00:00:00Z"}"#)
        mock.onGraphQL("libraries(", body: #"{"data":{"libraries":{"nodes":[]}}}"#)
        let c = client(apiKey: nil, username: "reader", password: "secret")
        _ = try await c.categories()
        _ = try await c.categories()
        let logins = mock.requests.filter { $0.url?.path.hasSuffix("auth/login") == true }
        XCTAssertEqual(logins.count, 1)
        XCTAssertEqual(jsonBody(logins.first)["username"] as? String, "reader")
        XCTAssertEqual(mock.lastRequest(containing: "graphql")?.value(forHTTPHeaderField: "Authorization"), "Bearer token")

        mock.onGraphQL("tags { name }", status: 401, body: "")
        do {
            _ = try await c.contentFacets()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MangaError, .unauthorized)
        }
        XCTAssertEqual(mock.requests.filter { $0.url?.path.hasSuffix("auth/login") == true }.count, 2)
    }

    func testAFileSignsInFirst() async throws {
        mock.on("POST", "api/v2/auth/login", body: #"{"accessToken":"token"}"#)
        let file = try await client(apiKey: nil, username: "reader", password: "secret").download(book(format: .epub))
        XCTAssertEqual(file.request.url?.absoluteString, "http://stump.local:10801/api/v2/media/b1/file")
        XCTAssertEqual(file.request.value(forHTTPHeaderField: "Authorization"), "Bearer token")
    }

    /// Pages, covers and book files sign in again when the login ran out.
    func testPagesAndFilesRenewTheLogin() async throws {
        let stump = ExpiringLogins()
        let c = StumpClient(config: config, apiKey: nil, username: "reader", password: "secret", transport: stump)
        let old = try await c.download(book(format: .epub)).request
        stump.valid = nil
        let server = ContentFilteredServer(base: c, filter: ContentFilter(hiddenGenres: ["Horror"]))
        let cover = try XCTUnwrap(URL(string: "http://stump.local:10801/api/v2/series/s1/thumbnail"))
        let data = try await ImagePipeline(transport: stump, diskDirectory: nil, watchesMemoryPressure: false)
            .encodedData(for: cover, server: server, high: true)
        XCTAssertEqual(data, Data("Bearer 2".utf8))

        stump.valid = nil
        let used = try await c.withBook(book(format: .epub)) { file in
            let (data, response) = try await stump.send(file.request)
            if response.statusCode == 401 { throw MangaError.unauthorized }
            return data
        }
        XCTAssertEqual(used, Data("Bearer 3".utf8))
        let again = try await c.renewLogin(refused: old)
        XCTAssertTrue(again)
        XCTAssertEqual(stump.logins, 3, "already renewed")
        let key = try await client().renewLogin(refused: old)
        XCTAssertFalse(key, "an API key can't be renewed")
    }

    /// Stump's session cookie beats the token, so a shared cookie would let
    /// one profile read as another's user.
    func testNothingUsesCookies() async throws {
        mock.on("POST", "api/v2/auth/login", body: #"{"accessToken":"token"}"#)
        mock.onGraphQL("libraries(", body: #"{"data":{"libraries":{"nodes":[]}}}"#)
        let c = client(apiKey: nil, username: "reader", password: "secret")
        _ = try await c.categories()
        XCTAssertEqual(mock.requests.count, 2)
        XCTAssertTrue(mock.requests.allSatisfy { !$0.httpShouldHandleCookies })
        let image = c.imageRequest(URL(string: "http://stump.local:10801/api/v2/media/b1/thumbnail")!)
        XCTAssertFalse(image.httpShouldHandleCookies)
        XCTAssertEqual(image.value(forHTTPHeaderField: "Authorization"), "Bearer token")
        let other = c.imageRequest(URL(string: "http://elsewhere.example/cover.jpg")!)
        XCTAssertNil(other.value(forHTTPHeaderField: "Authorization"))
    }

    func testNoLoginIsMissingCredential() async {
        do {
            _ = try await client(apiKey: nil).validate()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MangaError, .missingCredential)
        }
    }

    // MARK: Libraries and series

    func testCategoriesAreLibrariesSortedByName() async throws {
        mock.onGraphQL("libraries(", body: #"{"data":{"libraries":{"nodes":[{"id":"m","name":"Manga"},{"id":"c","name":"Comics"}]}}}"#)
        let all = try await client().categories()
        XCTAssertEqual(all.map(\.name), ["Comics", "Manga"])
        let scoped = try await client(scope: ["m"]).categories()
        XCTAssertEqual(scoped.map(\.id), ["m"])
    }

    func testSeriesInLibrary() async throws {
        mock.onGraphQL("series(", body: loadFixture("stump-series-list"))
        let page = try await client().series(in: library, page: 1, pageSize: 1, sort: .recentlyAdded,
                                             filter: LibraryFilter(statuses: [.ongoing], readProgress: .unfinished))
        XCTAssertTrue(page.hasMore, "page 1 of 2")
        let first = try XCTUnwrap(page.items.first)
        XCTAssertEqual(first.title, "Lantern Courier")
        XCTAssertEqual(first.chapterCount, 3)
        XCTAssertEqual(first.unreadCount, 2)
        XCTAssertEqual(first.countUnit, .book)
        XCTAssertEqual(first.authors, ["Fixture Author", "Fixture Artist"], "from its first book")
        XCTAssertEqual(first.artists, ["Fixture Artist"])
        XCTAssertEqual(first.serverReadingStyle, .rightToLeft)
        XCTAssertNotNil(first.serverAddedAt)
        XCTAssertEqual(first.coverURL?.absoluteString,
                       "http://stump.local:10801/api/v2/series/\(first.ref.seriesID)/thumbnail")

        XCTAssertNotNil(mock.lastRequest(containing: "field: CREATED_AT, direction: DESC"))
        let filter = try XCTUnwrap(variables("series(")["filter"] as? [String: [String: Any]])
        XCTAssertEqual(filter["libraryId"]?["eq"] as? String, "lib-comics")
        XCTAssertEqual(filter["readingStatus"]?["isAnyOf"] as? [String], ["NOT_STARTED", "READING"])
        XCTAssertEqual((filter["metadata"]?["status"] as? [String: Any])?["likeAnyOf"] as? [String], ["continuing", "ongoing"])

        _ = try await client().series(in: library, page: 1, pageSize: 1, sort: .oldestAdded, filter: .empty)
        XCTAssertNotNil(mock.lastRequest(containing: "field: CREATED_AT, direction: ASC"))
    }

    func testContinueReadingIsOneRowPerSeriesInScope() async throws {
        mock.onGraphQL("keepReading(", body: """
        {"data":{"keepReading":{"nodes":[
          {"readProgress":{"updatedAt":"2026-12-21T10:00:00Z"},"series":{"id":"a","resolvedName":"A","libraryId":"m"}},
          {"readProgress":{"updatedAt":"2026-12-20T10:00:00Z"},"series":{"id":"a","resolvedName":"A","libraryId":"m"}},
          {"readProgress":{"updatedAt":"2026-12-19T10:00:00Z"},"series":{"id":"b","resolvedName":"B","libraryId":"c"}}
        ]}}}
        """)
        let all = try await client().feed(.continueReading, limit: 10)
        XCTAssertEqual(all.map(\.title), ["A", "B"])
        XCTAssertEqual(all.first?.feedDate, DateParsing.parse("2026-12-21T10:00:00Z"))
        let scoped = try await client(scope: ["c"]).feed(.continueReading, limit: 10)
        XCTAssertEqual(scoped.map(\.title), ["B"])
    }

    func testSearchFindsTitlesAndPeopleInScope() async throws {
        mock.onGraphQL("$people", body: """
        {"data":{"series":{"nodes":[{"id":"a","resolvedName":"A","libraryId":"m"}]},
                 "media":{"nodes":[{"series":{"id":"b","resolvedName":"B","libraryId":"m"}},
                                   {"series":{"id":"a","resolvedName":"A","libraryId":"m"}}]}}}
        """)
        let found = try await client(scope: ["m"]).search(" lantern ")
        XCTAssertEqual(found.map(\.title), ["A", "B"])
        let sent = variables("$people")
        XCTAssertNotNil((sent["people"] as? [String: Any])?["series"], "people's books only in the imported libraries")
        let blank = try await client().search("  ")
        XCTAssertTrue(blank.isEmpty)
    }

    func testSeriesDetail() async throws {
        mock.onGraphQL("seriesById(", body: loadFixture("stump-series-detail"))
        let detail = try await client().seriesDetail("s1")
        XCTAssertEqual(detail.summary.title, "Lantern Courier")
        XCTAssertEqual(detail.synopsis, "A courier carries a lantern across town.")
        XCTAssertEqual(detail.status, "Ongoing", "series.json says Continuing")
        XCTAssertEqual(Set(detail.genres), ["Adventure", "Drama", "Horror"], "from its books")
        XCTAssertEqual(detail.ageRating, .mature17Plus, "the highest of its books")
        XCTAssertEqual(detail.writers, ["Fixture Author"])
        XCTAssertEqual(detail.artists, ["Fixture Artist"])
        XCTAssertEqual(detail.placement?.categories, ["Comics"])

        XCTAssertEqual(detail.chapters.map(\.title), ["The First Delivery", "Night Market", "Rain on the Bridge"])
        XCTAssertEqual(detail.chapters.map(\.isRead), [true, false, false])
        XCTAssertEqual(detail.chapters.map(\.lastPageRead), [4, 2, 0], "Stump's page 3 is index 2")
        XCTAssertEqual(detail.chapters.map { $0.lastReadAt != nil }, [true, true, false])
        XCTAssertEqual(detail.chapters.map(\.chapterNumber), [1, 2, 3])
        XCTAssertFalse(detail.chapters.contains { $0.addedAt == nil }, "when Stump found it, for new chapters")
    }

    func testChaptersLeaveOutMissingFilesAndKeepABooksSection() {
        let books = [
            StumpMedia(id: "gone", status: "MISSING", seriesPosition: 1),
            StumpMedia(id: "epub", extension: "epub", pages: 3, seriesPosition: 3,
                       readProgress: .init(locator: .init(locations: .init(fragments: ["section=7"])))),
            StumpMedia(id: "dnf", extension: "pdf", pages: 9, seriesPosition: 2, readHistory: [.init(dnf: true)]),
        ]
        let chapters = StumpClient.chapters(from: books, seriesRef: SeriesRef(serverID: config.id, seriesID: "s"))
        XCTAssertEqual(chapters.map(\.id), ["dnf", "epub"])
        XCTAssertEqual(chapters.map(\.format), [.pdf, .epub])
        XCTAssertEqual(chapters.map(\.isRead), [false, false])
        XCTAssertEqual(chapters[1].lastPageRead, 7, "sections aren't Stump's pages")
    }

    // MARK: Pages and progress

    func testPagesAreOneBasedWithSizesOnceAnalyzed() async throws {
        mock.onGraphQL("mediaById(", body: """
        {"data":{"mediaById":{"pages":2,"analysisData":{"dimensions":[{"width":800,"height":1200},{"width":1600,"height":1200}]}}}}
        """)
        let pages = try await client().pages(for: book())
        XCTAssertEqual(pages.map(\.url.absoluteString), ["http://stump.local:10801/api/v2/media/b1/page/1",
                                                         "http://stump.local:10801/api/v2/media/b1/page/2"])
        XCTAssertEqual(pages.map(\.size?.isWide), [false, true])
    }

    func testSaveProgressNeverFinishesABookByAccident() async throws {
        mock.onGraphQL("MediaProgress(", body: #"{"data":{"updateMediaProgress":{"id":1}}}"#)
        func sentPage() -> Int? {
            ((variables("updateMediaProgress")["input"] as? [String: Any])?["paged"] as? [String: Any])?["page"] as? Int
        }
        try await client().saveProgress(chapter: book(), libraryID: nil, page: 2, completed: false)
        XCTAssertEqual(sentPage(), 3)
        try await client().saveProgress(chapter: book(), libraryID: nil, page: 4, completed: false)
        XCTAssertEqual(sentPage(), 4, "Stump finishes a book sent its last page")
        try await client().saveProgress(chapter: book(), libraryID: nil, page: 4, completed: true)
        XCTAssertEqual(variables("finishMediaProgress")["id"] as? String, "b1")
    }

    func testMarkSeriesUnreadClearsBooksInProgressToo() async throws {
        mock.onGraphQL("media(", body: #"{"data":{"media":{"nodes":[{"id":"b2"}]}}}"#)
        mock.onGraphQL("mutation", body: #"{"data":{}}"#)
        try await client().markSeriesUnread("s1")
        XCTAssertEqual(variables("clearMediaProgress")["id"] as? String, "b2")
        XCTAssertEqual(variables("clearSeriesReadingHistory")["id"] as? String, "s1")
    }

    // MARK: Content filters

    func testHiddenSeriesUseTheirBooksGenresTagsAndAges() async throws {
        mock.onGraphQL("series(", body: """
        {"data":{"series":{"nodes":[
          {"id":"a","tags":[],"media":[{"tags":[],"metadata":null},{"tags":[],"metadata":{"genres":["horror"],"ageRating":null}}]},
          {"id":"b","tags":[],"media":[{"tags":[{"name":"gore"}],"metadata":{"genres":[],"ageRating":10}}]},
          {"id":"c","tags":[],"media":[{"tags":[],"metadata":{"genres":[],"ageRating":10}},{"tags":[],"metadata":{"genres":[],"ageRating":18}}]},
          {"id":"d","tags":[],"media":[]}
        ]}}}
        """)
        let genre = try await client().hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["Horror"]))
        XCTAssertEqual(genre, ["a"])
        let tag = try await client().hiddenSeriesIDs(for: ContentFilter(hiddenTags: ["Gore"]))
        XCTAssertEqual(tag, ["b"])
        let teen = try await client().hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(teen, ["c"], "its oldest book counts; unrated series stay unless asked")
    }

    /// An answer with a failed field must not pass as "nothing to hide".
    func testAPartialAnswerFailsTheFilter() async {
        mock.onGraphQL("series(", body: #"{"data":{"series":{"nodes":[{"id":"a","metadata":null}]}},"errors":[{"message":"boom"}]}"#)
        do {
            _ = try await client().hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["Horror"]))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MangaError, .graphQL(["boom"]))
        }
    }

    // MARK: Server form

    func testDraftTakesAPIKeyOrUsernameAndPassword() {
        var d = ServerDraft(kind: .stump, address: "stump.local:10801/api/graphql")
        XCTAssertEqual(d.resolvedURL?.absoluteString, "http://stump.local:10801")
        XCTAssertEqual(ServerDraft.SignInMethod.choices(for: .stump), [.apiKey, .password])
        XCTAssertEqual(ServerDraft.SignInMethod.password.title(for: .stump), "Username & Password")
        XCTAssertEqual(d.validationMessage, "Enter the API key from Stump → Settings → API Keys.")
        d.apiKey = " stump_key "
        XCTAssertEqual(d.credential, ServerCredential(apiKey: "stump_key"))
        d.komgaMethod = .password
        XCTAssertEqual(d.validationMessage, "Enter both your Stump username and password.")
        d.username = "reader"
        d.password = "secret"
        XCTAssertTrue(d.isValid)
        XCTAssertEqual(d.credential, ServerCredential(username: "reader", password: "secret"))
    }
}

/// Gives a new token at each sign-in, and answers other requests with the
/// token they carry, or 401 when it isn't `valid`.
private final class ExpiringLogins: HTTPTransport, @unchecked Sendable {
    var logins = 0
    var valid: String?

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var (body, status) = ("", 401)
        let token = request.value(forHTTPHeaderField: "Authorization")
        if request.url?.path.hasSuffix("auth/login") == true {
            logins += 1
            valid = "Bearer \(logins)"
            (body, status) = (#"{"accessToken":"\#(logins)"}"#, 200)
        } else if let token, token == valid {
            (body, status) = (token, 200)
        }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
