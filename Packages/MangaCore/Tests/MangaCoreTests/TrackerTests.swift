import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

final class TrackerProgressTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(), seriesID: "s1")

    private func chapter(_ title: String, read: Bool = true, _ n: Double = 1) -> Chapter {
        Chapter(id: title, seriesRef: ref, title: title, number: n, pageCount: 10, isRead: read)
    }

    func testNumbersInTitles() {
        func n(_ t: String) -> TrackerProgress.Numbers { TrackerProgress.numbers(inTitle: t) }
        XCTAssertEqual(n("Chapter 12").chapter, 12)
        XCTAssertEqual(n("Chapter 12.5: The Return").chapter, 12.5)
        XCTAssertEqual(n("Ch. 7").chapter, 7)
        XCTAssertEqual(n("Vol. 3 Ch. 20"), .init(chapter: 20, volume: 3))
        XCTAssertEqual(n("Volume 3"), .init(chapter: nil, volume: 3))
        XCTAssertEqual(n("Episode 40").chapter, 40)
        XCTAssertEqual(n("#105").chapter, 105)
        XCTAssertEqual(n("第12話").chapter, 12)
        XCTAssertEqual(n("第３巻").volume, 3)
        XCTAssertEqual(n("제12화").chapter, 12)
        XCTAssertEqual(n("27").chapter, 27)
        // A word that merely ends in "ch" isn't a chapter marker.
        XCTAssertNil(n("How Much 5 Costs").chapter)
        XCTAssertEqual(n("Prologue"), .init(chapter: nil, volume: nil))
        // A number after other words isn't the chapter; kanji numbers are.
        XCTAssertNil(n("Level 99").chapter)
        XCTAssertEqual(n("第三話").chapter, 3)
    }

    func testTargetIsTheHighestFinishedWholeChapter() {
        let chapters = [chapter("Chapter 1"), chapter("Chapter 2"), chapter("Chapter 10.5"),
                        chapter("Chapter 11", read: false), chapter("Vol. 2 Ch. 9")]
        XCTAssertEqual(TrackerProgress.target(finished: chapters), .init(chapters: 10, volumes: 2))
        XCTAssertTrue(TrackerProgress.target(finished: [chapter("Prologue")]).isEmpty)
        XCTAssertTrue(TrackerProgress.target(finished: [chapter("Chapter 3", read: false)]).isEmpty)
    }

    func testTitleWithoutANumberFallsBackToTheChapterNumber() {
        // A Folder server's "The Storm" file, numbered 12 from its name.
        var storm = chapter("The Storm")
        storm.chapterNumber = 12
        XCTAssertEqual(TrackerProgress.target(finished: [chapter("Chapter 3"), storm]), .init(chapters: 12))
        // The title still wins where it has a number.
        var titled = chapter("Chapter 4")
        titled.chapterNumber = 40
        XCTAssertEqual(TrackerProgress.target(finished: [titled]), .init(chapters: 4))
    }

    func testAChapterNumberNoSeriesReachesIsLeftOut() {
        var odd = chapter("The Storm")
        for number in [1e20, -1e20, .nan, 100_000] {
            odd.chapterNumber = number
            XCTAssertEqual(TrackerProgress.target(finished: [chapter("Chapter 3"), odd]), .init(chapters: 3), "\(number)")
        }
        odd.chapterNumber = 99_999
        XCTAssertEqual(TrackerProgress.target(finished: [odd]), .init(chapters: 99_999))
    }

    func testUpdateNeverLowersAndMovesStatus() {
        typealias T = TrackerProgress.Target
        // Not on the list: added as Reading.
        XCTAssertEqual(TrackerProgress.update(current: nil, mediaID: 5, target: T(chapters: 3), totalChapters: nil, totalVolumes: nil),
                       TrackerEntry(mediaID: 5, status: .reading, progress: 3))
        // Plan to Read becomes Reading.
        XCTAssertEqual(TrackerProgress.update(current: TrackerEntry(mediaID: 5, status: .planning), mediaID: 5,
                                              target: T(chapters: 1), totalChapters: nil, totalVolumes: nil)?.status, .reading)
        // Further along already: nothing to write.
        XCTAssertNil(TrackerProgress.update(current: TrackerEntry(mediaID: 5, status: .reading, progress: 40), mediaID: 5,
                                            target: T(chapters: 12), totalChapters: nil, totalVolumes: nil))
        // Volumes go up on their own.
        XCTAssertEqual(TrackerProgress.update(current: TrackerEntry(mediaID: 5, status: .reading, progress: 40, progressVolumes: 1),
                                              mediaID: 5, target: T(chapters: 12, volumes: 3), totalChapters: nil, totalVolumes: nil),
                       TrackerEntry(mediaID: 5, status: .reading, progress: 40, progressVolumes: 3))
        // Paused, dropped and completed entries are left alone.
        for status in [TrackerStatus.paused, .dropped, .completed] {
            XCTAssertNil(TrackerProgress.update(current: TrackerEntry(mediaID: 5, status: status, progress: 1), mediaID: 5,
                                                target: T(chapters: 9), totalChapters: nil, totalVolumes: nil))
        }
        // Rereading only gets the number raised.
        XCTAssertEqual(TrackerProgress.update(current: TrackerEntry(mediaID: 5, status: .rereading, progress: 2), mediaID: 5,
                                              target: T(chapters: 9), totalChapters: 9, totalVolumes: nil)?.status, .rereading)
        // Reaching the known total completes it; extra chapters are capped.
        XCTAssertEqual(TrackerProgress.update(current: TrackerEntry(mediaID: 5, status: .reading, progress: 8), mediaID: 5,
                                              target: T(chapters: 12), totalChapters: 10, totalVolumes: nil),
                       TrackerEntry(mediaID: 5, status: .completed, progress: 10))
        // A volume-only series completes on volumes.
        XCTAssertEqual(TrackerProgress.update(current: nil, mediaID: 5, target: T(volumes: 4), totalChapters: nil, totalVolumes: 4)?.status,
                       .completed)
        XCTAssertNil(TrackerProgress.update(current: nil, mediaID: 5, target: T(), totalChapters: nil, totalVolumes: nil))
    }

    func testWebLinks() {
        let ids = TrackerWebLinks.mediaIDs(inCommaSeparated:
            "https://anilist.co/manga/30013/One-Piece/, https://myanimelist.net/manga/13/One_Piece,https://example.com/manga/1")
        XCTAssertEqual(ids, [.aniList: 30013, .myAnimeList: 13])
        XCTAssertEqual(TrackerWebLinks.mediaIDs(in: [URL(string: "https://anilist.co/anime/1")!]), [:])
        let page = TrackerService.mangaUpdates.pageURL(mediaID: 23606352927)
        XCTAssertEqual(page.absoluteString, "https://www.mangaupdates.com/series/auem2hr")
        XCTAssertEqual(TrackerWebLinks.mediaIDs(in: [page]), [.mangaUpdates: 23606352927])
        XCTAssertEqual(TrackerWebLinks.mediaIDs(in: [TrackerService.kitsu.pageURL(mediaID: 27)]), [.kitsu: 27])
    }
}

final class TrackerAuthTests: XCTestCase {
    let config = TrackerConfiguration(aniListClientID: "123", myAnimeListClientID: "abc")
    let start = Date(timeIntervalSince1970: 1_000_000)

    func testConfigurationIgnoresUnsetBuildSettings() {
        let c = TrackerConfiguration(infoDictionary: ["ANILIST_CLIENT_ID": "$(ANILIST_CLIENT_ID)", "MAL_CLIENT_ID": " 9 "])
        XCTAssertNil(c.aniListClientID)
        XCTAssertEqual(c.availableServices, [.myAnimeList, .mangaUpdates, .kitsu])
        XCTAssertEqual(TrackerConfiguration(infoDictionary: nil).availableServices, [])
    }

    func testAuthorizeURLs() throws {
        let a = TrackerSignIn(service: .aniList, returnTo: .app, now: start, nonce: "N")
        let aURL = try a.authorizeURL(configuration: config).absoluteString
        XCTAssertTrue(aURL.hasPrefix("https://anilist.co/api/v2/oauth/authorize?"))
        XCTAssertTrue(aURL.contains("client_id=123") && aURL.contains("response_type=token") && aURL.contains("state=anilist.N.app"))
        XCTAssertNil(a.codeVerifier)

        let tv = URL(string: "http://192.168.1.20:8791/ABCD")!
        let m = TrackerSignIn(service: .myAnimeList, returnTo: .localNetwork(tv), now: start, nonce: "M")
        let verifier = try XCTUnwrap(m.codeVerifier)
        XCTAssertEqual(verifier.count, 64)
        let items = URLComponents(url: try m.authorizeURL(configuration: config), resolvingAgainstBaseURL: false)!.queryItems!
        let q = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(q["code_challenge"], verifier)
        XCTAssertEqual(q["code_challenge_method"], "plain")
        XCTAssertEqual(q["redirect_uri"], TrackerConfiguration.defaultRedirectURL.absoluteString)
        XCTAssertEqual(TrackerSignIn.nonce(inState: q["state"]!), "M")
        // The return address is base64url in the state.
        let encoded = String(q["state"]!.split(separator: ".")[2])
        var b64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        XCTAssertEqual(String(decoding: Data(base64Encoded: b64)!, as: UTF8.self), tv.absoluteString)

        XCTAssertThrowsError(try a.authorizeURL(configuration: TrackerConfiguration(aniListClientID: nil, myAnimeListClientID: nil)))
    }

    func testAcceptsOnlyItsOwnFreshResult() throws {
        let a = TrackerSignIn(service: .aniList, returnTo: .app, now: start, nonce: "N")
        let url = URL(string: "atoreader-tracker://callback#access_token=tok&token_type=Bearer&expires_in=31536000&state=anilist.N.app")!
        let params = TrackerSignIn.parameters(in: url)
        XCTAssertEqual(try a.accept(params, now: start.addingTimeInterval(30)),
                       .token(TrackerToken(accessToken: "tok", expiresAt: start.addingTimeInterval(30 + 31_536_000))))
        // Another attempt's nonce, too late, or an error from the service.
        var other = params; other["state"] = "anilist.X.app"
        XCTAssertThrowsError(try a.accept(other, now: start))
        XCTAssertThrowsError(try a.accept(params, now: start.addingTimeInterval(TrackerSignIn.lifetime + 1)))
        XCTAssertThrowsError(try a.accept(["error": "access_denied", "state": "anilist.N.app"], now: start))
        // A MyAnimeList result can't finish an AniList attempt.
        XCTAssertThrowsError(try a.accept(["code": "c", "state": "myanimelist.N.app"], now: start))

        let m = TrackerSignIn(service: .myAnimeList, returnTo: .app, now: start, nonce: "M")
        let mp = TrackerSignIn.parameters(in: URL(string: "atoreader-tracker://callback?code=xyz&state=myanimelist.M.app")!)
        XCTAssertEqual(try m.accept(mp, now: start), .code("xyz"))
    }

    func testRandomStringsAreUnreserved() {
        let s = TrackerSignIn.randomString(count: 128)
        XCTAssertEqual(s.count, 128)
        XCTAssertTrue(s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        XCTAssertNotEqual(s, TrackerSignIn.randomString(count: 128))
    }
}

final class TrackerClientTests: XCTestCase {
    static let aniMedia = """
    {"id":30013,"title":{"romaji":"ONE PIECE","english":"One Piece","native":"ONE PIECE","userPreferred":"ONE PIECE"},
     "synonyms":["OP"],"coverImage":{"large":"https://s4.anilist.co/c.jpg"},"startDate":{"year":1997},
     "format":"MANGA","chapters":null,"volumes":null}
    """

    func testAniListSearchAndUser() async throws {
        let t = MockTransport()
        t.onBody("POST", "graphql.anilist.co", bodyContains: "Viewer", body: #"{"data":{"Viewer":{"id":42,"name":"reader"}}}"#)
        t.onBody("POST", "graphql.anilist.co", bodyContains: "Page(", body: #"{"data":{"Page":{"media":[\#(Self.aniMedia)]}}}"#)
        let c = AniListClient(token: "tok", transport: t)
        let user = try await c.currentUser()
        XCTAssertEqual(user, TrackerAccount(service: .aniList, userID: 42, userName: "reader"))
        XCTAssertEqual(t.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        let results = try await c.search("One Piece")
        XCTAssertEqual(results.first?.title, "ONE PIECE")
        XCTAssertEqual(results.first?.alternativeTitles, ["One Piece", "OP"])
        XCTAssertEqual(results.first?.year, 1997)
        XCTAssertEqual(results.first?.format, "Manga")
        XCTAssertNil(results.first?.totalChapters)
        let vars = jsonBody(t.lastRequest(containing: "Page("))["variables"] as? [String: Any]
        XCTAssertEqual(vars?["search"] as? String, "One Piece")
    }

    func testAniListPushReadsThenWritesHigherProgressOnly() async throws {
        let t = MockTransport()
        t.onBody("POST", "graphql.anilist.co", bodyContains: "MediaList(", body:
            #"{"data":{"MediaList":{"mediaId":30013,"status":"PLANNING","progress":2,"progressVolumes":0}}}"#)
        t.onBody("POST", "graphql.anilist.co", bodyContains: "SaveMediaListEntry", body: #"{"data":{"SaveMediaListEntry":{"id":1}}}"#)
        let c = AniListClient(token: "tok", userID: 42, transport: t)
        let written = try await c.push(.init(chapters: 5), mediaID: 30013, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(written, TrackerEntry(mediaID: 30013, status: .reading, progress: 5))
        let vars = jsonBody(t.lastRequest(containing: "SaveMediaListEntry"))["variables"] as? [String: Any]
        XCTAssertEqual(vars?["status"] as? String, "CURRENT")
        XCTAssertEqual(vars?["progress"] as? Int, 5)
        XCTAssertEqual((jsonBody(t.lastRequest(containing: "MediaList(mediaId"))["variables"] as? [String: Any])?["userId"] as? Int, 42)

        // Already further along on AniList: read, but nothing written.
        let t2 = MockTransport()
        t2.onBody("POST", "graphql.anilist.co", bodyContains: "MediaList(", body:
            #"{"data":{"MediaList":{"mediaId":30013,"status":"CURRENT","progress":9,"progressVolumes":0}}}"#)
        let none = try await AniListClient(token: "tok", userID: 42, transport: t2)
            .push(.init(chapters: 5), mediaID: 30013, totalChapters: nil, totalVolumes: nil)
        XCTAssertNil(none)
        XCTAssertEqual(t2.requests.count, 1)
    }

    func testAniListNotOnListAndBadToken() async throws {
        let t = MockTransport()
        t.onBody("POST", "graphql.anilist.co", bodyContains: "MediaList(", status: 404,
                 body: #"{"data":{"MediaList":null},"errors":[{"message":"Not Found.","status":404}]}"#)
        t.onBody("POST", "graphql.anilist.co", bodyContains: "Viewer", status: 400,
                 body: #"{"data":null,"errors":[{"message":"Invalid token","status":400}]}"#)
        let c = AniListClient(token: "tok", userID: 1, transport: t)
        let entry = try await c.entry(mediaID: 9)
        XCTAssertNil(entry)
        do { _ = try await c.currentUser(); XCTFail("expected sign-in error") } catch {
            XCTAssertEqual(error as? TrackerError, .signInRequired)
        }
    }

    func testMyAnimeList() async throws {
        let t = MockTransport()
        t.on("GET", "/users/@me", body: #"{"id":7,"name":"mal-reader"}"#)
        t.on("GET", "/v2/manga?", body: """
        {"data":[{"node":{"id":13,"title":"One Piece","main_picture":{"medium":"m.jpg","large":"https://cdn.myanimelist.net/l.jpg"},
         "alternative_titles":{"synonyms":[],"en":"One Piece","ja":"ONE PIECE"},"start_date":"1997-07-22",
         "media_type":"manga","num_chapters":0,"num_volumes":0}}]}
        """)
        t.on("GET", "/v2/manga/13?fields=my_list_status", body:
            #"{"id":13,"my_list_status":{"status":"reading","num_chapters_read":3,"num_volumes_read":0,"is_rereading":false}}"#)
        t.on("PATCH", "/v2/manga/13/my_list_status", body: #"{"status":"reading"}"#)
        let c = MyAnimeListClient(token: "tok", transport: t)
        let user = try await c.currentUser()
        XCTAssertEqual(user.userName, "mal-reader")
        let found = try await c.search("One Piece")
        XCTAssertEqual(found.first?.alternativeTitles, ["ONE PIECE"])
        XCTAssertNil(found.first?.totalChapters, "0 means unknown on MAL")
        XCTAssertEqual(found.first?.year, 1997)
        // Too short for MAL: no request.
        let short = try await c.search("A")
        XCTAssertEqual(short, [])

        let written = try await c.push(.init(chapters: 8), mediaID: 13, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(written?.progress, 8)
        let patch = try XCTUnwrap(t.lastRequest(containing: "my_list_status"))
        XCTAssertEqual(patch.httpMethod, "PATCH")
        let form = String(decoding: patch.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(form.contains("num_chapters_read=8") && form.contains("status=reading"), form)
    }

    /// A Korean title AniList has no entry for is searched again by the
    /// main title MangaUpdates gives the series of exactly that name.
    func testKoreanTitleGoesThroughMangaUpdates() async throws {
        let t = MockTransport()
        let page = { (id: Int, title: String, other: String) in
            #"{"data":{"Page":{"media":[{"id":\#(id),"title":{"romaji":"\#(title)"},"synonyms":["\#(other)"]}]}}}"#
        }
        t.onBody("POST", "graphql.anilist.co", bodyContains: "항구의 별", body: page(1, "Hoshi", "별"))
        t.onBody("POST", "graphql.anilist.co", bodyContains: "등대", body: page(3, "Toudai", "등대"))
        t.onBody("POST", "graphql.anilist.co", bodyContains: "\"Minato no Hoshi\"", body: """
        {"data":{"Page":{"media":[{"id":4,"title":{"romaji":"Minato no Hoshizora"}},{"id":2,"title":{"romaji":"Minato no Hoshi"}}]}}}
        """)
        t.on("POST", "/v1/series/search", body: """
        {"results":[{"hit_title":"별","record":{"series_id":8,"title":"Hoshi"}},
         {"hit_title":"항구의 별","record":{"series_id":9,"title":"Minato no Hoshi (AUTHOR Name)"}}]}
        """)
        let c = AniListClient(token: "tok", userID: 1, transport: t)
        let found = try await c.searchByAnyName("항구의 별", transport: t)
        XCTAssertEqual(found.map(\.id), [2, 4, 1])
        let asked = t.requests.filter { $0.url?.host == "api.mangaupdates.com" }
        XCTAssertEqual(asked.count, 1)
        XCTAssertNil(asked.first?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(asked.first?.timeoutInterval, 8, "the matches found wait for it")

        let known = try await c.searchByAnyName("등대", transport: t)
        XCTAssertEqual(known.map(\.id), [3])
        XCTAssertEqual(t.requests.filter { $0.url?.host == "api.mangaupdates.com" }.count, 1, "AniList knows that name")
    }

    func testMangaUpdates() async throws {
        let t = MockTransport()
        t.on("PUT", "/v1/account/login", body: #"{"status":"success","context":{"session_token":"tok","uid":7}}"#)
        t.on("GET", "/v1/account/profile", body: #"{"user_id":7,"username":"mu-reader"}"#)
        t.on("POST", "/v1/series/search", body: """
        {"results":[{"record":{"series_id":23606352927,"title":"Harbor","type":"Manga","year":"2003",
         "image":{"url":{"original":"https://cdn.mangaupdates.com/i.png"}}}}]}
        """)
        t.on("GET", "/v1/lists/series/5", body: #"{"list_id":101,"list_type":"read","status":{"volume":1,"chapter":3}}"#)
        t.on("GET", "/v1/lists/series/6", body: #"{"list_id":1,"list_type":"wish","status":{}}"#)
        t.on("GET", "/v1/lists/series/9", status: 404, body: "{}")
        t.on("POST", "/v1/lists/series/update", body: #"{"status":"success"}"#)
        t.on("POST", "/v1/lists/series", body: "")

        let token = try await MangaUpdatesClient.signIn(userName: "mu-reader", password: "pw", transport: t)
        XCTAssertEqual(token, TrackerToken(accessToken: "tok"))
        let pauses = Pauses()
        let c = MangaUpdatesClient(token: token.accessToken, transport: t, pause: { pauses.add() })
        let user = try await c.currentUser()
        XCTAssertEqual(user.userName, "mu-reader")
        let found = try await c.search("Harbor")
        XCTAssertEqual(found.first?.id, 23606352927)
        XCTAssertEqual(found.first?.year, 2003)

        func sent() throws -> [String: Any] {
            let body = try XCTUnwrap(t.lastRequest(containing: "\"series\"")?.httpBody)
            return try XCTUnwrap((JSONSerialization.jsonObject(with: body) as? [[String: Any]])?.first)
        }
        // Stays on the person's own list; Plan to Read moves to Reading.
        try await c.push(.init(chapters: 8), mediaID: 5, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(try sent()["list_id"] as? Int, 101)
        XCTAssertEqual(try sent()["status"] as? [String: Int], ["chapter": 8, "volume": 1])
        try await c.push(.init(chapters: 2), mediaID: 6, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(try sent()["list_id"] as? Int, 0)
        XCTAssertEqual(pauses.count, 0)
        // Not on a list: added, then the volume sent on its own after the
        // five seconds they ask for.
        try await c.push(.init(volumes: 2), mediaID: 9, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(t.requests.suffix(2).map { $0.url?.path }, ["/v1/lists/series", "/v1/lists/series/update"])
        XCTAssertEqual(try sent()["status"] as? [String: Int], ["chapter": 0, "volume": 2])
        XCTAssertEqual(pauses.count, 1)

        // Refused as too soon (412): once more after a pause, then the push fails and stays queued.
        let busy = MockTransport()
        busy.on("GET", "/v1/lists/series/5", body: #"{"list_id":0,"list_type":"read","status":{"chapter":3}}"#)
        busy.on("POST", "/v1/lists/series/update", status: 412, body: "{}")
        do {
            try await MangaUpdatesClient(token: "tok", transport: busy, pause: { pauses.add() })
                .push(.init(chapters: 8), mediaID: 5, totalChapters: nil, totalVolumes: nil)
            XCTFail("412 twice should fail")
        } catch MangaError.http(let status, _) { XCTAssertEqual(status, 412) }
        XCTAssertEqual(busy.requests.filter { $0.httpMethod == "POST" }.count, 2)
        XCTAssertEqual(pauses.count, 2)
        XCTAssertTrue(t.requests.allSatisfy { $0.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("AtoReader") == true })
    }

    func testKitsu() async throws {
        let t = MockTransport()
        t.on("GET", "/users?", body: #"{"data":[{"id":"7","type":"users","attributes":{"name":"k-reader"}}]}"#)
        t.on("GET", "/edge/manga?", body: """
        {"data":[{"id":"27","type":"manga","attributes":{"canonicalTitle":"Minato","titles":{"en":"Harbor","ko_kr":null,"en_jp":"Minato"},
         "abbreviatedTitles":["The Harbor"],"posterImage":{"medium":"https://media.kitsu.app/m.jpg"},"startDate":"2003-03-21",
         "mangaType":"oneshot","chapterCount":0,"volumeCount":4}}]}
        """)
        t.on("GET", "mangaId%5D=5&", body: #"{"data":[{"id":"70","attributes":{"status":"current","progress":3,"reconsuming":true}}]}"#)
        t.on("GET", "mangaId%5D=6&", body: #"{"data":[{"id":"71","attributes":{"status":"on_hold","progress":3}}]}"#)
        t.on("GET", "mangaId%5D=9&", body: #"{"data":[]}"#)
        t.on("PATCH", "/library-entries/70", body: "{}")
        t.on("POST", "/library-entries", body: "{}")

        let c = KitsuClient(token: "tok", userID: 7, transport: t)
        let user = try await c.currentUser()
        XCTAssertEqual(user, TrackerAccount(service: .kitsu, userID: 7, userName: "k-reader"))
        let found = try await c.search("Harbor")
        XCTAssertEqual(found, [TrackerMedia(service: .kitsu, id: 27, title: "Minato", alternativeTitles: ["Harbor", "The Harbor"],
                                            coverURL: URL(string: "https://media.kitsu.app/m.jpg"), year: 2003, format: "One Shot",
                                            totalVolumes: 4)])

        func sent() throws -> [String: Any] { try XCTUnwrap(jsonBody(t.requests.last)["data"] as? [String: Any]) }
        // Rereading: only the chapter goes up. On hold is left alone.
        try await c.push(.init(chapters: 8), mediaID: 5, totalChapters: 8, totalVolumes: nil)
        XCTAssertEqual(t.requests.last?.httpMethod, "PATCH")
        XCTAssertEqual(try sent()["id"] as? String, "70")
        XCTAssertEqual((try sent()["attributes"] as? [String: Any])?["progress"] as? Int, 8)
        XCTAssertEqual((try sent()["attributes"] as? [String: Any])?["status"] as? String, "current")
        try await c.push(.init(chapters: 8), mediaID: 6, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(t.requests.last?.httpMethod, "GET")
        // Not in the library: added for this person.
        try await c.push(.init(chapters: 2), mediaID: 9, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(t.requests.last?.httpMethod, "POST")
        XCTAssertEqual(try sent()["relationships"] as? [String: [String: [String: String]]],
                       ["user": ["data": ["type": "users", "id": "7"]], "media": ["data": ["type": "manga", "id": "9"]]])
        // It answers 406 to any other Accept.
        XCTAssertTrue(t.requests.allSatisfy { $0.value(forHTTPHeaderField: "Accept") == "application/vnd.api+json" })
    }

    /// Kitsu treats a token that ended as nobody signed in.
    func testKitsuSignedOut() async throws {
        let t = MockTransport()
        t.on("GET", "/users?", body: #"{"data":[]}"#)
        t.on("GET", "/library-entries?", body: #"{"data":[]}"#)
        t.on("POST", "/library-entries", status: 403, body: "{}")
        let c = KitsuClient(token: "old", userID: 7, transport: t)
        do { _ = try await c.currentUser(); XCTFail() } catch { XCTAssertEqual(error as? TrackerError, .signInRequired) }
        do { try await c.saveStars(3, mediaID: 5); XCTFail() } catch { XCTAssertEqual(error as? TrackerError, .signInRequired) }
    }

    func testKitsuSignIn() async throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let t = MockTransport()
        t.onBody("POST", "oauth/token", bodyContains: "password=p%2Bw", body: #"{"access_token":"a1","refresh_token":"r1","expires_in":2591963}"#)
        t.onBody("POST", "oauth/token", bodyContains: "refresh_token=r1", body: #"{"access_token":"a2","refresh_token":"r2","expires_in":2591963}"#)
        for wrong in ["refresh_token=r2", "password=no"] {
            t.onBody("POST", "oauth/token", bodyContains: wrong, status: 400, body: #"{"error":"invalid_grant"}"#)
        }
        let auth = KitsuAuth(transport: t)
        let token = try await auth.signIn(userName: "k@example.com", password: "p+w", now: now)
        XCTAssertEqual(token, TrackerToken(accessToken: "a1", refreshToken: "r1", expiresAt: now.addingTimeInterval(2_591_963)))
        let next = try await auth.refresh(token, now: now)
        XCTAssertEqual(next.refreshToken, "r2")
        do { _ = try await auth.refresh(next); XCTFail() } catch { XCTAssertEqual(error as? TrackerError, .signInRequired) }
        do { _ = try await auth.signIn(userName: "k", password: "no"); XCTFail() } catch {
            XCTAssertEqual(error as? TrackerError, .signInFailed("Check the email and password."))
        }
    }

    /// Stars on each tracker's own scale. A score worth as many stars is
    /// left alone, and a series on no list goes on Reading first.
    func testRatingOnEachTracker() async throws {
        let ani = MockTransport()
        ani.onBody("POST", "graphql.anilist.co", bodyContains: "POINT_100", body: #"{"data":{"MediaList":{"score":85}}}"#)
        ani.onBody("POST", "graphql.anilist.co", bodyContains: "MediaList(", body: #"{"data":{"MediaList":{"mediaId":7,"status":"COMPLETED"}}}"#)
        ani.onBody("POST", "graphql.anilist.co", bodyContains: "SaveMediaListEntry", body: #"{"data":{"SaveMediaListEntry":{"id":1}}}"#)
        let aniList = AniListClient(token: "tok", userID: 42, transport: ani)
        try await aniList.rate(4, mediaID: 7)
        XCTAssertEqual(ani.requests.count, 1, "85 of 100 is four stars already")
        try await aniList.rate(2, mediaID: 7)
        let sent = try XCTUnwrap(jsonBody(ani.requests.last)["variables"] as? [String: Any])
        XCTAssertEqual(sent as? [String: Int], ["mediaId": 7, "score": 40], "only the score is sent")

        let mal = MockTransport()
        mal.on("GET", "/v2/manga/13?", body: #"{"id":13}"#)
        mal.on("PATCH", "/v2/manga/13/my_list_status", body: "{}")
        try await MyAnimeListClient(token: "tok", transport: mal).rate(5, mediaID: 13)
        let forms = mal.requests.filter { $0.httpMethod == "PATCH" }.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) }
        XCTAssertEqual(forms.count, 2)
        XCTAssertTrue(forms[0].contains("status=reading"), forms[0])
        XCTAssertEqual(forms.last, "score=10")

        let updates = MockTransport()
        updates.on("GET", "/v1/series/5/rating", status: 404, body: "{}")
        updates.on("PUT", "/v1/series/5/rating", body: "{}")
        try await MangaUpdatesClient(token: "tok", transport: updates).rate(3, mediaID: 5)
        XCTAssertEqual(jsonBody(updates.requests.last)["rating"] as? Int, 6)

        let kitsu = MockTransport()
        kitsu.on("GET", "/library-entries?", body: #"{"data":[{"id":"70","attributes":{"status":"current","progress":3,"ratingTwenty":17}}]}"#)
        kitsu.on("PATCH", "/library-entries/70", body: "{}")
        let onKitsu = KitsuClient(token: "tok", userID: 7, transport: kitsu)
        try await onKitsu.rate(4, mediaID: 5)
        XCTAssertEqual(kitsu.requests.count, 1, "17 of 20 is four stars already")
        try await onKitsu.rate(2, mediaID: 5)
        let change = try XCTUnwrap(jsonBody(kitsu.requests.last)["data"] as? [String: Any])
        XCTAssertEqual(change["attributes"] as? [String: Int], ["ratingTwenty": 8], "only the score is sent")

        let hardcover = MockTransport()
        try await HardcoverClient(token: "tok", userID: 1, transport: hardcover).rate(3, mediaID: 5)
        XCTAssertEqual(hardcover.requests.count, 0, "it rates books, not series")
    }

    /// Whole volumes and book files finish a book; chapters don't.
    func testFinishedBooks() {
        func finished(_ title: String, _ format: ContentFormat? = nil, number: Double? = nil, volume: Double? = nil,
                      isWholeVolume: Bool? = nil) -> [Double] {
            TrackerProgress.books(finished: [
                Chapter(id: "1", seriesRef: SeriesRef(serverID: UUID(), seriesID: "1"), title: title, number: 1,
                        pageCount: 9, isRead: true, format: format, chapterNumber: number, volume: volume, isWholeVolume: isWholeVolume)])
        }
        XCTAssertEqual(finished("Volume 3", volume: 3), [3])
        XCTAssertEqual(finished("Vol. 3 Ch. 20"), [])
        XCTAssertEqual(finished("Chapter 20", number: 20, volume: 3), [])
        XCTAssertEqual(finished("Chapter 20", .pdf), [])
        XCTAssertEqual(finished("The Harbor", .epub), [0])
        XCTAssertEqual(finished("The Harbor", .epub, volume: 1.5), [1.5])
        XCTAssertEqual(finished("The Harbor", .epub, number: 2), [2])
        XCTAssertEqual(finished("The Harbor"), [])
        XCTAssertEqual(finished("Harbor #4", .epub, volume: 4), [4])
        // Komga gives a whole volume a number of its own.
        XCTAssertEqual(finished("Vol. 3", number: 1), [3])
        // It says which of its files are whole volumes; a book file is one book either way.
        XCTAssertEqual(finished("The Long Pier", number: 6, isWholeVolume: true), [6])
        XCTAssertEqual(finished("The Long Pier", .epub, number: 6, isWholeVolume: true), [6])
        XCTAssertEqual(finished("Harbor v2 012 - The Pier", number: 12, isWholeVolume: false), [])
        XCTAssertEqual(finished("Harbor Vol. 3: 100 Keys", .epub, number: 3, isWholeVolume: false), [3])
    }


    func testHardcoverMarksFinishedVolumesRead() async throws {
        let t = MockTransport()
        t.onBody("POST", "v1/graphql", bodyContains: "search(query", body: """
        {"data":{"search":{"results":{"hits":[{"document":{"id":"11","title":"Harbor, Vol. 1","author_names":["A. Writer"],
         "release_year":2003,"image":{"url":"https://assets.hardcover.app/1.jpg"},
         "featured_series":{"position":1,"series":{"name":"Harbor"}}}}]}}}}
        """)
        t.onBody("POST", "v1/graphql", bodyContains: "books(where: {id", body: #"{"data":{"books":[{"book_series":[{"series_id":5,"position":1}]}]}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: #""place":2"#, body: #"{"data":{"book_series":[{"book_id":12}]}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: #""place":3"#, body: #"{"data":{"book_series":[{"book_id":13}]}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: #""place":9"#, body: #"{"data":{"book_series":[]}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: "insert_user_book(", body: #"{"data":{"insert_user_book":{"error":null}}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: #""book":12"#, body: #"{"data":{"user_books":[{"id":70,"status_id":2}]}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: #""book":13"#, body: #"{"data":{"user_books":[{"id":71,"status_id":5}]}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: #""book":11"#, body: #"{"data":{"user_books":[]}}"#)
        t.onBody("POST", "v1/graphql", bodyContains: "update_user_book(", body: #"{"data":{"update_user_book":{"error":null}}}"#)
        let c = HardcoverClient(token: "tok", userID: 7, transport: t)

        let found = try await c.search("Harbor")
        XCTAssertEqual(found.first?.id, 11)
        XCTAssertEqual(found.first?.alternativeTitles, ["Harbor #1"])

        func writes() -> [String] {
            t.requests.compactMap { $0.httpBody.map { String(decoding: $0, as: UTF8.self) } }.filter { $0.contains("mutation") }
        }
        // Volume 1 is the linked book and joins the library, volume 2 moves
        // from Currently Reading to Read, 3 was dropped, 9 doesn't exist.
        try await c.push(.init(books: [1, 2, 3, 9]), mediaID: 11, totalChapters: nil, totalVolumes: nil)
        XCTAssertEqual(writes().count, 2)
        XCTAssertTrue(writes()[0].contains("insert_user_book(") && writes()[0].contains(#""status":3"#), writes()[0])
        XCTAssertTrue(writes()[1].contains("update_user_book(") && writes()[1].contains(#""id":70"#), writes()[1])
    }

    func testHardcoverSignInWaitsForTheCode() async throws {
        let answers = Answers([
            (200, """
            {"device_code":"d1","user_code":"AB-12","verification_uri":"https://hardcover.app/link",
             "verification_uri_complete":"https://hardcover.app/link?c=AB12","expires_in":900,"interval":5}
            """),
            (400, #"{"error":"authorization_pending"}"#),
            (400, #"{"error":"slow_down"}"#),
            (200, #"{"access_token":"a1","refresh_token":"r1","expires_in":604800}"#),
            (400, #"{"error":"invalid_grant"}"#),
        ])
        let auth = HardcoverAuth(clientID: "c1", transport: answers)
        let code = try await auth.begin()
        XCTAssertEqual(code.page.absoluteString, "https://hardcover.app/link?c=AB12")
        let token = try await auth.token(for: code) { answers.waited($0) }
        XCTAssertEqual(token.accessToken, "a1")
        XCTAssertEqual(token.refreshToken, "r1")
        XCTAssertEqual(answers.waits, [5, 5, 10])
        do {
            _ = try await auth.refresh(token)
            XCTFail("the refresh token was refused")
        } catch { XCTAssertEqual(error as? TrackerError, .signInRequired) }
    }

    /// Books waiting to be sent add up; a chapter count is replaced.
    func testQueuedBooksAddUp() {
        var data = TrackerProfileData()
        for books in [[1.0], [2.0]] {
            data.queue(TrackerPush(service: .hardcover, seriesKey: "s", mediaID: 11, target: .init(books: books), at: Date()))
        }
        XCTAssertEqual(data.pending.map(\.target.books), [[1, 2]])
        data.queue(TrackerPush(service: .hardcover, seriesKey: "s", mediaID: 12, target: .init(books: [3]), at: Date()))
        XCTAssertEqual(data.pending.map(\.target.books), [[3]])
    }

    private final class Pauses: @unchecked Sendable {
        private let lock = NSLock()
        private var total = 0
        var count: Int { lock.withLock { total } }
        func add() { lock.withLock { total += 1 } }
    }

    func testMyAnimeListTokenExchangeAndRefresh() async throws {
        let t = MockTransport()
        t.onBody("POST", "oauth2/token", bodyContains: "grant_type=authorization_code",
                 body: #"{"token_type":"Bearer","expires_in":2415600,"access_token":"a1","refresh_token":"r1"}"#)
        t.onBody("POST", "oauth2/token", bodyContains: "refresh_token=r1",
                 body: #"{"token_type":"Bearer","expires_in":3600,"access_token":"a2","refresh_token":"r2"}"#)
        t.onBody("POST", "oauth2/token", bodyContains: "refresh_token=dead", status: 400, body: #"{"error":"invalid_grant"}"#)
        let now = Date(timeIntervalSince1970: 0)
        let auth = MyAnimeListAuth(clientID: "abc", transport: t)
        let token = try await auth.exchange(code: "c0de", verifier: "v", now: now)
        XCTAssertEqual(token, TrackerToken(accessToken: "a1", refreshToken: "r1", expiresAt: now.addingTimeInterval(2_415_600)))
        let form = String(decoding: t.requests.last?.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(form.contains("client_id=abc") && form.contains("code_verifier=v") && !form.contains("client_secret"), form)
        let refreshed = try await auth.refresh(token, now: now)
        XCTAssertEqual(refreshed.accessToken, "a2")
        do { _ = try await auth.refresh(TrackerToken(accessToken: "x", refreshToken: "dead"), now: now); XCTFail() } catch {
            XCTAssertEqual(error as? TrackerError, .signInRequired)
        }
    }
}

/// A tracker that remembers what it was told.
final class FakeTracker: TrackerClient, @unchecked Sendable {
    let service: TrackerService
    var entries: [Int: TrackerEntry] = [:]
    var failWith: Error?
    var saves: [TrackerEntry] = []
    var scores: [Int: Int] = [:]
    init(_ service: TrackerService) { self.service = service }
    func currentUser() async throws -> TrackerAccount { TrackerAccount(service: service, userID: 1, userName: "me") }
    func search(_ title: String) async throws -> [TrackerMedia] { [] }
    func media(id: Int) async throws -> TrackerMedia { TrackerMedia(service: service, id: id, title: "") }
    func entry(mediaID: Int) async throws -> TrackerEntry? {
        if let failWith { throw failWith }
        return entries[mediaID]
    }
    func save(_ entry: TrackerEntry) async throws {
        if let failWith { throw failWith }
        entries[entry.mediaID] = entry
        saves.append(entry)
    }
    func stars(mediaID: Int) async throws -> Int? {
        if let failWith { throw failWith }
        return scores[mediaID]
    }
    func saveStars(_ stars: Int, mediaID: Int) async throws { scores[mediaID] = stars }
}

final class TrackerSyncTests: XCTestCase {
    let profile = UUID()
    let ref = SeriesRef(serverID: UUID(), seriesID: "42")
    let config = TrackerConfiguration(aniListClientID: "1", myAnimeListClientID: "m")

    private func makeSync(_ fakes: [TrackerService: FakeTracker], transport: HTTPTransport = MockTransport())
        -> (TrackerSync, InMemoryTrackerTokenStore, TrackerStore) {
        let tokens = InMemoryTrackerTokenStore()
        let store = TrackerStore(backing: InMemoryKeyValueStore())
        let sync = TrackerSync(configuration: config, tokens: tokens, store: store, transport: transport) { service, _, _, _ in
            fakes[service]!
        }
        return (sync, tokens, store)
    }

    private func signIn(_ sync: TrackerSync, _ service: TrackerService) async throws {
        let attempt = TrackerSignIn(service: service, returnTo: .app)
        try await sync.completeSignIn(attempt, outcome: .token(TrackerToken(accessToken: "t")), profile: profile, isGuest: false)
    }

    private func chapters(_ titles: [String]) -> [Chapter] {
        titles.enumerated().map { Chapter(id: "\($0.offset)", seriesRef: ref, title: $0.element, number: Double($0.offset + 1),
                                          pageCount: 5, isRead: true) }
    }

    func testSignInSavesTokenInTheTokenStoreOnly() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, tokens, store) = makeSync([.aniList: ani])
        try await signIn(sync, .aniList)
        XCTAssertEqual(tokens.token(profile: profile, service: .aniList)?.accessToken, "t")
        XCTAssertEqual(store.data(profile: profile).accounts["anilist"]?.userName, "me")
        sync.signOut(.aniList, profile: profile)
        XCTAssertNil(tokens.token(profile: profile, service: .aniList))
        XCTAssertFalse(store.data(profile: profile).isActive(.aniList))
    }

    /// A book without a number is the linked one only when it's alone.
    func testABookWithoutANumber() async throws {
        let hardcover = FakeTracker(.hardcover)
        let (sync, _, store) = makeSync([.hardcover: hardcover])
        try await signIn(sync, .hardcover)
        hardcover.failWith = MangaError.http(status: 503, body: "")
        sync.link(TrackerMedia(service: .hardcover, id: 11, title: "Harbor"), to: ref, profile: profile, isGuest: false)
        let book = [Chapter(id: "b", seriesRef: ref, title: "The Harbor", number: 4, pageCount: 9, isRead: true, format: .epub)]
        for count in [nil, 4] {
            await sync.recordFinished(series: ref, chapters: book, profile: profile, isGuest: false) { count }
            XCTAssertTrue(store.data(profile: profile).pending.isEmpty)
        }
        await sync.recordFinished(series: ref, chapters: book, profile: profile, isGuest: false) { 1 }
        XCTAssertEqual(store.data(profile: profile).pending.map(\.target.books), [[0]])
    }
    func testTokenNeverReachesTheSavedStore() async throws {
        let backing = InMemoryKeyValueStore()
        let store = TrackerStore(backing: backing)
        let tokens = InMemoryTrackerTokenStore()
        let ani = FakeTracker(.aniList)
        let sync = TrackerSync(configuration: config, tokens: tokens, store: store) { _, _, _, _ in ani }
        try await sync.completeSignIn(TrackerSignIn(service: .aniList, returnTo: .app),
                                      outcome: .token(TrackerToken(accessToken: "secret-token-value")), profile: profile, isGuest: false)
        let saved = String(decoding: backing.data(forKey: TrackerStore.key) ?? Data(), as: UTF8.self)
        XCTAssertTrue(saved.contains("anilist"))
        XCTAssertFalse(saved.contains("secret-token-value"))
    }

    func testGuestNeverSignsInOrWrites() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, _, store) = makeSync([.aniList: ani])
        do {
            try await sync.completeSignIn(TrackerSignIn(service: .aniList, returnTo: .app),
                                          outcome: .token(TrackerToken(accessToken: "t")), profile: profile, isGuest: true)
            XCTFail("guest signed in")
        } catch {}
        try await signIn(sync, .aniList)
        store.update(profile: profile) { $0.setLink(TrackerLink(service: .aniList, mediaID: 5, title: "S"), service: .aniList, for: ref) }
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1"]), profile: profile, isGuest: true)
        let guestClient = await sync.client(.aniList, profile: profile, isGuest: true)
        XCTAssertNil(guestClient)
        XCTAssertEqual(ani.saves, [])
        XCTAssertEqual(store.data(profile: profile).pending, [])
    }

    func testFinishedChapterPushesToEveryLinkedTracker() async throws {
        let ani = FakeTracker(.aniList), mal = FakeTracker(.myAnimeList)
        mal.entries[13] = TrackerEntry(mediaID: 13, status: .reading, progress: 10)
        let (sync, _, store) = makeSync([.aniList: ani, .myAnimeList: mal])
        try await signIn(sync, .aniList)
        try await signIn(sync, .myAnimeList)
        store.update(profile: profile) {
            $0.setLink(TrackerLink(service: .aniList, mediaID: 30013, title: "S"), service: .aniList, for: ref)
            $0.setLink(TrackerLink(service: .myAnimeList, mediaID: 13, title: "S"), service: .myAnimeList, for: ref)
        }
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1", "Chapter 2"]), profile: profile, isGuest: false)
        XCTAssertEqual(ani.saves, [TrackerEntry(mediaID: 30013, status: .reading, progress: 2)])
        XCTAssertEqual(mal.saves, [], "MAL is already further along")
        XCTAssertEqual(store.data(profile: profile).pending, [])
    }

    func testUnlinkedOrAutomaticOffDoesNothing() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, _, store) = makeSync([.aniList: ani])
        try await signIn(sync, .aniList)
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1"]), profile: profile, isGuest: false)
        store.update(profile: profile) {
            $0.setLink(TrackerLink(service: .aniList, mediaID: 5, title: "S"), service: .aniList, for: ref)
            $0.autoUpdate = false
        }
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1"]), profile: profile, isGuest: false)
        XCTAssertEqual(ani.saves, [])
    }

    /// Stars wait beside the chapters of the same series, and taking them
    /// back before they go leaves the chapters waiting.
    func testARatingGoesOutWithTheChapters() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, _, store) = makeSync([.aniList: ani])
        try await signIn(sync, .aniList)
        sync.link(TrackerMedia(service: .aniList, id: 5, title: "S"), to: ref, profile: profile, isGuest: false)
        ani.failWith = URLError(.notConnectedToInternet)
        await sync.rate(ref, stars: 3, profile: profile, isGuest: false)
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1"]), profile: profile, isGuest: false)
        await sync.rate(ref, stars: 4, profile: profile, isGuest: false)
        XCTAssertEqual(store.data(profile: profile).pending.map(\.target), [.init(chapters: 1, stars: 4)])
        await sync.rate(ref, stars: nil, profile: profile, isGuest: false)
        XCTAssertEqual(store.data(profile: profile).pending.map(\.target), [.init(chapters: 1)])
        await sync.rate(ref, stars: 4, profile: profile, isGuest: true)
        XCTAssertNil(store.data(profile: profile).pending.first?.target.stars, "a guest rated")

        await sync.rate(ref, stars: 2, profile: profile, isGuest: false)
        ani.failWith = nil
        await sync.pushPending(profile: profile, isGuest: false)
        XCTAssertEqual(ani.scores, [5: 2])
        XCTAssertEqual(ani.entries[5]?.progress, 1)
        XCTAssertEqual(store.data(profile: profile).pending, [])
        let found = await sync.stars(of: ref, on: [.aniList], profile: profile, isGuest: false)
        XCTAssertEqual(found, 2)
        let elsewhere = await sync.stars(of: ref, on: [.myAnimeList], profile: profile, isGuest: false)
        XCTAssertNil(elsewhere)

        ani.failWith = URLError(.notConnectedToInternet)
        await sync.rate(ref, stars: 3, profile: profile, isGuest: false)
        store.update(profile: profile) { $0.autoUpdate = false }
        await sync.rate(ref, stars: 5, profile: profile, isGuest: false)
        XCTAssertEqual(store.data(profile: profile).pending, [], "the 3 it replaced still waits")
        XCTAssertEqual(ani.scores, [5: 2], "automatic updates are off")
    }

    /// Linking a second tracker leaves the score on the first alone.
    func testARatingGoesOnlyToTheTrackerJustLinked() async throws {
        let ani = FakeTracker(.aniList), mal = FakeTracker(.myAnimeList)
        let (sync, _, _) = makeSync([.aniList: ani, .myAnimeList: mal])
        try await signIn(sync, .aniList)
        try await signIn(sync, .myAnimeList)
        sync.link(TrackerMedia(service: .aniList, id: 5, title: "S"), to: ref, profile: profile, isGuest: false)
        sync.link(TrackerMedia(service: .myAnimeList, id: 9, title: "S"), to: ref, profile: profile, isGuest: false)
        await sync.rate(ref, stars: 3, on: [.myAnimeList], profile: profile, isGuest: false)
        XCTAssertEqual(mal.scores, [9: 3])
        XCTAssertEqual(ani.scores, [:])
    }

    /// Hide Activity: what waits for the series is dropped, its link stays.
    func testForgettingWhatWaitsKeepsTheLink() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, _, store) = makeSync([.aniList: ani])
        try await signIn(sync, .aniList)
        store.update(profile: profile) { $0.setLink(TrackerLink(service: .aniList, mediaID: 5, title: "S"), service: .aniList, for: ref) }
        ani.failWith = URLError(.notConnectedToInternet)
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1"]), profile: profile, isGuest: false)
        XCTAssertEqual(store.data(profile: profile).pending.count, 1)
        sync.forgetPending(for: ref, profile: profile)
        XCTAssertEqual(store.data(profile: profile).pending, [])
        XCTAssertEqual(store.data(profile: profile).links(for: ref).count, 1)
    }

    func testFailedPushStaysQueuedAndRefusedTokenSignsOut() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, _, store) = makeSync([.aniList: ani])
        try await signIn(sync, .aniList)
        store.update(profile: profile) { $0.setLink(TrackerLink(service: .aniList, mediaID: 5, title: "S"), service: .aniList, for: ref) }

        ani.failWith = URLError(.notConnectedToInternet)
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1"]), profile: profile, isGuest: false)
        await sync.recordFinished(series: ref, chapters: chapters(["Chapter 1", "Chapter 2"]), profile: profile, isGuest: false)
        XCTAssertEqual(store.data(profile: profile).pending.map(\.target.chapters), [2], "one per series, newest")

        ani.failWith = TrackerError.signInRequired
        let report = await sync.pushPending(profile: profile, isGuest: false)
        XCTAssertEqual(report.signedOut, [.aniList])
        XCTAssertTrue(store.data(profile: profile).accounts["anilist"]?.needsSignIn == true)
        XCTAssertEqual(store.data(profile: profile).pending.count, 1, "kept for after signing in again")

        ani.failWith = nil
        try await signIn(sync, .aniList)
        let sent = await sync.pushPending(profile: profile, isGuest: false)
        XCTAssertEqual(sent.sent, 1)
        XCTAssertEqual(ani.saves.last?.progress, 2)
        XCTAssertEqual(store.data(profile: profile).pending, [])
    }

    /// A Kitsu password and refresh token go to Kitsu only.
    func testKitsuSignsInAndRefreshes() async throws {
        let t = MockTransport()
        t.onBody("POST", "oauth/token", bodyContains: "password=pw", body: #"{"access_token":"a1","refresh_token":"r1","expires_in":2591963}"#)
        t.onBody("POST", "oauth/token", bodyContains: "refresh_token=r1", body: #"{"access_token":"a2","refresh_token":"r2","expires_in":2591963}"#)
        let (sync, tokens, _) = makeSync([.kitsu: FakeTracker(.kitsu)], transport: t)
        try await sync.signIn(to: .kitsu, userName: "k", password: "pw", profile: profile, isGuest: false)
        XCTAssertEqual(tokens.token(profile: profile, service: .kitsu)?.refreshToken, "r1")
        let client = await sync.client(.kitsu, profile: profile, isGuest: false, now: Date().addingTimeInterval(40 * 86_400))
        XCTAssertNotNil(client)
        XCTAssertEqual(tokens.token(profile: profile, service: .kitsu)?.refreshToken, "r2")
        XCTAssertEqual(t.requests.map { $0.url?.host }, ["kitsu.io", "kitsu.io"])
    }

    func testExpiredMyAnimeListTokenIsRefreshed() async throws {
        let t = MockTransport()
        t.onBody("POST", "oauth2/token", bodyContains: "refresh_token=r1",
                 body: #"{"expires_in":3600,"access_token":"a2","refresh_token":"r2"}"#)
        let mal = FakeTracker(.myAnimeList)
        let (sync, tokens, store) = makeSync([.myAnimeList: mal], transport: t)
        store.update(profile: profile) { $0.accounts["myanimelist"] = TrackerAccount(service: .myAnimeList, userID: 1, userName: "me") }
        let now = Date(timeIntervalSince1970: 10_000)
        tokens.setToken(TrackerToken(accessToken: "a1", refreshToken: "r1", expiresAt: now.addingTimeInterval(-5)),
                        profile: profile, service: .myAnimeList)
        let client = await sync.client(.myAnimeList, profile: profile, isGuest: false, now: now)
        XCTAssertNotNil(client)
        XCTAssertEqual(tokens.token(profile: profile, service: .myAnimeList)?.refreshToken, "r2")

        // An expired AniList token can't be refreshed: sign in again.
        store.update(profile: profile) { $0.accounts["anilist"] = TrackerAccount(service: .aniList, userID: 1, userName: "me") }
        tokens.setToken(TrackerToken(accessToken: "x", expiresAt: now.addingTimeInterval(-5)), profile: profile, service: .aniList)
        let ani = await sync.client(.aniList, profile: profile, isGuest: false, now: now)
        XCTAssertNil(ani)
        XCTAssertTrue(store.data(profile: profile).accounts["anilist"]?.needsSignIn == true)
    }

    /// A Kitsu password and refresh token go to Kitsu only.
    func testKitsuSignsInAndRefreshes() async throws {
        let t = MockTransport()
        t.onBody("POST", "oauth/token", bodyContains: "password=pw", body: #"{"access_token":"a1","refresh_token":"r1","expires_in":2591963}"#)
        t.onBody("POST", "oauth/token", bodyContains: "refresh_token=r1", body: #"{"access_token":"a2","refresh_token":"r2","expires_in":2591963}"#)
        let (sync, tokens, _) = makeSync([.kitsu: FakeTracker(.kitsu)], transport: t)
        try await sync.signIn(to: .kitsu, userName: "k", password: "pw", profile: profile, isGuest: false)
        XCTAssertEqual(tokens.token(profile: profile, service: .kitsu)?.refreshToken, "r1")
        let client = await sync.client(.kitsu, profile: profile, isGuest: false, now: Date().addingTimeInterval(40 * 86_400))
        XCTAssertNotNil(client)
        XCTAssertEqual(tokens.token(profile: profile, service: .kitsu)?.refreshToken, "r2")
        XCTAssertEqual(t.requests.map { $0.url?.host }, ["kitsu.io", "kitsu.io"])
    }

    func testRemovingAProfileForgetsEverything() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, tokens, store) = makeSync([.aniList: ani])
        try await signIn(sync, .aniList)
        sync.removeProfile(profile)
        XCTAssertNil(tokens.token(profile: profile, service: .aniList))
        XCTAssertEqual(store.data(profile: profile), TrackerProfileData())
    }

    func testUnlinkDropsQueuedPushes() {
        var data = TrackerProfileData()
        data.setLink(TrackerLink(service: .aniList, mediaID: 5, title: "S"), service: .aniList, for: ref)
        data.queue(TrackerPush(service: .aniList, seriesKey: ref.storageKey, mediaID: 5, target: .init(chapters: 1), at: Date()))
        data.setLink(nil, service: .aniList, for: ref)
        XCTAssertEqual(data.pending, [])
        XCTAssertEqual(data.links, [:])
    }
}

final class TrackerPhoneSignInTests: XCTestCase {
    let config = TrackerConfiguration(aniListClientID: "123", myAnimeListClientID: "abc")
    let start = Date(timeIntervalSince1970: 2_000_000)

    private func get(_ path: String) -> BackupHTTP.Request {
        BackupHTTP.Request(method: "GET", path: path, headers: [:], body: Data())
    }

    func testPageLinksToTheTrackerAndCallbackFinishes() async throws {
        let back = URL(string: "http://192.168.1.20:8792/CODE/")!
        let attempt = TrackerSignIn(service: .aniList, returnTo: .localNetwork(back), now: start, nonce: "N")
        let page = await TrackerPhoneSignInHTTP.route(get("/CODE/"), code: "CODE", attempt: attempt,
                                                      configuration: config, now: start) { _ in .success("") }
        XCTAssertEqual(page.status, 200)
        XCTAssertTrue(String(decoding: page.body, as: UTF8.self).contains("https://anilist.co/api/v2/oauth/authorize?client_id=123"))

        var received: TrackerSignIn.Outcome?
        let done = await TrackerPhoneSignInHTTP.route(
            get("/CODE/callback?access_token=tok&expires_in=100&state=\(attempt.state)"), code: "CODE", attempt: attempt,
            configuration: config, now: start) { outcome in
            received = outcome
            return .success("Signed in as reader.")
        }
        XCTAssertEqual(done.status, 200)
        XCTAssertEqual(received, .token(TrackerToken(accessToken: "tok", expiresAt: start.addingTimeInterval(100))))
        XCTAssertTrue(String(decoding: done.body, as: UTF8.self).contains("Signed in as reader."))
    }

    func testWrongCodeNonceOrMethodIsTurnedDown() async {
        let attempt = TrackerSignIn(service: .aniList, returnTo: .app, now: start, nonce: "N")
        var calls = 0
        func route(_ r: BackupHTTP.Request) async -> Int {
            await TrackerPhoneSignInHTTP.route(r, code: "CODE", attempt: attempt, configuration: config, now: start) { _ in
                calls += 1
                return .success("")
            }.status
        }
        let wrongCode = await route(get("/OTHER/"))
        XCTAssertEqual(wrongCode, 404)
        let wrongNonce = await route(get("/CODE/callback?access_token=t&state=anilist.X.app"))
        XCTAssertEqual(wrongNonce, 400)
        let post = await route(BackupHTTP.Request(method: "POST", path: "/CODE/callback", headers: [:], body: Data()))
        XCTAssertEqual(post, 405)
        XCTAssertEqual(calls, 0)
    }

    #if canImport(Network)
    /// Only the first callback of an attempt signs in; a second one (a
    /// replay, or someone else with the page's code) is turned down.
    func testCallbackSignsInOnce() async throws {
        let calls = Counter()
        let server = TrackerPhoneSignInServer(code: "CODE", configuration: config) { _, _ in
            await calls.add()
            return .success("Signed in.")
        }
        let port = try await server.start(preferredPort: 0)
        defer { server.stop() }
        let attempt = TrackerSignIn(service: .aniList, returnTo: .localNetwork(URL(string: "http://192.168.1.20:\(port)/CODE/")!),
                                    nonce: "N")
        server.begin(attempt)
        let url = URL(string: "http://127.0.0.1:\(port)/CODE/callback?access_token=tok&expires_in=100&state=\(attempt.state)")!
        let (_, first) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((first as? HTTPURLResponse)?.statusCode, 200)
        let (_, second) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((second as? HTTPURLResponse)?.statusCode, 422)
        let n = await calls.value
        XCTAssertEqual(n, 1)
    }

    private actor Counter {
        var value = 0
        func add() { value += 1 }
    }
    #endif

    func testReturnAddressesArePrivateHTTPOnly() {
        for ok in ["http://192.168.1.20:8792/C/", "http://10.0.0.5:80/", "http://172.20.1.1:8792/", "http://169.254.3.4:1/"] {
            XCTAssertTrue(TrackerReturnAddress.isAllowed(URL(string: ok)!), ok)
        }
        for bad in ["https://192.168.1.20:8792/", "http://192.168.1.20/", "http://example.com:80/", "http://8.8.8.8:80/",
                    "http://172.32.0.1:80/", "http://u@192.168.1.2:80/", "http://192.168.1:80/"] {
            XCTAssertFalse(TrackerReturnAddress.isAllowed(URL(string: bad)!), bad)
        }
    }
}

final class TrackerLinkingTests: XCTestCase {
    let profile = UUID()
    let ref = SeriesRef(serverID: UUID(), seriesID: "7")

    private func makeSync(_ fakes: [TrackerService: FakeTracker]) -> (TrackerSync, TrackerStore) {
        let store = TrackerStore(backing: InMemoryKeyValueStore())
        let sync = TrackerSync(configuration: TrackerConfiguration(aniListClientID: "1", myAnimeListClientID: "m"),
                               tokens: InMemoryTrackerTokenStore(), store: store) { service, _, _, _ in fakes[service]! }
        return (sync, store)
    }

    private func signIn(_ sync: TrackerSync, _ service: TrackerService) async throws {
        try await sync.completeSignIn(TrackerSignIn(service: service, returnTo: .app),
                                      outcome: .token(TrackerToken(accessToken: "t")), profile: profile, isGuest: false)
    }

    func testServerWebLinksLinkSignedInTrackersOnly() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, store) = makeSync([.aniList: ani, .myAnimeList: FakeTracker(.myAnimeList)])
        try await signIn(sync, .aniList)
        let links = [URL(string: "https://anilist.co/manga/30013/x")!, URL(string: "https://myanimelist.net/manga/13")!]
        let linked = await sync.autoLink(ref, webLinks: links, profile: profile, isGuest: false)
        XCTAssertEqual(linked, [.aniList], "not signed in to MyAnimeList")
        XCTAssertEqual(store.data(profile: profile).links(for: ref)[.aniList]?.mediaID, 30013)
        XCTAssertTrue(store.data(profile: profile).links(for: ref)[.aniList]?.fromServerMetadata == true)
        // A link the person picked is never replaced.
        sync.link(TrackerMedia(service: .aniList, id: 99, title: "Picked"), to: ref, profile: profile, isGuest: false)
        let again = await sync.autoLink(ref, webLinks: links, profile: profile, isGuest: false)
        XCTAssertEqual(again, [])
        XCTAssertEqual(store.data(profile: profile).links(for: ref)[.aniList]?.mediaID, 99)
        // Guests never link.
        let other = SeriesRef(serverID: UUID(), seriesID: "8")
        let guest = await sync.autoLink(other, webLinks: links, profile: profile, isGuest: true)
        XCTAssertEqual(guest, [])
        sync.link(TrackerMedia(service: .aniList, id: 5, title: "S"), to: other, profile: profile, isGuest: true)
        XCTAssertTrue(store.data(profile: profile).links(for: other).isEmpty)
    }

    func testSavingTheLastPageAgainDoesntAskTheTrackerAgain() async throws {
        let ani = FakeTracker(.aniList)
        let (sync, _) = makeSync([.aniList: ani])
        try await signIn(sync, .aniList)
        sync.link(TrackerMedia(service: .aniList, id: 5, title: "S"), to: ref, profile: profile, isGuest: false)
        let chapter = [Chapter(id: "c", seriesRef: ref, title: "Chapter 4", number: 1, pageCount: 3, isRead: true)]
        await sync.recordFinished(series: ref, chapters: chapter, profile: profile, isGuest: false)
        await sync.recordFinished(series: ref, chapters: chapter, profile: profile, isGuest: false)
        XCTAssertEqual(ani.saves.count, 1)
        let next = [Chapter(id: "d", seriesRef: ref, title: "Chapter 5", number: 2, pageCount: 3, isRead: true)]
        await sync.recordFinished(series: ref, chapters: next, profile: profile, isGuest: false)
        XCTAssertEqual(ani.saves.map(\.progress), [4, 5])
    }

    func testKavitaWebLinks() {
        XCTAssertEqual(KavitaClient.webLinks("https://anilist.co/manga/1, ftp://x, https://myanimelist.net/manga/2,"),
                       [URL(string: "https://anilist.co/manga/1")!, URL(string: "https://myanimelist.net/manga/2")!])
        XCTAssertEqual(KavitaClient.webLinks(nil), [])
    }
}

/// Answers in order, whatever is asked.
private final class Answers: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [(Int, String)]
    private var seconds: [Double] = []
    var waits: [Double] { lock.withLock { seconds } }

    init(_ answers: [(Int, String)]) { self.answers = answers }

    func waited(_ time: Double) { lock.withLock { seconds.append(time) } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = lock.withLock { answers.removeFirst() }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}
