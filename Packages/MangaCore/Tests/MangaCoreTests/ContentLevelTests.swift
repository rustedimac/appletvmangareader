import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Visible / Blurred / Hidden for genres, tags and the age limit: how a
/// level resolves, how it's saved (and read by older builds), and where
/// `ContentFilteredServer` and local lists put Blurred series. Demo series
/// are code-drawn test patterns: Horror is every fifth, Mystery n % 3 == 2
/// (see `SampleLibraryServer.genres(for:)`).
final class ContentLevelTests: XCTestCase {
    // MARK: Resolution

    func testGenreLevelsAndMostRestrictiveWins() {
        var f = ContentFilter()
        f.setGenre("Horror", level: .hidden)
        f.setGenre("Romance", level: .blurred)
        XCTAssertEqual(f.level(ofGenre: "horror "), .hidden)
        XCTAssertEqual(f.level(ofGenre: "ROMANCE"), .blurred)
        XCTAssertEqual(f.level(ofGenre: "Action"), .visible)

        XCTAssertEqual(f.level(genres: ["Action"]), .visible)
        XCTAssertEqual(f.level(genres: ["Action", "Romance"]), .blurred)
        XCTAssertEqual(f.level(genres: ["Romance", "Horror"]), .hidden, "the strictest level wins")
        XCTAssertEqual(f.level(genres: []), .visible)
        // `hides` is the Hidden level only.
        XCTAssertFalse(f.hides(genres: ["Romance"]))
        XCTAssertTrue(f.hides(genres: ["Romance", "Horror"]))
    }

    func testTagsAndAgeLimitTakeLevelsToo() {
        var f = ContentFilter(maxAgeRating: .teen, ageLimitLevel: .blurred)
        f.setTag("Gore", level: .hidden)
        f.setGenre("Romance", level: .blurred)
        XCTAssertEqual(f.level(genres: [], ageRating: .mature17Plus), .blurred)
        XCTAssertEqual(f.level(genres: [], ageRating: .everyone), .visible)
        XCTAssertEqual(f.level(genres: [], tags: ["gore"], ageRating: .mature17Plus), .hidden)
        XCTAssertEqual(f.level(genres: [], ageRating: .mature17Plus, supportsAgeRating: false), .visible)
        XCTAssertFalse(f.hides(genres: [], ageRating: .x18Plus), "over the limit is Blurred here, not Hidden")
        XCTAssertEqual(f.level(genres: [], ageRating: nil), .visible, "unrated shows unless asked")
        f.hideUnrated = true
        XCTAssertEqual(f.level(genres: [], ageRating: nil), .blurred)
    }

    func testSetLevelKeepsOneEntryAcrossLevels() {
        var f = ContentFilter()
        f.setGenre("Horror", level: .hidden)
        f.setGenre("horror", level: .blurred)
        XCTAssertTrue(f.hiddenGenres.isEmpty)
        XCTAssertEqual(f.blurredGenres, ["horror"])
        f.setGenre("HORROR", level: .visible)
        XCTAssertTrue(f.blurredGenres.isEmpty)
        XCTAssertFalse(f.isActive)
        f.setTag("Gore", level: .blurred)
        XCTAssertTrue(f.isActive)
        XCTAssertTrue(f.blursAnything)
        XCTAssertFalse(f.hidesAnything)
        // The old two-state setter still works.
        f.setTag("Gore", hidden: true)
        XCTAssertEqual(f.level(ofTag: "Gore"), .hidden)
        XCTAssertTrue(f.blurredTags.isEmpty)
    }

    func testInitKeepsHiddenOverBlurred() {
        let f = ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["horror", "Romance"])
        XCTAssertEqual(f.blurredGenres, ["Romance"])
        XCTAssertEqual(ContentFilter(ageLimitLevel: .visible).ageLimitLevel, .hidden,
                       "Visible means no limit; the limit itself is Blurred or Hidden")
    }

    func testHidingAndBlurringParts() {
        let f = ContentFilter(hiddenGenres: ["Horror"], hiddenTags: ["Gore"], maxAgeRating: .teen, hideUnrated: true,
                              blurredGenres: ["Romance"], blurredTags: ["Kiss"], ageLimitLevel: .blurred)
        XCTAssertEqual(f.hidingPart, ContentFilter(hiddenGenres: ["Horror"], hiddenTags: ["Gore"]))
        XCTAssertEqual(f.blurringPart, ContentFilter(hiddenGenres: ["Romance"], hiddenTags: ["Kiss"],
                                                     maxAgeRating: .teen, hideUnrated: true))
        let hiddenAge = ContentFilter(maxAgeRating: .teen, blurredGenres: ["Romance"])
        XCTAssertEqual(hiddenAge.hidingPart, ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(hiddenAge.blurringPart, ContentFilter(hiddenGenres: ["Romance"]))
        XCTAssertFalse(ContentFilter.none.blurringPart.isActive)
    }

    func testSummaryAndCacheKey() {
        let f = ContentFilter(hiddenGenres: ["A"], maxAgeRating: .teen, blurredGenres: ["B", "C"], blurredTags: ["D"],
                              ageLimitLevel: .blurred)
        XCTAssertEqual(f.summary, "Hides 1 genre · Blurs 2 genres, 1 tag · Up to Teen, others blurred")
        XCTAssertEqual(ContentFilter(blurredGenres: ["B"]).summary, "Blurs 1 genre")
        // Moving a genre between levels changes the key.
        XCTAssertNotEqual(ContentFilter(hiddenGenres: ["B"]).cacheKey, ContentFilter(blurredGenres: ["B"]).cacheKey)
        XCTAssertNotEqual(ContentFilter(maxAgeRating: .teen).cacheKey,
                          ContentFilter(maxAgeRating: .teen, ageLimitLevel: .blurred).cacheKey)
    }

    // MARK: Saving and upgrading

    func testOldSavedHiddenGenresStayHidden() throws {
        let json = #"{"hiddenGenres":["Horror"],"hiddenTags":["Gore"],"hideUnrated":false,"maxAgeRating":8}"#
        let f = try JSONDecoder().decode(ContentFilter.self, from: Data(json.utf8))
        XCTAssertEqual(f.level(ofGenre: "Horror"), .hidden)
        XCTAssertEqual(f.level(ofTag: "Gore"), .hidden)
        XCTAssertEqual(f.ageLimitLevel, .hidden)
        XCTAssertTrue(f.blurredGenres.isEmpty)
        XCTAssertFalse(f.blursAnything)
    }

    func testRoundTripAndOlderBuildsHideBlurred() throws {
        let f = ContentFilter(hiddenGenres: ["Horror"], maxAgeRating: .teen, blurredGenres: ["Romance"],
                              blurredTags: ["Kiss"], ageLimitLevel: .blurred)
        let data = try JSONEncoder().encode(f)
        XCTAssertEqual(try JSONDecoder().decode(ContentFilter.self, from: data), f)

        // What a build from before Blurred reads: the Blurred names sit in
        // the Hidden lists, so it hides those series (fails closed).
        struct OldFilter: Decodable {
            var hiddenGenres: [String]
            var hiddenTags: [String]
            var maxAgeRating: Int?
        }
        let old = try JSONDecoder().decode(OldFilter.self, from: data)
        XCTAssertEqual(Set(old.hiddenGenres), ["Horror", "Romance"])
        XCTAssertEqual(old.hiddenTags, ["Kiss"])
        XCTAssertEqual(old.maxAgeRating, AgeRating.teen.rawValue)
    }

    func testUnreadableLevelFallsBackToHidden() throws {
        let json = #"{"hiddenGenres":[],"hiddenTags":[],"maxAgeRating":8,"ageLimitLevel":"sparkly","blurredGenres":"oops"}"#
        let f = try JSONDecoder().decode(ContentFilter.self, from: Data(json.utf8))
        XCTAssertEqual(f.ageLimitLevel, .hidden)
        XCTAssertTrue(f.blurredGenres.isEmpty)
        XCTAssertEqual(f.maxAgeRating, .teen)
    }

    func testFilterSavesWithTheProfile() {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        s.setContentFilter(ContentFilter(blurredGenres: ["Romance"]), profile: me)
        let store = StateStore(backing: InMemoryKeyValueStore())
        store.save(s)
        XCTAssertEqual(store.load().contentFilter(profile: me).level(ofGenre: "Romance"), .blurred)
    }

    func testBlurredStateIsNeverSavedWithASeries() throws {
        var s = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "A", coverURL: nil)
        s.filterLevel = .blurred
        let back = try JSONDecoder().decode(SeriesSummary.self, from: JSONEncoder().encode(s))
        XCTAssertFalse(back.isBlurred)
        XCTAssertEqual(back.ref, s.ref)
    }

    // MARK: Gates and local lists

    func testSeriesGate() {
        let gate = SeriesGate(hidden: ["1"], blurred: ["1", "2"])
        XCTAssertEqual(gate.blurred, ["2"], "Hidden wins")
        XCTAssertEqual(gate.level(of: "1"), .hidden)
        XCTAssertEqual(gate.level(of: "2"), .blurred)
        XCTAssertEqual(gate.level(of: "3"), .visible)
        XCTAssertEqual(gate.notOnHome, ["1", "2"])
    }

    func testLocalListsByLevelFailClosed() {
        let s1 = UUID(), s2 = UUID()
        let series = ["1", "2", "3"].map { SeriesSummary(ref: SeriesRef(serverID: s1, seriesID: $0), title: $0, coverURL: nil) }
            + [SeriesSummary(ref: SeriesRef(serverID: s2, seriesID: "1"), title: "other", coverURL: nil)]
        let filter = ContentFilter(blurredGenres: ["Romance"])
        let gates = [s1: SeriesGate(hidden: ["1"], blurred: ["2"])]
        XCTAssertEqual(ContentVisibility.visible(series, filter: filter, gates: gates, upTo: .visible).map(\.title), ["3"])
        XCTAssertEqual(ContentVisibility.visible(series, filter: filter, gates: gates, upTo: .blurred).map(\.title), ["2", "3"])
        XCTAssertEqual(ContentVisibility.level(of: series[3], filter: filter, gates: gates), .hidden,
                       "a server whose gate isn't loaded hides its series")
        XCTAssertEqual(ContentVisibility.visible(series, filter: .none, gates: [:], upTo: .visible).count, 4)
    }

    func testFavoritesKeepBlurredTopShelfDoesNot() {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        let server = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k")!)
        s.addServer(server)
        for id in ["1", "2", "3"] {
            s.setFavorite(SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: id, coverURL: nil),
                          true, profile: me)
        }
        s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Romance"])))
        let gates = [server.id: SeriesGate(hidden: ["1"], blurred: ["2"])]
        XCTAssertEqual(Set(s.visibleFavorites(profile: me, gates: gates).map(\.series.ref.seriesID)), ["2", "3"])
        XCTAssertTrue(s.visibleFavorites(profile: me, gates: [:]).isEmpty, "fails closed until gates load")

        let shelf = TopShelfSnapshot.make(from: s, gates: gates)
        let titles = shelf.sections.flatMap(\.items).map(\.title)
        XCTAssertEqual(titles, ["3"], "Blurred series never reach the Top Shelf")
    }

    // MARK: ContentFilteredServer

    private func demo(_ kind: ServerKind = .kavita) -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: kind, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                            latency: .zero)
    }

    /// Horror (multiples of 5) blurred.
    let blurHorror = ContentFilter(blurredGenres: ["Horror"])

    func testBlurredFilterWrapsTheClient() {
        XCTAssertTrue(ContentFilteredServer.wrapping(demo(), filter: blurHorror) is ContentFilteredServer)
    }

    func testHomeFeedsLeaveBlurredOut() async throws {
        let server = ContentFilteredServer(base: demo(), filter: blurHorror)
        let row = try await server.feed(.recentlyUpdated, limit: 10)
        XCTAssertEqual(row.count, 10)
        XCTAssertFalse(row.contains { Int($0.ref.seriesID)! % 5 == 0 })
    }

    func testLibraryAndSearchMarkBlurred() async throws {
        let server = ContentFilteredServer(base: demo(), filter: blurHorror)
        let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 20)
        XCTAssertEqual(page.items.count, 20, "Blurred series stay in the library")
        for s in page.items {
            XCTAssertEqual(s.isBlurred, Int(s.ref.seriesID)! % 5 == 0, "series \(s.ref.seriesID)")
        }
        // "Lantern" matches 3, 11, 19, 27, 35, 43, 51, 59, 67, 75, 83.
        let results = try await server.search("Lantern")
        XCTAssertEqual(results.count, 11)
        XCTAssertEqual(Set(results.filter(\.isBlurred).map(\.ref.seriesID)), ["35", "75"])
    }

    func testDetailOfBlurredSeriesLoadsMarked() async throws {
        let server = ContentFilteredServer(base: demo(), filter: blurHorror)
        let blurred = try await server.seriesDetail("5")
        XCTAssertTrue(blurred.summary.isBlurred)
        let plain = try await server.seriesDetail("4")
        XCTAssertFalse(plain.summary.isBlurred)
    }

    func testHiddenBeatsBlurredOnTheServer() async throws {
        // Horror Hidden and Demo (every series) Blurred: Horror series must
        // stay gone, everything else shows blurred.
        let filter = ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Demo"])
        let server = ContentFilteredServer(base: demo(), filter: filter)
        let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 10)
        XCTAssertFalse(page.items.contains { Int($0.ref.seriesID)! % 5 == 0 })
        XCTAssertTrue(page.items.allSatisfy(\.isBlurred))
        do {
            _ = try await server.seriesDetail("5")
            XCTFail("a Hidden series opened")
        } catch {
            XCTAssertEqual(error as? MangaError, .notFound)
        }
        let feed = try await server.feed(.newlyAdded, limit: 5)
        XCTAssertTrue(feed.isEmpty, "everything is Blurred or Hidden, so Home has nothing")
    }

    func testReadingListsLeaveBlurredOut() async throws {
        // Reading list rl-1 is series 1, 2, 3, 1; series 2 is Mystery.
        let server = ContentFilteredServer(base: demo(), filter: ContentFilter(blurredGenres: ["Mystery"]))
        let lists = try await server.collections(.readingList)
        let rl = try XCTUnwrap(lists.first { $0.collectionID == "rl-1" })
        let entries = try await server.readingListEntries(rl)
        XCTAssertEqual(entries.map(\.seriesRef.seriesID), ["1", "3", "1"])
    }

    func testGateIsCachedAndUsesOneRequestPerLevel() async throws {
        let base = demo()
        let filter = ContentFilter(hiddenGenres: ["Mystery"], blurredGenres: ["Horror"])
        let server = ContentFilteredServer(base: base, filter: filter)
        let gate = try await server.seriesGate(for: filter)
        XCTAssertTrue(gate.hidden.contains("2"))
        XCTAssertTrue(gate.blurred.contains("10"))
        XCTAssertFalse(gate.blurred.contains("5"), "5 is Mystery and Horror, so Hidden")
        let hidden = try await server.hiddenSeriesIDs(for: filter.hidingPart)
        XCTAssertEqual(hidden, gate.hidden)
        let blurred = try await server.hiddenSeriesIDs(for: filter.blurringPart)
        XCTAssertEqual(blurred, gate.blurred)
    }

    func testAgeLimitBlurredOnKavita() async throws {
        // Demo Kavita: multiples of 7 are Mature 17+.
        let filter = ContentFilter(maxAgeRating: .teen, ageLimitLevel: .blurred)
        let server = ContentFilteredServer(base: demo(), filter: filter)
        let gate = try await server.gate()
        XCTAssertTrue(gate.blurred.contains("7"))
        XCTAssertTrue(gate.hidden.isEmpty)
        let suwayomi = try await ContentFilteredServer(base: demo(.suwayomi), filter: filter).gate()
        XCTAssertTrue(suwayomi.blurred.isEmpty, "Suwayomi has no age ratings")
    }
}

/// One set of levels for every profile (`ContentRules`), servers for one
/// profile only, library and category levels, and moving each profile's
/// own choices into the shared set.
final class ContentRulesTests: XCTestCase {
    private func state() -> (AppState, me: UUID, kid: UUID, shared: ServerConfig, mine: ServerConfig) {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        let kid = s.addProfile(name: "Kid").id
        let shared = ServerConfig(kind: .kavita, name: "Shared", baseURL: URL(string: "http://k")!)
        let mine = ServerConfig(kind: .kavita, name: "Mine", baseURL: URL(string: "http://m")!, onlyForProfileID: me)
        s.addServer(shared)
        s.addServer(mine)
        return (s, me, kid, shared, mine)
    }

    func testSharedLevelsApplyToEveryProfile() {
        var (s, me, kid, shared, _) = state()
        s.setContentRules(ContentRules(filter: ContentFilter(blurredGenres: ["Romance"])))
        XCTAssertEqual(s.contentFilter(profile: me, server: shared.id).level(ofGenre: "Romance"), .blurred)
        XCTAssertEqual(s.contentFilter(profile: kid, server: shared.id).level(ofGenre: "Romance"), .blurred)
    }

    func testAServerForOneProfileFollowsThatProfilesOwnLevels() {
        var (s, me, kid, shared, mine) = state()
        s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
        s.setContentFilter(ContentFilter(blurredGenres: ["Gore"]), profile: me)
        let onMine = s.contentFilter(profile: me, server: mine.id)
        XCTAssertEqual(onMine.level(ofGenre: "Horror"), .visible, "the shared set doesn't reach Me's own server")
        XCTAssertEqual(onMine.level(ofGenre: "Gore"), .blurred)
        XCTAssertEqual(s.contentFilter(profile: me, server: shared.id).level(ofGenre: "Gore"), .visible,
                       "Me's own levels stay on Me's own server")
        // Kid can't use Me's server; if it ever asks, it gets the shared set.
        XCTAssertEqual(s.contentFilter(profile: kid, server: mine.id).level(ofGenre: "Horror"), .hidden)
        // A server whose profile is gone counts as everyone's.
        s.removeProfile(me)
        XCTAssertFalse(s.isPrivate(mine.id, to: me))
    }

    func testLibraryLevelsAreKeptPerServerAndNewOnesAreVisible() {
        var (s, me, _, shared, mine) = state()
        var rules = ContentRules()
        rules.setLevel(.hidden, category: "1", server: shared.id)
        rules.setLevel(.blurred, category: "2", server: shared.id)
        rules.setLevel(.blurred, category: "1", server: mine.id)
        s.setContentRules(rules)
        let f = s.contentFilter(profile: me, server: shared.id)
        XCTAssertEqual(f.hiddenCategoryIDs, ["1"])
        XCTAssertEqual(f.blurredCategoryIDs, ["2"])
        XCTAssertEqual(s.rules.level(ofCategory: "99", server: shared.id), .visible, "a library added later is Visible")
        XCTAssertEqual(s.contentFilter(profile: me, server: mine.id).blurredCategoryIDs, ["1"])
        XCTAssertFalse(f.needsGate, "library levels need no server call")

        func series(_ library: String?) -> SeriesSummary {
            SeriesSummary(ref: SeriesRef(serverID: shared.id, seriesID: "x"), title: "x", coverURL: nil, libraryID: library)
        }
        XCTAssertEqual(f.categoryLevel(of: series("1")), .hidden)
        XCTAssertEqual(f.categoryLevel(of: series("2")), .blurred)
        XCTAssertEqual(f.categoryLevel(of: series("3")), .visible)
        XCTAssertEqual(f.categoryLevel(of: series(nil)), .visible, "an unknown library shows, like the import choice")
        var both = series(nil)
        both.categoryIDs = ["2", "1"]
        XCTAssertEqual(f.categoryLevel(of: both), .hidden, "the strictest category wins")

        rules.setLevel(.visible, category: "1", server: shared.id)
        XCTAssertEqual(rules.levels(server: shared.id), ["2": .blurred], "Visible isn't stored")
        s.removeServer(shared.id)
        XCTAssertTrue(s.rules.levels(server: shared.id).isEmpty)
    }

    func testFreshGenresTagsAndLibrariesStartVisible() {
        let rules = ContentRules.none
        XCTAssertEqual(rules.filter.level(ofGenre: "Brand New Genre"), .visible)
        XCTAssertEqual(rules.filter.level(ofTag: "Brand New Tag"), .visible)
        XCTAssertEqual(rules.level(ofCategory: "new", server: UUID()), .visible)
        XCTAssertFalse(rules.isActive)
    }

    func testStrictestMergesItemByItem() {
        let merged = ContentFilter.strictest([
            ContentFilter(hiddenGenres: ["Horror"], maxAgeRating: .mature17Plus, blurredGenres: ["Romance"],
                          ageLimitLevel: .blurred),
            ContentFilter(hiddenTags: ["Gore"], maxAgeRating: .teen, hideUnrated: true, blurredGenres: ["horror", "Ecchi"],
                          ageLimitLevel: .blurred),
            ContentFilter(hiddenGenres: ["Romance"]),
        ])
        XCTAssertEqual(merged.level(ofGenre: "Horror"), .hidden, "Hidden beats Blurred")
        XCTAssertEqual(merged.level(ofGenre: "Romance"), .hidden)
        XCTAssertEqual(merged.level(ofGenre: "Ecchi"), .blurred)
        XCTAssertEqual(merged.level(ofTag: "Gore"), .hidden)
        XCTAssertEqual(merged.maxAgeRating, .teen, "the lowest limit")
        XCTAssertTrue(merged.hideUnrated)
        XCTAssertEqual(merged.ageLimitLevel, .blurred, "every limit blurred")
        let mixed = ContentFilter.strictest([ContentFilter(maxAgeRating: .teen, ageLimitLevel: .blurred),
                                             ContentFilter(maxAgeRating: .adultsOnly)])
        XCTAssertEqual(mixed.maxAgeRating, .teen)
        XCTAssertEqual(mixed.ageLimitLevel, .hidden, "one Hidden limit makes it Hidden")
        XCTAssertFalse(ContentFilter.strictest([]).isActive)

        let a = ContentRules(categoryLevels: ["s": ["1": .blurred, "2": .hidden]])
        let b = ContentRules(categoryLevels: ["s": ["1": .hidden], "t": ["9": .blurred]])
        XCTAssertEqual(ContentRules.strictest([a, b]).categoryLevels, ["s": ["1": .hidden, "2": .hidden], "t": ["9": .blurred]])
    }

    /// Saved before the levels were shared: Kid hid Horror, Me blurred
    /// Romance with an age limit. Every profile now gets the strictest of
    /// both; the profiles keep their own, for their own servers.
    func testOldPerProfileFiltersMoveIntoTheSharedSet() throws {
        var (s, me, kid, shared, _) = state()
        s.setContentFilter(ContentFilter(hiddenGenres: ["Horror"]), profile: kid)
        s.setContentFilter(ContentFilter(maxAgeRating: .teen, blurredGenres: ["Romance", "horror"]), profile: me)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        json["contentRules"] = nil
        let back = try JSONDecoder().decode(AppState.self, from: JSONSerialization.data(withJSONObject: json))
        let rules = try XCTUnwrap(back.contentRules)
        XCTAssertEqual(rules.filter.level(ofGenre: "Horror"), .hidden)
        XCTAssertEqual(rules.filter.level(ofGenre: "Romance"), .blurred)
        XCTAssertEqual(rules.filter.maxAgeRating, .teen)
        XCTAssertEqual(back.contentFilter(profile: me, server: shared.id).level(ofGenre: "Horror"), .hidden)
        XCTAssertEqual(back.contentFilter(profile: kid, server: shared.id).level(ofGenre: "Romance"), .blurred)
        XCTAssertEqual(back.contentFilter(profile: me), s.contentFilter(profile: me), "Me's own stay, for Me's own servers")

        // Saved with the shared set: it's read as is, not merged again.
        let again = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(back))
        XCTAssertEqual(again.contentRules, back.contentRules)
        var loosened = back
        loosened.setContentRules(.none)
        XCTAssertEqual(try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(loosened)).contentRules, ContentRules.none,
                       "loosening the shared set sticks")
    }

    func testRulesRoundTripAndUnknownLevelsFailClosed() throws {
        var rules = ContentRules(filter: ContentFilter(blurredGenres: ["Romance"]))
        rules.setLevel(.blurred, category: "2", server: UUID(uuidString: "0E5B8C3A-0000-4A7B-9C3D-000000000009")!)
        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: JSONEncoder().encode(rules)), rules)
        let json = #"{"filter":{"hiddenGenres":[],"hiddenTags":[],"hideUnrated":false},"categoryLevels":{"s":{"1":"sparkly","2":"visible"}}}"#
        let decoded = try JSONDecoder().decode(ContentRules.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.categoryLevels, ["s": ["1": .hidden]])
    }

    func testGuestGetsTheSharedLevels() {
        var (s, me, _, _, _) = state()
        s.setContentRules(ContentRules(filter: ContentFilter(blurredGenres: ["Romance"])))
        let guest = GuestSession(hostProfileID: me).makeState(from: s)
        XCTAssertEqual(guest.rules, s.rules)
    }

    func testAppleTVUsersShareTheLevels() throws {
        let rules = ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"]))
        let directory = SharedServerDirectory(contentRules: rules)
        let back = try JSONDecoder().decode(SharedServerDirectory.self, from: JSONEncoder().encode(directory))
        XCTAssertEqual(back.contentRules, rules)
        let old = try JSONDecoder().decode(SharedServerDirectory.self, from: Data(#"{"servers":[]}"#.utf8))
        XCTAssertNil(old.contentRules)
    }

    // MARK: Library levels on the server

    private func demo() -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: .suwayomi, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                            latency: .zero)
    }

    /// Demo categories: every series is in "all"; multiples of 3 are also
    /// in "short".
    func testBlurredCategoryOnTheServer() async throws {
        let filter = ContentFilter().withCategories(["short": .blurred])
        let server = ContentFilteredServer(base: demo(), filter: filter)
        let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 12)
        XCTAssertEqual(page.items.count, 12)
        let blurred = page.items.filter(\.isBlurred).map { Int($0.ref.seriesID)! }
        XCTAssertFalse(blurred.isEmpty)
        XCTAssertEqual(blurred.filter { $0 % 3 == 0 }, blurred, "only the Short category's series are blurred")
        XCTAssertEqual(page.items.filter { Int($0.ref.seriesID)! % 3 == 0 }.count, blurred.count)
        let feed = try await server.feed(.recentlyUpdated, limit: 6)
        XCTAssertEqual(feed.count, 6)
        XCTAssertFalse(feed.contains { Int($0.ref.seriesID)! % 3 == 0 }, "Blurred categories stay off Home")
        let detail = try await server.seriesDetail("3")
        XCTAssertTrue(detail.summary.isBlurred)
        let categories = try await server.categories()
        XCTAssertTrue(categories.contains { $0.id == "short" }, "a Blurred category is still listed")
    }

    func testHiddenCategoryOnTheServer() async throws {
        let filter = ContentFilter().withCategories(["short": .hidden])
        let server = ContentFilteredServer(base: demo(), filter: filter)
        let categories = try await server.categories()
        XCTAssertFalse(categories.contains { $0.id == "short" })
        let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 12)
        XCTAssertFalse(page.items.contains { Int($0.ref.seriesID)! % 3 == 0 },
                       "a series in a Hidden category is hidden, even if it's also in a Visible one")
        do {
            _ = try await server.seriesDetail("3")
            XCTFail("a series in a Hidden category opened")
        } catch {
            XCTAssertEqual(error as? MangaError, .notFound)
        }
        let count = try await server.seriesCount(in: MangaCategory(id: "short", name: "Short"))
        XCTAssertEqual(count, 0)
    }

    func testCategoryLevelsAloneDontNeedTheServersGenres() async throws {
        // OPDS-like servers can't report genres; library levels still work.
        let filter = ContentFilter().withCategories(["short": .blurred])
        XCTAssertTrue(filter.isActive)
        let gate = try await demo().seriesGate(for: filter)
        XCTAssertEqual(gate, .open)
    }
}


/// Collection and reading-list covers are made from member series, so a
/// filter that hides or blurs anything leaves them out.
final class CollectionCoverTests: XCTestCase {
    func testCollectionCoversNeverShowWithAFilter() async throws {
        let base = CoveredCollectionsServer()
        for filter in [ContentFilter(blurredGenres: ["Horror"]), ContentFilter(hiddenGenres: ["Horror"]),
                       ContentFilter().withCategories(["short": .blurred])] {
            let server = ContentFilteredServer(base: base, filter: filter)
            for kind in [ServerCollectionKind.collection, .readingList] {
                let lists = try await server.collections(kind)
                XCTAssertFalse(lists.isEmpty)
                XCTAssertTrue(lists.allSatisfy { $0.coverURL == nil }, "\(kind) kept its cover with \(filter.summary)")
                let all = try await base.collections(kind)
                XCTAssertEqual(lists.map(\.title), all.map(\.title), "every list is still there")
            }
        }
        let unfiltered = try await ContentFilteredServer.wrapping(base, filter: .none).collections(.collection)
        XCTAssertNotNil(unfiltered.first?.coverURL, "covers show when nothing is filtered")
    }
}

private struct CoveredCollectionsServer: MangaServer {
    let inner = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                    seriesCount: 30, latency: .zero)
    var config: ServerConfig { inner.config }
    var collectionSupport: ServerCollectionSupport { inner.collectionSupport }
    func collections(_ kind: ServerCollectionKind) async throws -> [ServerCollection] {
        try await inner.collections(kind).map {
            var list = $0
            list.coverURL = URL(string: "https://demo.invalid/cover/\(list.collectionID).png")
            return list
        }
    }
    func validate() async throws -> String { try await inner.validate() }
    func categories() async throws -> [MangaCategory] { try await inner.categories() }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await inner.series(in: category, page: page, pageSize: pageSize)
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
    func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> { try await inner.hiddenSeriesIDs(for: filter) }
}
