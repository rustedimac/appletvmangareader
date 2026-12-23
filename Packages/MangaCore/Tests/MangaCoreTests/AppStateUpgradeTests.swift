import XCTest
@testable import MangaCore

/// Saved `AppState` JSON exactly as each past build wrote it (JSONEncoder,
/// `.sortedKeys`, dates as seconds since 2001). An app update must load
/// every one of these without losing a profile, favorite or page.
///
/// These are the early, small shapes. Newer snapshots are files in
/// `Fixtures/SavedData`, checked field by field by `SavedDataUpgradeTests`:
/// when a PR changes the shape of anything `AppState` stores, add a new file
/// there (see that test and docs/UPGRADE_SAFETY.md).
/// Titles are fictional and hosts are generic.
enum AppStateFixtures {
    static let meID = "0E5B8C3A-1111-4A7B-9C3D-000000000001"
    static let kidID = "0E5B8C3A-2222-4A7B-9C3D-000000000002"
    static let kavitaID = "5A1D2C3B-AAAA-4E5F-8A9B-00000000000A"
    static let suwayomiID = "5A1D2C3B-BBBB-4E5F-8A9B-00000000000B"

    /// Foundation through the reader menu and webtoon reader (#1 to #10).
    static let v1Foundation = #"""
    {"activeProfileID":"0E5B8C3A-2222-4A7B-9C3D-000000000002","profileData":{"0E5B8C3A-1111-4A7B-9C3D-000000000001":{"defaultReaderSettings":{"background":"black","direction":"rightToLeft","firstPageAlone":true,"layout":"double","mode":"paged","shiftPairing":false,"webtoonScrollStep":0.75,"webtoonWidth":0.6},"favorites":[{"addedAt":785000000,"series":{"coverURL":"http:\/\/kavita.local:5000\/api\/image\/series-cover?seriesId=12","libraryID":"1","ref":{"serverID":"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A","seriesID":"12"},"title":"Lantern Harbor","unreadCount":3}}],"progress":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12":{"chapterID":"104","page":17,"readChapterIDs":["101","102","103"],"updatedAt":785000100.5}},"readerOverrides":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12":{"background":"gray","direction":"leftToRight","firstPageAlone":false,"layout":"single","mode":"webtoon","shiftPairing":true,"webtoonScrollStep":0.5,"webtoonWidth":0.8}},"serverSettings":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A":{"syncProgressToServer":true},"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B":{"syncProgressToServer":true}}},"0E5B8C3A-2222-4A7B-9C3D-000000000002":{"defaultReaderSettings":{"background":"white","direction":"leftToRight","firstPageAlone":true,"layout":"double","mode":"paged","shiftPairing":false,"webtoonScrollStep":0.75,"webtoonWidth":0.6},"favorites":[],"progress":{"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B|7":{"chapterID":"70","page":4,"readChapterIDs":[],"updatedAt":785000200}},"readerOverrides":{},"serverSettings":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A":{"syncProgressToServer":true},"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B":{"syncProgressToServer":false}}}},"profiles":[{"colorIndex":0,"id":"0E5B8C3A-1111-4A7B-9C3D-000000000001","name":"Me","symbol":"person.fill"},{"colorIndex":1,"id":"0E5B8C3A-2222-4A7B-9C3D-000000000002","name":"Kid","symbol":"star.fill"}],"servers":[{"baseURL":"http:\/\/kavita.local:5000","id":"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A","kind":"kavita","name":"Kavita"},{"baseURL":"http:\/\/suwayomi.local:4567","id":"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B","kind":"suwayomi","name":"Suwayomi"}],"version":1}
    """#

    /// Adds the library/category picker (#12): `selectedCategoryIDs` on
    /// server settings and `categoryIDs` on saved series.
    static let v1LibrarySelection = #"""
    {"activeProfileID":"0E5B8C3A-2222-4A7B-9C3D-000000000002","profileData":{"0E5B8C3A-1111-4A7B-9C3D-000000000001":{"defaultReaderSettings":{"background":"black","direction":"rightToLeft","firstPageAlone":true,"layout":"double","mode":"paged","shiftPairing":false,"webtoonScrollStep":0.75,"webtoonWidth":0.6},"favorites":[{"addedAt":785000000,"series":{"coverURL":"http:\/\/kavita.local:5000\/api\/image\/series-cover?seriesId=12","libraryID":"1","ref":{"serverID":"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A","seriesID":"12"},"title":"Lantern Harbor","unreadCount":3}},{"addedAt":785000050,"series":{"categoryIDs":["0","2"],"ref":{"serverID":"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B","seriesID":"7"},"title":"Paper Comet"}}],"progress":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12":{"chapterID":"104","page":17,"readChapterIDs":["101","102","103"],"updatedAt":785000100.5}},"readerOverrides":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12":{"background":"gray","direction":"leftToRight","firstPageAlone":false,"layout":"single","mode":"webtoon","shiftPairing":true,"webtoonScrollStep":0.5,"webtoonWidth":0.8}},"serverSettings":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A":{"selectedCategoryIDs":["1","3"],"syncProgressToServer":true},"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B":{"syncProgressToServer":true}}},"0E5B8C3A-2222-4A7B-9C3D-000000000002":{"defaultReaderSettings":{"background":"white","direction":"leftToRight","firstPageAlone":true,"layout":"double","mode":"paged","shiftPairing":false,"webtoonScrollStep":0.75,"webtoonWidth":0.6},"favorites":[],"progress":{"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B|7":{"chapterID":"70","page":4,"readChapterIDs":[],"updatedAt":785000200}},"readerOverrides":{},"serverSettings":{"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A":{"syncProgressToServer":true},"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B":{"selectedCategoryIDs":[],"syncProgressToServer":false}}}},"profiles":[{"colorIndex":0,"id":"0E5B8C3A-1111-4A7B-9C3D-000000000001","name":"Me","symbol":"person.fill"},{"colorIndex":1,"id":"0E5B8C3A-2222-4A7B-9C3D-000000000002","name":"Kid","symbol":"star.fill"}],"servers":[{"baseURL":"http:\/\/kavita.local:5000","id":"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A","kind":"kavita","name":"Kavita"},{"baseURL":"http:\/\/suwayomi.local:4567","id":"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B","kind":"suwayomi","name":"Suwayomi"}],"version":1}
    """#

    /// Adds mark unread (#11): `unreadChapterIDs` and
    /// `ignoresServerProgress` on progress, written only when set.
    static let v1MarkUnread = v1LibrarySelection.replacingOccurrences(
        of: #""chapterID":"70","page":4,"readChapterIDs":[],"updatedAt":785000200}"#,
        with: #""chapterID":"70","page":4,"readChapterIDs":[],"unreadChapterIDs":["69"],"updatedAt":785000200},"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B|8":{"chapterID":"","ignoresServerProgress":true,"page":0,"readChapterIDs":[],"updatedAt":785000300}"#)

    /// Adds read progress sync (#15): `series` (for the local Continue
    /// Reading row) and `pending` (changes the server hasn't confirmed) on
    /// progress, written only when set.
    static let v1ReadSync = v1MarkUnread.replacingOccurrences(
        of: #""chapterID":"70","page":4,"readChapterIDs":[],"unreadChapterIDs":["69"],"updatedAt":785000200}"#,
        with: #""chapterID":"70","page":4,"pending":[{"at":785000200,"chapterID":"70","completed":false,"page":4}],"readChapterIDs":[],"series":{"categoryIDs":["0","2"],"ref":{"serverID":"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B","seriesID":"7"},"title":"Paper Comet"},"unreadChapterIDs":["69"],"updatedAt":785000200}"#)

    /// Every shape a shipped or merged build has written, oldest first.
    static let all: [(name: String, json: String)] = [
        ("v1 foundation (#1-#10)", v1Foundation),
        ("v1 library selection (#12)", v1LibrarySelection),
        ("v1 mark unread (#11)", v1MarkUnread),
        ("v1 read sync (#15)", v1ReadSync),
    ]
}

final class AppStateUpgradeTests: XCTestCase {
    typealias F = AppStateFixtures
    let me = UUID(uuidString: F.meID)!
    let kid = UUID(uuidString: F.kidID)!
    let kavita = UUID(uuidString: F.kavitaID)!
    let suwayomi = UUID(uuidString: F.suwayomiID)!

    private func makeStore(with json: String) -> (StateStore, InMemoryKeyValueStore) {
        let backing = InMemoryKeyValueStore()
        backing.set(Data(json.utf8), forKey: StateStore.key)
        return (StateStore(backing: backing), backing)
    }

    func testEveryFixtureKeepsEverything() throws {
        for (name, json) in F.all {
            let (store, backing) = makeStore(with: json)
            let s = store.load()
            XCTAssertEqual(store.lastLoad, .decoded, name)
            XCTAssertNil(backing.data(forKey: StateStore.backupKey), name)

            // Profiles and the active one.
            XCTAssertEqual(s.profiles.map(\.name), ["Me", "Kid"], name)
            XCTAssertEqual(s.profiles.map(\.symbol), ["person.fill", "star.fill"], name)
            XCTAssertEqual(s.activeProfile?.id, kid, name)

            // Servers.
            XCTAssertEqual(s.servers.map(\.kind), [.kavita, .suwayomi], name)
            XCTAssertEqual(s.server(kavita)?.baseURL.absoluteString, "http://kavita.local:5000", name)
            XCTAssertEqual(s.server(kavita)?.alternateURLs, [], name)

            // Reading progress, to the page.
            let lantern = SeriesRef(serverID: kavita, seriesID: "12")
            let p = try XCTUnwrap(s.progress(lantern, profile: me), name)
            XCTAssertEqual(p.chapterID, "104", name)
            XCTAssertEqual(p.page, 17, name)
            XCTAssertEqual(p.readChapterIDs, ["101", "102", "103"], name)
            XCTAssertEqual(p.updatedAt, Date(timeIntervalSinceReferenceDate: 785000100.5), name)
            let comet = SeriesRef(serverID: suwayomi, seriesID: "7")
            XCTAssertEqual(s.progress(comet, profile: kid)?.page, 4, name)
            XCTAssertNil(s.progress(comet, profile: me), "progress stays per profile: \(name)")

            // Favorites.
            let favorites = s.favorites(profile: me)
            XCTAssertTrue(favorites.contains { $0.series.title == "Lantern Harbor" && $0.series.libraryID == "1" }, name)
            XCTAssertTrue(s.favorites(profile: kid).isEmpty, name)

            // Sync choices: Kid reads the shared Suwayomi server locally.
            XCTAssertTrue(s.serverSettings(profile: me, server: suwayomi).syncProgressToServer, name)
            XCTAssertFalse(s.serverSettings(profile: kid, server: suwayomi).syncProgressToServer, name)

            // Reader settings: profile defaults and per-series overrides.
            XCTAssertEqual(s.readerSettings(for: comet, profile: kid).background, .white, name)
            let override = s.readerSettings(for: lantern, profile: me)
            XCTAssertEqual(override.mode, .webtoon, name)
            XCTAssertEqual(override.direction, .leftToRight, name)
            XCTAssertEqual(override.webtoonWidth, 0.8, name)
            // Saved as Cover on Its Own Page off + Shift by one: read back as one
            // Cover on Its Own Page value with the same layout.
            XCTAssertTrue(override.firstPageAlone, name)
            XCTAssertFalse(override.shiftPairing, name)
        }
    }

    func testFieldsAddedLaterGetDefaults() throws {
        // Saved before #12: every library is selected.
        let old = AppStateFixtures.v1Foundation
        let s = StateStore(backing: { let b = InMemoryKeyValueStore(); b.set(Data(old.utf8), forKey: StateStore.key); return b }()).load()
        XCTAssertNil(s.selectedCategories(profile: me, server: kavita))
        XCTAssertNil(s.favorites(profile: me).first?.series.categoryIDs)

        // Saved by #12: the selection is kept, including "none".
        let (store, _) = makeStore(with: F.v1LibrarySelection)
        let n = store.load()
        XCTAssertEqual(n.selectedCategories(profile: me, server: kavita), ["1", "3"])
        XCTAssertEqual(n.selectedCategories(profile: kid, server: suwayomi), [])
        XCTAssertEqual(n.favorites(profile: me).first?.series.categoryIDs, ["0", "2"])
    }

    func testMarkUnreadFieldsSurvive() throws {
        XCTAssertNotEqual(F.v1MarkUnread, F.v1LibrarySelection)
        let (store, _) = makeStore(with: F.v1MarkUnread)
        let s = store.load()
        XCTAssertEqual(store.lastLoad, .decoded)
        XCTAssertEqual(s.progress(SeriesRef(serverID: suwayomi, seriesID: "7"), profile: kid)?.unreadChapterIDs, ["69"])
        XCTAssertEqual(s.progress(SeriesRef(serverID: suwayomi, seriesID: "8"), profile: kid)?.ignoresServerProgress, true)
        // Older shapes default to nothing marked.
        let old = makeStore(with: F.v1Foundation).0.load()
        XCTAssertEqual(old.progress(SeriesRef(serverID: suwayomi, seriesID: "7"), profile: kid)?.unreadChapterIDs, [])
    }

    func testReadSyncFieldsSurvive() throws {
        XCTAssertNotEqual(F.v1ReadSync, F.v1MarkUnread)
        let comet = SeriesRef(serverID: suwayomi, seriesID: "7")
        let (store, _) = makeStore(with: F.v1ReadSync)
        let s = store.load()
        XCTAssertEqual(store.lastLoad, .decoded)
        let p = try XCTUnwrap(s.progress(comet, profile: kid))
        XCTAssertEqual(p.pending, [PendingProgress(chapterID: "70", page: 4, completed: false,
                                                   at: Date(timeIntervalSinceReferenceDate: 785000200))])
        XCTAssertEqual(p.series?.title, "Paper Comet")
        XCTAssertEqual(p.unreadChapterIDs, ["69"])
        // State saved before #15 has nothing queued and no saved series.
        let old = makeStore(with: F.v1MarkUnread).0.load()
        let o = try XCTUnwrap(old.progress(comet, profile: kid))
        XCTAssertTrue(o.pending.isEmpty)
        XCTAssertNil(o.series)
    }

    func testEveryFixtureSurvivesSaveAndReload() {
        for (name, json) in F.all {
            let (store, backing) = makeStore(with: json)
            let loaded = store.load()
            store.save(loaded)
            let again = StateStore(backing: backing)
            XCTAssertEqual(again.load(), loaded, name)
            XCTAssertEqual(again.lastLoad, .decoded, name)
        }
    }

    func testCurrentStateRoundTripsWithEveryField() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        let server = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://kavita.local")!)
        s.addServer(server)
        s.addProfile(name: "B", symbol: "star.fill")
        let ref = SeriesRef(serverID: server.id, seriesID: "1")
        s.setFavorite(SeriesSummary(ref: ref, title: "A", coverURL: URL(string: "http://kavita.local/c.png"),
                                    unreadCount: 2, libraryID: "1", categoryIDs: ["1"]), true, profile: p,
                      now: Date(timeIntervalSinceReferenceDate: 1))
        s.recordProgress(ref, chapterID: "9", page: 3, completed: true, profile: p,
                         now: Date(timeIntervalSinceReferenceDate: 2))
        s.setReaderSettings(.webtoonDefault, for: ref, profile: p)
        s.setSelectedCategories(["1"], profile: p, server: server.id)
        s.setContentFilter(ContentFilter(hiddenGenres: ["Horror"], maxAgeRating: .teen), profile: p)
        s.setContentRules(ContentRules(filter: ContentFilter(blurredGenres: ["Romance"]),
                                   categoryLevels: [server.id.uuidString: ["2": .blurred]]))
        s.setRequiresPINToOpen(true, profile: p)
        let backing = InMemoryKeyValueStore()
        StateStore(backing: backing).save(s)
        let store = StateStore(backing: backing)
        XCTAssertEqual(store.load(), s)
        XCTAssertEqual(store.lastLoad, .decoded)
    }

    // MARK: Damaged or unexpected data

    func testOneBadEntryCostsOnlyThatEntry() throws {
        // A favorite with a broken ref (e.g. written by a buggy build).
        let damaged = F.v1LibrarySelection.replacingOccurrences(
            of: #"{"categoryIDs":["0","2"],"ref":{"serverID":"5A1D2C3B-BBBB-4E5F-8A9B-00000000000B","seriesID":"7"}"#,
            with: #"{"categoryIDs":["0","2"],"ref":{"serverID":"not-a-uuid","seriesID":"7"}"#)
        XCTAssertNotEqual(damaged, F.v1LibrarySelection)
        let (store, backing) = makeStore(with: damaged)
        let s = store.load()
        XCTAssertEqual(store.lastLoad, .salvaged)
        XCTAssertEqual(s.favorites(profile: me).map(\.series.title), ["Lantern Harbor"])
        XCTAssertEqual(s.progress(SeriesRef(serverID: kavita, seriesID: "12"), profile: me)?.page, 17)
        XCTAssertEqual(s.progress(SeriesRef(serverID: suwayomi, seriesID: "7"), profile: kid)?.page, 4)
        XCTAssertEqual(s.profiles.count, 2)
        XCTAssertEqual(s.servers.count, 2)
        XCTAssertEqual(s.readerSettings(for: SeriesRef(serverID: kavita, seriesID: "12"), profile: me).mode, .webtoon)
        // The original is kept for a later fix.
        XCTAssertEqual(backing.data(forKey: StateStore.backupKey), Data(damaged.utf8))
    }

    func testUnreadableProfileListStillKeepsProgress() throws {
        let damaged = F.v1Foundation.replacingOccurrences(of: #""profiles":["#, with: #""profiles":7,"oldProfiles":["#)
        let (store, _) = makeStore(with: damaged)
        let s = store.load()
        XCTAssertEqual(store.lastLoad, .salvaged)
        XCTAssertEqual(Set(s.profiles.map(\.id)), [me, kid])
        XCTAssertEqual(s.activeProfile?.id, kid)
        XCTAssertEqual(s.progress(SeriesRef(serverID: kavita, seriesID: "12"), profile: me)?.page, 17)
    }

    func testDamagedProfileKeepsItsFilterAndPINRule() throws {
        // Added by #19: older saves have no filter and open freely.
        let old = makeStore(with: F.v1MarkUnread).0.load()
        XCTAssertEqual(old.contentFilter(profile: kid), .none)
        XCTAssertFalse(old.requiresPINToOpen(profile: kid))

        // A bad favorite on the kid's profile must not drop its filter or
        // its PIN rule along with it.
        let kidData = #""0E5B8C3A-2222-4A7B-9C3D-000000000002":{"#
        let damaged = F.v1MarkUnread.replacingOccurrences(
            of: kidData + #""defaultReaderSettings""#,
            with: kidData + #""contentFilter":{"hiddenGenres":["Horror"],"hiddenTags":[],"hideUnrated":true,"maxAgeRating":6},"favorites":[{"broken":1}],"requiresPINToOpen":true,"defaultReaderSettings""#)
            .replacingOccurrences(of: #""favorites":[],"progress":{"5A1D2C3B-BBBB"#, with: #""progress":{"5A1D2C3B-BBBB"#)
        XCTAssertNotEqual(damaged, F.v1MarkUnread)
        let (store, _) = makeStore(with: damaged)
        let s = store.load()
        XCTAssertEqual(store.lastLoad, .salvaged)
        XCTAssertTrue(s.requiresPINToOpen(profile: kid))
        XCTAssertTrue(s.contentFilter(profile: kid).isGenreHidden("Horror"))
        XCTAssertTrue(s.contentFilter(profile: kid).hideUnrated)
        XCTAssertEqual(s.progress(SeriesRef(serverID: suwayomi, seriesID: "7"), profile: kid)?.page, 4)
    }

    /// Content levels that are there but can't be read become the strictest
    /// age limit, never none. Everything else still loads.
    func testUnreadableContentLevelsAreTheStrictestNotNone() throws {
        let saved = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
        let newer: [String: Any] = ["id": UUID().uuidString, "kind": "fromANewerBuild", "name": "New", "baseURL": "http://new.local"]
        func check(_ rules: Any, extraServer: Bool = false, _ outcome: AppStateUpgrade.Outcome, line: UInt = #line) throws -> ContentFilter {
            var json = saved
            json["contentRules"] = rules
            if extraServer { json["servers"] = try XCTUnwrap(json["servers"] as? [Any]) + [newer] }
            let (state, got) = try AppStateUpgrade.decode(SavedJSON.data(json))
            XCTAssertEqual(got, outcome, line: line)
            XCTAssertEqual(state.servers.map(\.id), [kavita, suwayomi], line: line)
            XCTAssertEqual(state.profiles.map(\.id), [me, kid], line: line)
            let filter = state.contentFilter(profile: kid, server: kavita)
            XCTAssertEqual(filter.maxAgeRating, AgeRating.allCases.min(), line: line)
            XCTAssertEqual(filter.ageLimitLevel, .hidden, line: line)
            XCTAssertTrue(filter.hidesRating(nil), "unrated series are hidden", line: line)
            XCTAssertTrue(filter.hidesRating(.everyone), line: line)
            return filter
        }
        _ = try check("fromANewerBuild", .salvaged)
        _ = try check("fromANewerBuild", extraServer: true, .salvaged)
        // Only one part is damaged: everything readable stays.
        let filter = try check(["filter": 7, "categoryLevels": [F.kavitaID: ["1": "hidden"]]], .salvaged)
        XCTAssertEqual(filter.hiddenCategoryIDs, ["1"])
        let genres = try check(["filter": ["hiddenGenres": ["Action", ["name": "Horror"]], "hiddenTags": ["Sea"]]], .salvaged)
        XCTAssertEqual(genres.hiddenGenres, ["Action"])
        XCTAssertEqual(genres.hiddenTags, ["Sea"])
        _ = try check(["filter": ["hiddenGenres": [], "hiddenTags": "Sea"]], .salvaged)
        _ = try check(["filter": [:], "categoryLevels": "fromANewerBuild"], .salvaged)
        let libraries = try check(["filter": [:], "categoryLevels": [F.suwayomiID: 7, F.kavitaID: ["1": "hidden"]]], .salvaged)
        XCTAssertEqual(libraries.hiddenCategoryIDs, ["1"])
        let adult = try check(["filter": [:], "adultCategories": [F.kavitaID: ["2", 5]]], .salvaged)
        XCTAssertEqual(adult.hiddenCategoryIDs, ["2"])
    }

    /// The same on a server only one profile uses, which otherwise follows
    /// that profile's own levels.
    func testUnreadableLevelsReachAServerOnlyOneProfileUses() throws {
        for rules in ["fromANewerBuild", ["filter": [:], "categoryLevels": [F.kavitaID: 7]]] as [Any] {
            var json = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
            json["contentRules"] = rules
            var (state, _) = try AppStateUpgrade.decode(SavedJSON.data(json))
            let i = try XCTUnwrap(state.servers.firstIndex { $0.id == kavita })
            state.servers[i].onlyForProfileID = kid
            XCTAssertTrue(state.isPrivate(kavita, to: kid))
            XCTAssertTrue(state.contentFilter(profile: kid, server: kavita).hidesRating(.everyone), "\(rules)")
        }
    }

    /// One library level that can't be read hides that library; the others
    /// keep theirs, and so do the genres. The same for unrated series.
    func testAnUnreadableLibraryLevelIsHidden() throws {
        var json = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
        json["contentRules"] = ["filter": ["hiddenGenres": ["Horror"], "hideUnrated": "fromANewerBuild"],
                                "categoryLevels": [F.kavitaID: ["1": "blurred", "2": 5]]]
        let (state, outcome) = try AppStateUpgrade.decode(SavedJSON.data(json))
        XCTAssertEqual(outcome, .salvaged)
        XCTAssertEqual(state.rules.filter, ContentFilter(hiddenGenres: ["Horror"], hideUnrated: true))
        XCTAssertEqual(state.rules.levels(server: kavita), ["1": .blurred, "2": .hidden])
    }

    /// A Not Tracked entry that can't be read costs only itself, and what
    /// was saved is kept.
    func testAnUnreadableNotTrackedEntryCostsOnlyItself() throws {
        var json = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
        json["contentRules"] = ["filter": [:] as [String: Any],
                                "untrackedCategories": [F.suwayomiID: 7, F.kavitaID: ["4", 5, "*"] as [Any]] as [String: Any]]
        let (state, outcome) = try AppStateUpgrade.decode(SavedJSON.data(json))
        XCTAssertEqual(state.rules.untrackedCategoryIDs(server: kavita), ["4", "*"])
        XCTAssertEqual(state.rules.untrackedCategoryIDs(server: suwayomi), [])
        XCTAssertFalse(state.rules.isActive, "nothing is hidden because of it")
        XCTAssertEqual(outcome, .salvaged)
    }

    /// What was saved is kept when content levels had to be replaced.
    func testUnreadableContentLevelsKeepACopyOfTheOriginal() throws {
        let unreadable: [[String: Any]] = [
            ["hiddenGenres": "fromANewerBuild"],
            // These names stay Hidden, so their own level is what's lost.
            ["hiddenGenres": ["Action", "Horror"], "genreLevels": ["Action": "offHome", "Horror": 5] as [String: Any]],
            ["hiddenTags": ["Gore"], "blurredTags": "fromANewerBuild"],
            ["maxAgeRating": 8, "ageLimitLevel": "fromANewerBuild"],
        ]
        for filter in unreadable {
            var json = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
            json["contentRules"] = ["filter": filter]
            let saved = try SavedJSON.data(json)
            let backing = InMemoryKeyValueStore()
            backing.set(saved, forKey: StateStore.key)
            _ = StateStore(backing: backing).load()
            XCTAssertEqual(backing.data(forKey: StateStore.backupKey), saved, "\(filter)")
        }
    }

    /// Whether a profile asks for its PIN is there but can't be read: it
    /// asks. Never set stays off.
    func testUnreadablePINRuleAsksForThePIN() throws {
        for (value, asks) in [("fromANewerBuild", true), (true, true), (false, false), (NSNull(), false)] as [(Any, Bool)] {
            var json = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
            var data = try XCTUnwrap(json["profileData"] as? [String: [String: Any]])
            data[F.kidID]?["requiresPINToOpen"] = value
            json["profileData"] = data
            let (state, _) = try AppStateUpgrade.decode(SavedJSON.data(json))
            XCTAssertEqual(state.requiresPINToOpen(profile: kid), asks, "\(value)")
            XCTAssertFalse(state.requiresPINToOpen(profile: me))
        }
    }

    /// The same when none of a profile's data can be read. A profile that
    /// has none saved doesn't ask.
    func testProfileDataThatCannotBeReadAsksForThePIN() throws {
        let saved = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
        for (damaged, asking) in [([F.kidID: "damaged"], [kid]), ("damaged", [me, kid]), ([:], []), (NSNull(), [])] as [(Any, [UUID])] {
            var json = saved
            json["profileData"] = damaged
            let (state, _) = try AppStateUpgrade.decode(SavedJSON.data(json))
            XCTAssertEqual(state.profiles.map(\.id), [me, kid])
            XCTAssertEqual(state.profiles.map(\.id).filter { state.requiresPINToOpen(profile: $0) }, asking, "\(damaged)")
            XCTAssertEqual(state.profiles.map(\.id).filter { state.contentFilter(profile: $0).hidesRating(nil) }, asking, "\(damaged)")
        }
    }

    /// A profile's own levels, for servers only it uses, follow the same rule.
    func testUnreadableProfileLevelsAreTheStrictestNotNone() throws {
        var json = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
        var data = try XCTUnwrap(json["profileData"] as? [String: [String: Any]])
        data[F.kidID]?["contentFilter"] = "fromANewerBuild"
        json["profileData"] = data
        let (state, outcome) = try AppStateUpgrade.decode(SavedJSON.data(json))
        XCTAssertEqual(outcome, .salvaged)
        XCTAssertTrue(state.contentFilter(profile: kid).hidesRating(nil))
        XCTAssertTrue(state.contentFilter(profile: kid).hidesRating(.everyone))
    }

    /// Levels nobody has set stay that way, and the next save holds none.
    func testStateWithoutContentLevelsStaysWithoutThem() throws {
        let saved = try XCTUnwrap(SavedJSON.parse(Data(F.v1LibrarySelection.utf8)) as? [String: Any])
        for (rules, damaged) in [(nil, false), (NSNull(), false), (nil, true)] as [(Any?, Bool)] {
            var json = saved
            json["contentRules"] = rules
            if damaged { json["servers"] = [["kind": "fromANewerBuild"]] }
            let (state, outcome) = try AppStateUpgrade.decode(SavedJSON.data(json))
            XCTAssertEqual(outcome, damaged ? .salvaged : .decoded)
            XCTAssertNil(state.contentRules)
            XCTAssertEqual(state.contentFilter(profile: kid, server: kavita), .none)
            let again = try XCTUnwrap(SavedJSON.parse(JSONEncoder().encode(state)) as? [String: Any])
            XCTAssertNil(again["contentRules"])
        }
    }

    func testGarbageStartsFreshButIsKept() {
        let garbage = Data("{not json".utf8)
        let backing = InMemoryKeyValueStore()
        backing.set(garbage, forKey: StateStore.key)
        let store = StateStore(backing: backing)
        let s = store.load()
        XCTAssertEqual(store.lastLoad, .unreadable)
        XCTAssertEqual(s.profiles.count, 1)
        XCTAssertEqual(backing.data(forKey: StateStore.backupKey), garbage)

        // Saving the fresh state doesn't touch the backup, and a second bad
        // load doesn't replace the first backup.
        store.save(s)
        backing.set(Data("[]".utf8), forKey: StateStore.key)
        _ = store.load()
        XCTAssertEqual(backing.data(forKey: StateStore.backupKey), garbage)
        // The newer damaged save is kept too, under its own key.
        XCTAssertEqual(backing.data(forKey: StateStore.latestBackupKey), Data("[]".utf8))

        // A third copy only while both backups fit the budget.
        let big = Data(repeating: UInt8(ascii: "x"), count: StateStore.backupBudget)
        backing.set(big, forKey: StateStore.key)
        _ = store.load()
        XCTAssertEqual(backing.data(forKey: StateStore.latestBackupKey), Data("[]".utf8), "too big to keep a third copy")
    }

    func testStateFromANewerBuildStillLoads() throws {
        // Downgrade (e.g. TestFlight to App Store): unknown fields and a
        // higher version are ignored, everything known is kept.
        let newer = F.v1LibrarySelection
            .replacingOccurrences(of: #""version":1"#, with: #""version":99,"somethingNew":{"a":[1,2]}"#)
            .replacingOccurrences(of: #""page":17,"#, with: #""page":17,"futureField":true,"#)
        let (store, _) = makeStore(with: newer)
        let s = store.load()
        XCTAssertEqual(store.lastLoad, .decoded)
        XCTAssertEqual(s.progress(SeriesRef(serverID: kavita, seriesID: "12"), profile: me)?.page, 17)
    }

    func testMigrateLeavesCurrentDataAloneAndStampsVersion() throws {
        let current = Data(F.v1LibrarySelection.utf8)
        XCTAssertEqual(try AppStateUpgrade.migrate(current), current)

        // No version at all is treated as version 1.
        let unversioned = F.v1Foundation.replacingOccurrences(of: #","version":1"#, with: "")
        XCTAssertNotEqual(unversioned, F.v1Foundation)
        let (state, outcome) = try AppStateUpgrade.decode(Data(unversioned.utf8))
        XCTAssertEqual(outcome, .decoded)
        XCTAssertEqual(state.version, AppState.currentVersion)
        XCTAssertEqual(state.profiles.count, 2)
    }

    func testFixturesMatchTheCurrentVersion() {
        // Bumping `AppState.currentVersion` needs a migration step and a
        // fixture of the old version; this fails as a reminder.
        XCTAssertEqual(AppState.currentVersion, 1,
                       "Add an AppStateUpgrade.step and a fixture for the previous version")
    }
}
