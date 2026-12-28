import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

final class SuwayomiClientTests: XCTestCase {
    let config = ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: URL(string: "http://suwayomi.local:4567/")!)
    var mock: MockTransport!
    var client: SuwayomiClient!

    override func setUp() {
        mock = MockTransport()
        client = SuwayomiClient(config: config, username: nil, password: nil, transport: mock)
    }

    /// A partial GraphQL answer (one field failed, the rest decoded) is
    /// used, not thrown away.
    func testPartialGraphQLAnswerIsKept() async throws {
        struct Answer: Decodable { var ok: Int? }
        mock.on("POST", "api/graphql", body: #"{"data":{"ok":1},"errors":[{"message":"source down"}]}"#)
        let answer: Answer = try await client.rawGraphQL("{ ok }", variables: [:], client: client.http)
        XCTAssertEqual(answer.ok, 1)
    }

    func testValidate() async throws {
        mock.onGraphQL("aboutServer", body: #"{"data":{"aboutServer":{"name":"Suwayomi-Server","version":"v2.4.2366"}}}"#)
        let s = try await client.validate()
        XCTAssertEqual(s, "Connected to Suwayomi-Server v2.4.2366")
        XCTAssertNil(mock.requests.last?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(mock.requests.last?.url?.absoluteString, "http://suwayomi.local:4567/api/graphql")
    }

    func testBasicAuthHeader() async throws {
        let c = SuwayomiClient(config: config, username: "john", password: "pw", transport: mock)
        mock.onGraphQL("aboutServer", body: #"{"data":{"aboutServer":{"name":"S","version":"1"}}}"#)
        _ = try await c.validate()
        XCTAssertEqual(mock.requests.last?.value(forHTTPHeaderField: "Authorization"), "Basic am9objpwdw==")
        let img = c.imageRequest(URL(string: "http://suwayomi.local:4567/api/v1/manga/1/thumbnail")!)
        XCTAssertEqual(img.value(forHTTPHeaderField: "Authorization"), "Basic am9objpwdw==")
        let elsewhere = c.imageRequest(URL(string: "https://cdn.example/thumb.jpg")!)
        XCTAssertNil(elsewhere.value(forHTTPHeaderField: "Authorization"), "the login never goes to another host")
    }

    func testGraphQLErrorsSurface() async {
        mock.onGraphQL("categories", body: #"{"data":null,"errors":[{"message":"boom"}]}"#)
        do {
            _ = try await client.categories()
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? MangaError, .graphQL(["boom"]))
        }
    }

    func testCategoriesSorted() async throws {
        mock.onGraphQL("categories", body: #"{"data":{"categories":{"nodes":[{"id":2,"name":"Reading","order":2},{"id":0,"name":"Default","order":0},{"id":1,"name":"Webtoon","order":1}]}}}"#)
        let cats = try await client.categories()
        XCTAssertEqual(cats.map(\.name), ["Default", "Webtoon", "Reading"])
    }

    func testCategorySeriesPagedClientSide() async throws {
        mock.onGraphQL("category(id", body: loadFixture("suwayomi-category-mangas"))
        let cat = MangaCategory(id: "1", name: "Manga")
        let p1 = try await client.series(in: cat, page: 1, pageSize: 1)
        XCTAssertEqual(p1.items.map(\.title), ["Lantern Courier"])
        XCTAssertTrue(p1.hasMore)
        XCTAssertEqual(p1.items[0].coverURL?.absoluteString, "http://suwayomi.local:4567/api/v1/manga/1/thumbnail")
        let p2 = try await client.series(in: cat, page: 2, pageSize: 1)
        XCTAssertEqual(p2.items.map(\.title), ["Paper Moon Post"])
        XCTAssertFalse(p2.hasMore)
        let p3 = try await client.series(in: cat, page: 3, pageSize: 1)
        XCTAssertTrue(p3.items.isEmpty)
        let vars = jsonBody(mock.lastRequest(containing: "category(id"))["variables"] as? [String: Any]
        XCTAssertEqual(vars?["id"] as? Int, 1)
    }

    func testTypedWordsDontFetchTheCategoryAgain() async throws {
        mock.onGraphQL("category(id", body: loadFixture("suwayomi-category-mangas"))
        let cat = MangaCategory(id: "1", name: "Manga")
        var filter = LibraryFilter()
        for (words, found) in [("lan", ["Lantern Courier"]), ("moon", ["Paper Moon Post"])] {
            filter.title = words
            let page = try await client.series(in: cat, page: 1, pageSize: 10, sort: .default, filter: filter)
            XCTAssertEqual(page.items.map(\.title), found)
        }
        XCTAssertEqual(mock.requests.count, 1)
    }

    func testChapterFeedsDedupeAndFilterUnread() async throws {
        mock.onGraphQL("LAST_READ_AT", body: loadFixture("suwayomi-chapters-last-read"))
        mock.onGraphQL("FETCHED_AT", body: loadFixture("suwayomi-chapters-fetched"))
        let reading = try await client.feed(.continueReading, limit: 10)
        XCTAssertEqual(reading.map(\.title), ["A", "B"])
        let updated = try await client.feed(.recentlyUpdated, limit: 1)
        XCTAssertEqual(updated.map(\.title), ["Fresh"])
    }

    func testContinueReadingSkipsFinishedSeries() async throws {
        // HOM-10: a series with every chapter read doesn't take a place.
        mock.onGraphQL("LAST_READ_AT", body: loadFixture("suwayomi-chapters-last-read-counts"))
        let reading = try await client.feed(.continueReading, limit: 2)
        XCTAssertEqual(reading.map(\.title), ["Reading", "No Counts"])
    }

    /// Marking a series unread stamps every chapter as just read; those
    /// aren't being read.
    func testContinueReadingAsksForStartedChaptersOnly() async throws {
        mock.onGraphQL("LAST_READ_AT", body: #"{"data":{"chapters":{"nodes":[]}}}"#)
        mock.onGraphQL("FETCHED_AT", body: #"{"data":{"chapters":{"nodes":[]}}}"#)
        let started = "not: {isRead: {equalTo: false}, lastPageRead: {equalTo: 0}}"
        func query(_ order: String) -> String { jsonBody(mock.lastRequest(containing: order))["query"] as? String ?? "" }
        _ = try await client.feed(.continueReading, limit: 20)
        XCTAssertTrue(query("LAST_READ_AT").contains(started), query("LAST_READ_AT"))
        _ = try await client.feed(.recentlyUpdated, limit: 20)
        XCTAssertTrue(query("FETCHED_AT").contains("inLibrary"))
        XCTAssertFalse(query("FETCHED_AT").contains("not:"), "new chapters are unread")
    }

    func testNewlyAddedQuery() async throws {
        mock.onGraphQL("IN_LIBRARY_AT", body: #"{"data":{"mangas":{"nodes":[{"id":9,"title":"New One","chapters":{"totalCount":42}},{"id":10,"title":"Older"}]}}}"#)
        let items = try await client.feed(.newlyAdded, limit: 5)
        XCTAssertEqual(items.map(\.title), ["New One", "Older"])
        XCTAssertEqual(items.map(\.chapterCount), [42, nil], "home rows carry the chapter count")
    }

    func testSeriesDetailChapterOrder() async throws {
        // sourceOrder ascending is oldest first here; numbers confirm it.
        mock.onGraphQL("manga(id", body: loadFixture("suwayomi-manga-detail"))
        let d = try await client.seriesDetail("4")
        XCTAssertEqual(d.chapters.map(\.id), ["11", "12"])
        XCTAssertEqual(d.chapters[1].pageCount, 0) // -1 means "not fetched yet"
        XCTAssertEqual(d.chapters[1].lastPageRead, 3)
        XCTAssertEqual(d.chapters[0].updatedAt, Date(timeIntervalSince1970: 1_690_000_000))
        XCTAssertEqual(d.chapters[1].addedAt, Date(timeIntervalSince1970: 1_700_500_000), "when Suwayomi found it, in seconds")
        XCTAssertEqual(d.authors, ["Fixture Author", "Fixture Artist"])
        XCTAssertEqual(d.status, "Ongoing")
        XCTAssertEqual(d.continueChapter?.id, "12")
    }

    func testChaptersCarryScanlatorAndNumber() async throws {
        // Two releases of chapter 1 from different groups, plus a bonus with no number.
        mock.onGraphQL("manga(id", body: loadFixture("suwayomi-manga-scanlators"))
        let d = try await client.seriesDetail("4")
        func chapter(_ id: String) -> Chapter? { d.chapters.first { $0.id == id } }
        XCTAssertEqual(chapter("21")?.group, "Alpha Scans")
        XCTAssertEqual(chapter("21")?.chapterNumber, 1)
        XCTAssertEqual(chapter("22")?.group, "Beta Team")
        XCTAssertEqual(chapter("22")?.chapterNumber, 1)
        XCTAssertNil(chapter("23")?.group)
        XCTAssertNil(chapter("23")?.chapterNumber, "-1 means no number")
    }

    func testChapterOrderReversedWhenSourceIsNewestFirst() {
        let ref = SeriesRef(serverID: config.id, seriesID: "1")
        let nodes = [
            SuwayomiChapterDTO(id: 1, name: "Ch 3", chapterNumber: 3, sourceOrder: 0),
            SuwayomiChapterDTO(id: 2, name: "Ch 2", chapterNumber: 2, sourceOrder: 1),
            SuwayomiChapterDTO(id: 3, name: "Ch 1", chapterNumber: 1, sourceOrder: 2),
        ]
        XCTAssertEqual(SuwayomiClient.chapters(from: nodes, seriesRef: ref).map(\.title), ["Ch 1", "Ch 2", "Ch 3"])
    }

    func testPagesResolveRelativeURLs() async throws {
        mock.onGraphQL("fetchChapterPages", body: #"{"data":{"fetchChapterPages":{"pages":["/api/v1/manga/4/chapter/1/page/0","/api/v1/manga/4/chapter/1/page/1"]}}}"#)
        let ref = SeriesRef(serverID: config.id, seriesID: "4")
        let pages = try await client.pages(for: Chapter(id: "11", seriesRef: ref, title: "1", number: 1, pageCount: 0))
        XCTAssertEqual(pages.map(\.url.absoluteString), [
            "http://suwayomi.local:4567/api/v1/manga/4/chapter/1/page/0",
            "http://suwayomi.local:4567/api/v1/manga/4/chapter/1/page/1",
        ])
        XCTAssertEqual(pages.map(\.index), [0, 1])
        XCTAssertNil(pages[0].size)
    }

    /// A tile gets a first page only when Suwayomi has the chapter on disk,
    /// addressed by `sourceOrder`, not by reading order.
    func testChapterCoverOnlyForDownloadedChapters() async throws {
        mock.onGraphQL("manga(id", body: """
        {"data":{"manga":{"id":4,"title":"Fixture Series","chapters":{"nodes":[
           {"id":31,"name":"Chapter 1","chapterNumber":1,"sourceOrder":7,"isDownloaded":true},
           {"id":32,"name":"Chapter 2","chapterNumber":2,"sourceOrder":8,"isDownloaded":false},
           {"id":33,"name":"Chapter 3","chapterNumber":3,"sourceOrder":9}
         ]}}}}
        """)
        let chapters = try await client.seriesDetail("4").chapters
        XCTAssertTrue(SuwayomiChapterDTO.fields.contains("isDownloaded"))
        var covers: [String?] = []
        for chapter in chapters { covers.append(await client.chapterCoverURL(for: chapter)?.absoluteString) }
        XCTAssertEqual(covers, ["http://suwayomi.local:4567/api/v1/manga/4/chapter/7/page/0#tile-31", nil, nil])
    }

    /// A bookmark's picture: the page list can change the read page (KOReader
    /// sync), so it isn't asked for, through the app's wrappers too.
    func testOnePageMakesNoPageListRequest() async throws {
        let ref = SeriesRef(serverID: config.id, seriesID: "4")
        var chapter = Chapter(id: "31", seriesRef: ref, title: "1", number: 1, pageCount: 10)
        chapter.sourceOrder = 7
        chapter.isDownloaded = true
        let filtered = ContentFilteredServer(base: client, filter: ContentFilter())
        let app = OfflineServer(base: filtered) { _ in nil }
        let page = try await app.page(3, of: chapter)
        XCTAssertEqual(page?.url.absoluteString, "http://suwayomi.local:4567/api/v1/manga/4/chapter/7/page/3")
        chapter.isDownloaded = false
        let notThere = try await app.page(3, of: chapter)
        XCTAssertNil(notThere, "Suwayomi would fetch it from the source site")
        XCTAssertTrue(mock.requests.isEmpty)
    }

    /// The Mac's Quick Look: the series and one page, asked for without a write.
    func testALookWritesNothing() async throws {
        mock.onGraphQL("manga(id", body: loadFixture("suwayomi-manga-detail"))
        let detail = try await client.seriesDetail("4")
        for chapter in detail.chapters { _ = try await client.page(3, of: chapter) }
        XCTAssertFalse(mock.requests.isEmpty)
        for request in mock.requests {
            let query = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            XCTAssertFalse(query.contains("mutation"), query)
        }
    }

    func testSaveProgressMutation() async throws {
        mock.onGraphQL("updateChapter", body: #"{"data":{"updateChapter":{"clientMutationId":null}}}"#)
        let ref = SeriesRef(serverID: config.id, seriesID: "4")
        try await client.saveProgress(chapter: Chapter(id: "11", seriesRef: ref, title: "1", number: 1, pageCount: 10),
                                      libraryID: nil, page: 7, completed: true)
        let vars = jsonBody(mock.lastRequest(containing: "updateChapter"))["variables"] as? [String: Any]
        XCTAssertEqual(vars?["id"] as? Int, 11)
        XCTAssertEqual(vars?["page"] as? Int, 7)
        XCTAssertEqual(vars?["read"] as? Bool, true)
    }

    func testResolveKeepsPathPrefix() {
        let c = SuwayomiClient(config: ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "https://h.example/suwa")!),
                               username: nil, password: nil, transport: mock)
        XCTAssertEqual(c.resolve("/api/v1/manga/1/thumbnail")?.absoluteString, "https://h.example/suwa/api/v1/manga/1/thumbnail")
        XCTAssertEqual(c.resolve("https://cdn.example/x.jpg")?.absoluteString, "https://cdn.example/x.jpg")
        XCTAssertNil(c.resolve(nil))
        XCTAssertNil(c.resolve(""))
    }

    // MARK: Login (UI_LOGIN) and per-user progress

    func tokenClient(_ transport: HTTPTransport) -> SuwayomiClient {
        SuwayomiClient(config: config, username: "john", password: "pw", loginMode: .token, transport: transport)
    }

    func testTokenLoginSendsBearer() async throws {
        mock.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A1","refreshToken":"R1"}}}"#)
        mock.onGraphQL("aboutServer", body: #"{"data":{"aboutServer":{"name":"S","version":"2"}}}"#)
        let c = tokenClient(mock)
        _ = try await c.validate()
        let login = try XCTUnwrap(mock.lastRequest(containing: "login("))
        XCTAssertNil(login.value(forHTTPHeaderField: "Authorization"), "login is anonymous")
        let vars = jsonBody(login)["variables"] as? [String: Any]
        XCTAssertEqual(vars?["u"] as? String, "john")
        XCTAssertEqual(vars?["p"] as? String, "pw")
        XCTAssertEqual(mock.lastRequest(containing: "aboutServer")?.value(forHTTPHeaderField: "Authorization"), "Bearer A1")
        // Images carry the token too.
        let img = c.imageRequest(URL(string: "http://suwayomi.local:4567/api/v1/manga/1/thumbnail")!)
        XCTAssertEqual(img.value(forHTTPHeaderField: "Authorization"), "Bearer A1")
    }

    func testExpiredTokenIsRefreshed() async throws {
        let script = ExpiringTokenTransport(inner: mock)
        mock.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A1","refreshToken":"R1"}}}"#)
        mock.onGraphQL("refreshToken(", body: #"{"data":{"refreshToken":{"accessToken":"A2"}}}"#)
        mock.onGraphQL("aboutServer", body: #"{"data":{"aboutServer":{"name":"S","version":"2"}}}"#)
        let c = tokenClient(script)
        _ = try await c.validate()
        script.expired = "Bearer A1"
        _ = try await c.validate()
        XCTAssertEqual(mock.lastRequest(containing: "aboutServer")?.value(forHTTPHeaderField: "Authorization"), "Bearer A2")
        let refresh = jsonBody(mock.lastRequest(containing: "refreshToken("))["variables"] as? [String: Any]
        XCTAssertEqual(refresh?["t"] as? String, "R1")
    }

    func testUnauthorizedGraphQLErrorAlsoRenews() async throws {
        let script = ExpiringTokenTransport(inner: mock)
        script.asGraphQLError = true
        mock.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A1","refreshToken":"R1"}}}"#)
        mock.onGraphQL("refreshToken(", body: #"{"data":{"refreshToken":{"accessToken":"A2"}}}"#)
        mock.onGraphQL("categories", body: #"{"data":{"categories":{"nodes":[]}}}"#)
        let c = tokenClient(script)
        script.expired = "Bearer A1"
        _ = try await c.categories()
        XCTAssertEqual(mock.lastRequest(containing: "categories")?.value(forHTTPHeaderField: "Authorization"), "Bearer A2")
    }

    /// Pages and covers renew a login that ran out, like lists do, and sign
    /// in when nothing has yet. Another host's 401 never does.
    func testPagesAndCoversRenewTheLogin() async throws {
        let script = ExpiringTokenTransport(inner: mock)
        script.needsLogin = true
        mock.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A1","refreshToken":"R1"}}}"#)
        mock.onGraphQL("refreshToken(", body: #"{"data":{"refreshToken":{"accessToken":"A2"}}}"#)
        mock.on("GET", "/page/", body: "page")
        // As the app has it: under a content filter.
        let server = ContentFilteredServer(base: tokenClient(script), filter: ContentFilter(hiddenGenres: ["Horror"]))
        let pipeline = ImagePipeline(transport: script, diskDirectory: nil, watchesMemoryPressure: false)
        let page: @Sendable (Int) async throws -> Data = { n in
            let url = URL(string: "http://suwayomi.local:4567/api/v1/manga/4/chapter/1/page/\(n)")!
            return try await pipeline.encodedData(for: url, server: server, high: true)
        }
        let first = try await page(0)
        XCTAssertEqual(first, Data("page".utf8), "signed in for it")
        script.expired = "Bearer A1"
        // Several refused at once.
        async let second = page(1)
        async let third = page(2)
        let both = try await [second, third]
        XCTAssertEqual(both, [Data("page".utf8), Data("page".utf8)])
        XCTAssertEqual(mock.lastRequest(containing: "/page/1")?.value(forHTTPHeaderField: "Authorization"), "Bearer A2")

        let before = mock.requests.count
        do {
            _ = try await pipeline.encodedData(for: XCTUnwrap(URL(string: "https://cdn.example/t.jpg")), server: server, high: true)
            XCTFail("expected a refusal")
        } catch { XCTAssertEqual(error as? MangaError, .unauthorized) }
        XCTAssertEqual(mock.requests.count, before, "no login for another host")  // `script` answers its 401 itself
    }

    /// A wrong password still reads as a refused login.
    func testAPageRefusedForAWrongPassword() async throws {
        let script = ExpiringTokenTransport(inner: mock)
        script.needsLogin = true
        mock.onGraphQL("login(", body: #"{"data":null,"errors":[{"message":"Incorrect username or password."}]}"#)
        let pipeline = ImagePipeline(transport: script, diskDirectory: nil, watchesMemoryPressure: false)
        do {
            _ = try await pipeline.encodedData(for: XCTUnwrap(URL(string: "http://suwayomi.local:4567/api/v1/manga/4/thumbnail")),
                                               server: tokenClient(script), high: true)
            XCTFail("expected a refusal")
        } catch { XCTAssertEqual(error as? MangaError, .unauthorized) }
    }

    /// A renewal that doesn't get through leaves the login it had: another
    /// request may have just renewed it.
    func testAFailedRenewalKeepsTheLogin() async throws {
        let script = ExpiringTokenTransport(inner: mock)
        mock.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A1","refreshToken":"R1"}}}"#)
        let c = tokenClient(script)
        try await c.signIn()
        script.isOffline = true
        do { try await c.renewToken(); XCTFail("expected an error") } catch { XCTAssertTrue(error is URLError) }
        XCTAssertEqual(c.authHeaders, ["Authorization": "Bearer A1"])
    }

    func testDetectLoginMode() async {
        mock.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A","refreshToken":"R"}}}"#)
        let token = await SuwayomiClient.detectLoginMode(config: config, username: "john", password: "pw", transport: mock)
        XCTAssertEqual(token, .token)

        // Basic auth servers answer 401 before GraphQL; NONE mode says
        // "Cannot login while already logged-in".
        let basic = MockTransport()
        basic.onGraphQL("login(", status: 401, body: "")
        let detectedBasic = await SuwayomiClient.detectLoginMode(config: config, username: "john", password: "pw", transport: basic)
        XCTAssertEqual(detectedBasic, .basic)
        let open = MockTransport()
        open.onGraphQL("login(", body: #"{"data":null,"errors":[{"message":"Cannot login while already logged-in"}]}"#)
        let detectedOpen = await SuwayomiClient.detectLoginMode(config: config, username: "john", password: "pw", transport: open)
        XCTAssertEqual(detectedOpen, .basic)
    }

    func testCurrentUserOnlyForPerUserLogins() async {
        mock.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A","refreshToken":"R"}}}"#)
        mock.onGraphQL("user {", body: #"{"data":{"user":{"username":"john"}}}"#)
        let user = await tokenClient(mock).currentUser()
        XCTAssertEqual(user, "john")
        // Basic auth and no auth are always user 1, so progress is shared.
        let basicUser = await SuwayomiClient(config: config, username: "john", password: "pw", transport: mock).currentUser()
        XCTAssertNil(basicUser)
        // Released servers have no `user` field.
        let old = MockTransport()
        old.onGraphQL("login(", body: #"{"data":{"login":{"accessToken":"A","refreshToken":"R"}}}"#)
        old.onGraphQL("user {", body: #"{"data":null,"errors":[{"message":"Validation error: Field 'user' in type 'Query' is undefined"}]}"#)
        let oldUser = await tokenClient(old).currentUser()
        XCTAssertNil(oldUser)
    }

    func testChapterLastReadAt() {
        let ref = SeriesRef(serverID: config.id, seriesID: "1")
        var read = SuwayomiChapterDTO(id: 1, name: "Ch 1", chapterNumber: 1, sourceOrder: 0)
        read.lastPageRead = 4
        read.lastReadAt = (try? JSONDecoder().decode([FlexibleNumber].self, from: Data(#"["1763000000"]"#.utf8)))?.first
        let never = SuwayomiChapterDTO(id: 2, name: "Ch 2", chapterNumber: 2, sourceOrder: 1)
        let chapters = SuwayomiClient.chapters(from: [read, never], seriesRef: ref)
        XCTAssertEqual(chapters[0].lastReadAt, Date(timeIntervalSince1970: 1_763_000_000))
        XCTAssertNil(chapters[1].lastReadAt)
    }
}

/// Answers 401 (or a GraphQL "Unauthorized" error) to one expired token.
final class ExpiringTokenTransport: HTTPTransport, @unchecked Sendable {
    let inner: MockTransport
    var expired: String?
    var asGraphQLError = false
    /// Refuses pictures asked for without a login.
    var needsLogin = false
    var isOffline = false

    init(inner: MockTransport) { self.inner = inner }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if isOffline { throw URLError(.notConnectedToInternet) }
        if needsLogin, request.httpMethod == "GET", request.value(forHTTPHeaderField: "Authorization") == nil {
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!)
        }
        if let expired, request.value(forHTTPHeaderField: "Authorization") == expired {
            if asGraphQLError {
                let body = #"{"data":null,"errors":[{"message":"suwayomi.tachidesk.server.user.UnauthorizedException: Unauthorized"}]}"#
                return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!)
        }
        return try await inner.send(request)
    }
}
