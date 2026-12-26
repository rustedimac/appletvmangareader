import XCTest
@testable import MangaCore

final class FavoritesSortTests: XCTestCase {
    let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local")!)
    let suwayomi = ServerConfig(kind: .suwayomi, name: "Attic Suwayomi", baseURL: URL(string: "http://suwayomi.local")!)

    /// Four favorites with distinct values for every key:
    /// - favorited: B newest, D, A, C oldest
    /// - updated: D newest, B, C, A oldest
    /// - last read: C newest, A; B and D never
    /// - unread: C 9, D 6, A 4, B unknown
    /// - server: C on "Attic Suwayomi", the rest on "Kavita"
    func makeState() -> (AppState, UUID) {
        var s = AppState.initial()
        s.addServer(kavita)
        s.addServer(suwayomi)
        let p = s.profiles[0].id
        let t = Date(timeIntervalSince1970: 1_000_000)
        func add(_ id: String, _ title: String, server: ServerConfig, favorited: Double, updated: Double, unread: Int?) {
            let summary = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: title, coverURL: nil)
            s.setFavorite(summary, true, profile: p, now: t.addingTimeInterval(favorited))
            let chapters = (0..<(unread ?? 0)).map {
                Chapter(id: "\(id)-\($0)", seriesRef: summary.ref, title: "C", number: Double($0), pageCount: 1,
                        updatedAt: t.addingTimeInterval(updated))
            }
            if unread != nil {
                let detail = SeriesDetail(summary: summary, synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
                s.updateFavorite(from: detail, profile: p, now: t)
            }
        }
        add("a", "Alpha", server: kavita, favorited: 30, updated: 100, unread: 4)
        add("b", "beta", server: kavita, favorited: 40, updated: 300, unread: nil)
        add("c", "Gamma", server: suwayomi, favorited: 10, updated: 200, unread: 9)
        add("d", "Delta 10", server: kavita, favorited: 35, updated: 400, unread: 6)
        // B has no chapters loaded, so give its update date directly.
        s.mutateData(p) { data in
            let i = data.favorites.firstIndex { $0.series.ref.seriesID == "b" }!
            data.favorites[i].latestChapterAt = t.addingTimeInterval(300)
        }
        s.recordProgress(SeriesRef(serverID: suwayomi.id, seriesID: "c"), chapterID: "c-0", page: 1, completed: false,
                         profile: p, now: t.addingTimeInterval(900))
        s.recordProgress(SeriesRef(serverID: kavita.id, seriesID: "a"), chapterID: "a-0", page: 1, completed: false,
                         profile: p, now: t.addingTimeInterval(500))
        return (s, p)
    }

    func order(_ key: FavoritesSortKey, ascending: Bool? = nil) -> String {
        var (s, p) = makeState()
        s.setFavoritesSort(FavoritesSort(key: key, ascending: ascending ?? key.defaultAscending), profile: p)
        return s.sorted(s.favorites(profile: p), profile: p).map(\.series.ref.seriesID).joined()
    }

    func testEachKeyInItsNaturalDirection() {
        XCTAssertEqual(order(.dateFavorited), "bdac")
        XCTAssertEqual(order(.title), "abdc", "case-insensitive A to Z")
        XCTAssertEqual(order(.latestChapter), "dbca")
        XCTAssertEqual(order(.lastRead), "cabd", "never read last, by title")
        XCTAssertEqual(order(.unread), "cdab", "unknown last")
        XCTAssertEqual(order(.server), "cabd", "Attic before Kavita, then title")
    }

    func testReversedDirections() {
        XCTAssertEqual(order(.dateFavorited, ascending: true), "cadb")
        XCTAssertEqual(order(.title, ascending: false), "cdba")
        XCTAssertEqual(order(.latestChapter, ascending: true), "acbd")
        XCTAssertEqual(order(.lastRead, ascending: true), "acbd", "never read still last")
        XCTAssertEqual(order(.unread, ascending: true), "adcb", "unknown still last")
    }

    func testDefaultIsNewlyUpdatedFirst() {
        let (s, p) = makeState()
        XCTAssertEqual(s.favoritesSort(profile: p), FavoritesSort(key: .latestChapter, ascending: false))
        XCTAssertEqual(s.sorted(s.favorites(profile: p), profile: p).map(\.series.ref.seriesID).joined(), "dbca")
    }

    func testSelectingSwitchesAndReversedFlips() {
        let sort = FavoritesSort.default
        XCTAssertEqual(sort.selecting(.title), FavoritesSort(key: .title, ascending: true))
        XCTAssertEqual(sort.reversed().selecting(.latestChapter), sort.reversed(), "the same key keeps its order")
        XCTAssertEqual(sort.selecting(.dateFavorited), FavoritesSort(key: .dateFavorited, ascending: false))
        XCTAssertEqual(sort.selecting(.unread), FavoritesSort(key: .unread, ascending: false))
        XCTAssertEqual(sort.reversed().reversed(), sort)
        XCTAssertEqual(FavoritesSort(key: .title, ascending: true).directionLabel, "A to Z")
        XCTAssertEqual(FavoritesSort(key: .lastRead, ascending: false).directionLabel, "Newest First")
    }

    /// Random: the seed fixes the order until Shuffle deals again; every
    /// favorite stays, and there is no direction to flip.
    func testRandomKeepsItsOrderUntilShuffled() {
        var (s, p) = makeState()
        s.shuffleFavorites(profile: p, seed: 11)
        let sort = s.favoritesSort(profile: p)
        XCTAssertEqual(sort, FavoritesSort(key: .random, ascending: true, seed: 11))
        XCTAssertNil(sort.directionLabel)
        XCTAssertEqual(sort.reversed(), sort, "Random has no direction")
        let first = s.sorted(s.favorites(profile: p), profile: p).map(\.series.ref.seriesID)
        XCTAssertEqual(first.sorted(), ["a", "b", "c", "d"])
        XCTAssertEqual(s.sorted(s.favorites(profile: p), profile: p).map(\.series.ref.seriesID), first, "same seed, same order")
        let orders = Set((1...8).map { seed -> [String] in
            s.shuffleFavorites(profile: p, seed: UInt64(seed) * 7919)
            return s.sorted(s.favorites(profile: p), profile: p).map(\.series.ref.seriesID)
        })
        XCTAssertGreaterThan(orders.count, 1, "new seeds deal new orders")

        // Picking Random (again) always deals a new order; picking another key leaves it.
        XCTAssertEqual(FavoritesSort.default.selecting(.random, newSeed: { 5 }), FavoritesSort(key: .random, ascending: true, seed: 5))
        XCTAssertEqual(sort.selecting(.random, newSeed: { 6 }).seed, 6)
        XCTAssertEqual(sort.selecting(.title), FavoritesSort(key: .title, ascending: true))
        XCTAssertNil(FavoritesSort(key: .title, ascending: true, seed: 3).seed, "only Random keeps a seed")
    }

    /// The seed is saved with the sort, and a sort saved before Random
    /// (no seed) still reads.
    func testRandomSortSavesItsSeed() throws {
        let sort = FavoritesSort(key: .random, ascending: true, seed: 42)
        XCTAssertEqual(try JSONDecoder().decode(FavoritesSort.self, from: JSONEncoder().encode(sort)), sort)
        let old = try JSONDecoder().decode(FavoritesSort.self, from: Data(#"{"key":"title","ascending":false}"#.utf8))
        XCTAssertEqual(old, FavoritesSort(key: .title, ascending: false))
        let json = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        XCTAssertFalse(json.contains("seed"), "no seed written for other keys")
    }

    func testSortIsPerProfile() {
        var (s, a) = makeState()
        let b = s.addProfile(name: "B").id
        s.setFavoritesSort(FavoritesSort(key: .title, ascending: false), profile: a)
        XCTAssertEqual(s.favoritesSort(profile: b), .default)
        XCTAssertEqual(s.favoritesSort(profile: a).key, .title)
    }

    func testUpdateFavoriteFromDetail() {
        var (s, p) = makeState()
        let ref = SeriesRef(serverID: kavita.id, seriesID: "a")
        var detail = SeriesDetail(summary: SeriesSummary(ref: ref, title: "Alpha", coverURL: nil, unreadCount: 77),
                                  synopsis: nil, authors: [], genres: [], status: nil,
                                  chapters: [Chapter(id: "x", seriesRef: ref, title: "X", number: 1, pageCount: 1, isRead: true,
                                                     updatedAt: Date(timeIntervalSince1970: 5))])
        detail.latestChapterAt = Date(timeIntervalSince1970: 99)
        let now = Date(timeIntervalSince1970: 2_000_000)
        s.updateFavorite(from: detail, profile: p, now: now)
        let f = s.favorites(profile: p).first { $0.series.ref == ref }!
        XCTAssertEqual(f.latestChapterAt, Date(timeIntervalSince1970: 99), "server value wins over chapter dates")
        XCTAssertEqual(f.unreadChapters, 0)
        XCTAssertEqual(f.series.unreadCount, 77)
        XCTAssertEqual(f.refreshedAt, now)

        // Not a favorite: nothing changes.
        let before = s
        let other = SeriesRef(serverID: kavita.id, seriesID: "zzz")
        s.updateFavorite(from: SeriesDetail(summary: SeriesSummary(ref: other, title: "Z", coverURL: nil), synopsis: nil,
                                            authors: [], genres: [], status: nil, chapters: []), profile: p)
        XCTAssertEqual(s, before)
    }

    func testRefreshAge() {
        var (s, p) = makeState()
        let t = Date(timeIntervalSince1970: 1_000_000)
        // B was never refreshed; the others were at t.
        XCTAssertEqual(s.favoritesNeedingRefresh(profile: p, maxAge: 3600, now: t.addingTimeInterval(60)).map(\.series.ref.seriesID), ["b"])
        XCTAssertEqual(s.favoritesNeedingRefresh(profile: p, maxAge: 3600, now: t.addingTimeInterval(7200)).count, 4)
        s.markFavoriteRefreshed(SeriesRef(serverID: kavita.id, seriesID: "b"), profile: p, now: t)
        XCTAssertTrue(s.favoritesNeedingRefresh(profile: p, maxAge: 3600, now: t.addingTimeInterval(60)).isEmpty)
    }

    func testLatestChapterDateFallsBackToChapters() {
        let ref = SeriesRef(serverID: kavita.id, seriesID: "a")
        let detail = SeriesDetail(summary: SeriesSummary(ref: ref, title: "A", coverURL: nil), synopsis: nil, authors: [],
                                  genres: [], status: nil, chapters: [
                                      Chapter(id: "1", seriesRef: ref, title: "1", number: 1, pageCount: 1, updatedAt: Date(timeIntervalSince1970: 10)),
                                      Chapter(id: "2", seriesRef: ref, title: "2", number: 2, pageCount: 1, updatedAt: Date(timeIntervalSince1970: 30)),
                                      Chapter(id: "3", seriesRef: ref, title: "3", number: 3, pageCount: 1),
                                  ])
        XCTAssertEqual(detail.latestChapterDate, Date(timeIntervalSince1970: 30))
    }

    func testNewlyAddedSortsByTheServersDate() {
        var (s, p) = makeState()
        // Added to the server: C newest, A, D; B unknown.
        let t = Date(timeIntervalSince1970: 500)
        s.mutateData(p) { data in
            for (id, offset) in [("a", 20.0), ("c", 30), ("d", 10)] {
                let i = data.favorites.firstIndex { $0.series.ref.seriesID == id }!
                data.favorites[i].series.serverAddedAt = t.addingTimeInterval(offset)
            }
        }
        s.setFavoritesSort(FavoritesSort(key: .serverAdded, ascending: false), profile: p)
        XCTAssertEqual(s.sorted(s.favorites(profile: p), profile: p).map(\.series.ref.seriesID).joined(), "cadb", "unknown last")
        s.setFavoritesSort(FavoritesSort(key: .serverAdded, ascending: true), profile: p)
        XCTAssertEqual(s.sorted(s.favorites(profile: p), profile: p).map(\.series.ref.seriesID).joined(), "dacb", "unknown still last")
        XCTAssertEqual(FavoritesSortKey.serverAdded.title, "Date Added")
        XCTAssertEqual(FavoritesSortKey.latestChapter.title, "Last Updated")
        XCTAssertTrue(FavoritesSortKey.serverAdded.needsServerData)
    }

    func testDetailAndListingDatesReachTheFavorite() {
        var (s, p) = makeState()
        let ref = SeriesRef(serverID: kavita.id, seriesID: "b")
        var summary = SeriesSummary(ref: ref, title: "beta", coverURL: nil)
        summary.serverAddedAt = Date(timeIntervalSince1970: 7)
        let detail = SeriesDetail(summary: summary, synopsis: nil, authors: [], genres: [], status: nil, chapters: [])
        XCTAssertEqual(detail.serverAddedDate, Date(timeIntervalSince1970: 7), "from the summary when the detail has none")
        s.updateFavorite(from: detail, profile: p)
        XCTAssertEqual(s.favorites(profile: p).first { $0.series.ref == ref }?.series.serverAddedAt, Date(timeIntervalSince1970: 7))

        // A favorite whose listing knew its newest chapter sorts by it
        // before any refresh.
        var fresh = AppState.initial()
        fresh.addServer(kavita)
        let q = fresh.profiles[0].id
        var listed = SeriesSummary(ref: SeriesRef(serverID: kavita.id, seriesID: "n"), title: "New", coverURL: nil)
        listed.latestChapterAt = Date(timeIntervalSince1970: 50)
        fresh.setFavorite(listed, true, profile: q)
        fresh.setFavorite(SeriesSummary(ref: SeriesRef(serverID: kavita.id, seriesID: "o"), title: "Old", coverURL: nil), true, profile: q)
        fresh.setFavoritesSort(FavoritesSort(key: .latestChapter, ascending: false), profile: q)
        XCTAssertEqual(fresh.sorted(fresh.favorites(profile: q), profile: q).map(\.series.ref.seriesID), ["n", "o"])
    }
}
