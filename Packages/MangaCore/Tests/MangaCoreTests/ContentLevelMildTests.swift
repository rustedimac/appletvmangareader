import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// The two levels that open freely, between Visible and Blurred and
/// Locked: Not on Home (`offHome`) and Blurred (`coverBlurred`, cover only,
/// no PIN). A saved "blurred" keeps meaning Blurred and Locked. Demo series
/// are code-drawn test patterns: Horror is every fifth, Mystery n % 3 == 2.
final class ContentLevelMildTests: XCTestCase {
    func testOrderAndWhatEachLevelDoes() {
        XCTAssertEqual(ContentLevel.allCases, [.visible, .offHome, .coverBlurred, .blurred, .hidden])
        XCTAssertEqual(ContentLevel.allCases.sorted(), ContentLevel.allCases, "mildest first")
        XCTAssertEqual(ContentLevel.allCases.filter(\.blursCover), [.coverBlurred, .blurred])
        XCTAssertEqual(ContentLevel.allCases.filter(\.asksPIN), [.blurred], "only Blurred and Locked asks for the PIN")
        XCTAssertEqual(ContentLevel.allCases.map(\.title),
                       ["Visible", "Not on Home", "Blurred", "Blurred and Locked", "Hidden"])
        // What's saved for the level that existed before stays the same.
        XCTAssertEqual(ContentLevel.blurred.rawValue, "blurred")
        XCTAssertEqual(ContentLevel.strictestOpen, .coverBlurred)
    }

    func testGenresAndTagsTakeTheMildLevels() {
        var f = ContentFilter()
        f.setGenre("Ecchi", level: .offHome)
        f.setGenre("Horror", level: .coverBlurred)
        f.setTag("Gore", level: .coverBlurred)
        XCTAssertEqual(f.level(ofGenre: "ecchi "), .offHome)
        XCTAssertEqual(f.level(ofGenre: "HORROR"), .coverBlurred)
        XCTAssertEqual(f.level(ofTag: "gore"), .coverBlurred)
        XCTAssertEqual(f.level(genres: ["Ecchi", "Horror"]), .coverBlurred, "the strictest level wins")
        XCTAssertTrue(f.isActive)
        XCTAssertTrue(f.keepsAnythingOffHome)
        XCTAssertTrue(f.blursAnything)
        XCTAssertFalse(f.locksAnything, "nothing here needs a PIN")
        XCTAssertFalse(f.hidesAnything)
        XCTAssertTrue(f.needsGate)

        // One entry per name, whichever level it moves to.
        f.setGenre("horror", level: .blurred)
        XCTAssertEqual(f.mildGenres, ["Ecchi": .offHome])
        XCTAssertEqual(f.blurredGenres, ["horror"])
        XCTAssertTrue(f.locksAnything)
        f.setGenre("Horror", level: .offHome)
        XCTAssertTrue(f.blurredGenres.isEmpty)
        XCTAssertEqual(f.level(ofGenre: "Horror"), .offHome)
        f.setGenre("Horror", level: .visible)
        f.setGenre("Ecchi", level: .hidden)
        XCTAssertTrue(f.mildGenres.isEmpty)

        let onlyOffHome = ContentFilter(mildGenres: ["Ecchi": .offHome])
        XCTAssertTrue(onlyOffHome.isActive)
        XCTAssertFalse(onlyOffHome.blursAnything, "Not on Home blurs nothing")
        // The stricter level wins for the same name; only mild levels are kept.
        let clash = ContentFilter(hiddenGenres: ["A"], blurredGenres: ["B"],
                                  mildGenres: ["a": .offHome, "b": .coverBlurred, "C": .hidden, "D": .offHome])
        XCTAssertEqual(clash.mildGenres, ["D": .offHome])
    }

    func testAgeLimitTakesTheMildLevels() {
        var f = ContentFilter(maxAgeRating: .teen, ageLimitLevel: .coverBlurred)
        XCTAssertEqual(f.level(genres: [], ageRating: .mature17Plus), .coverBlurred)
        XCTAssertEqual(f.level(genres: [], ageRating: .everyone), .visible)
        XCTAssertFalse(f.locksAnything)
        XCTAssertEqual(f.part(.coverBlurred), ContentFilter(maxAgeRating: .teen))
        XCTAssertFalse(f.part(.blurred).isActive)
        XCTAssertFalse(f.hidingPart.isActive)
        f.ageLimitLevel = .offHome
        XCTAssertEqual(f.level(genres: [], ageRating: .x18Plus), .offHome)
        XCTAssertEqual(f.summary, "Up to Teen, others not on Home")
    }

    func testPartsSummaryAndCacheKey() {
        let f = ContentFilter(hiddenGenres: ["A"], blurredGenres: ["B"],
                              mildGenres: ["C": .coverBlurred, "D": .offHome], mildTags: ["E": .offHome])
        XCTAssertEqual(f.part(.coverBlurred), ContentFilter(hiddenGenres: ["C"]))
        XCTAssertEqual(f.part(.offHome), ContentFilter(hiddenGenres: ["D"], hiddenTags: ["E"]))
        XCTAssertEqual(f.blurringPart, ContentFilter(hiddenGenres: ["B"]))
        XCTAssertEqual(f.summary, "Hides 1 genre · Blurs 2 genres · 1 genre, 1 tag not on Home")
        XCTAssertNotEqual(ContentFilter(mildGenres: ["B": .coverBlurred]).cacheKey, ContentFilter(blurredGenres: ["B"]).cacheKey)
        XCTAssertNotEqual(ContentFilter(mildGenres: ["B": .coverBlurred]).cacheKey,
                          ContentFilter(mildGenres: ["B": .offHome]).cacheKey)
        XCTAssertNotEqual(ContentFilter(maxAgeRating: .teen, ageLimitLevel: .coverBlurred).cacheKey,
                          ContentFilter(maxAgeRating: .teen, ageLimitLevel: .blurred).cacheKey)
    }

    // MARK: Saving and upgrading

    /// What was saved as Blurred before the cover-only level existed asked
    /// for the PIN, and still does.
    func testSavedBlurredStaysLocked() throws {
        let json = #"{"hiddenGenres":["Romance"],"hiddenTags":[],"hideUnrated":false,"maxAgeRating":8,"blurredGenres":["Romance"],"ageLimitLevel":"blurred"}"#
        let f = try JSONDecoder().decode(ContentFilter.self, from: Data(json.utf8))
        XCTAssertEqual(f.level(ofGenre: "Romance"), .blurred)
        XCTAssertTrue(f.level(ofGenre: "Romance").asksPIN)
        XCTAssertEqual(f.ageLimitLevel, .blurred)
        XCTAssertTrue(f.locksAnything)
        XCTAssertTrue(f.mildGenres.isEmpty)

        let rules = #"{"filter":{"hiddenGenres":[],"hiddenTags":[],"hideUnrated":false},"categoryLevels":{"s":{"1":"blurred"}}}"#
        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: Data(rules.utf8)).categoryLevels, ["s": ["1": .blurred]])
    }

    func testRoundTripAndOlderBuildsHideTheMildLevels() throws {
        let f = ContentFilter(hiddenGenres: ["Horror"], maxAgeRating: .teen, blurredGenres: ["Romance"],
                              ageLimitLevel: .offHome, mildGenres: ["Ecchi": .coverBlurred, "Harem": .offHome],
                              mildTags: ["Kiss": .offHome])
        let data = try JSONEncoder().encode(f)
        XCTAssertEqual(try JSONDecoder().decode(ContentFilter.self, from: data), f)

        // A build from before these levels reads the names in the Hidden
        // lists, so it hides those series (fails closed).
        struct OldFilter: Decodable {
            var hiddenGenres: [String]
            var hiddenTags: [String]
            var blurredGenres: [String]?
        }
        let old = try JSONDecoder().decode(OldFilter.self, from: data)
        XCTAssertEqual(Set(old.hiddenGenres), ["Horror", "Romance", "Ecchi", "Harem"])
        XCTAssertEqual(old.hiddenTags, ["Kiss"])
        XCTAssertEqual(old.blurredGenres, ["Romance"])

        var rules = ContentRules(filter: f)
        let server = UUID(uuidString: "0E5B8C3A-0000-4A7B-9C3D-000000000009")!
        rules.setLevel(.coverBlurred, category: "2", server: server)
        rules.setLevel(.offHome, category: "3", server: server)
        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: JSONEncoder().encode(rules)), rules)
        XCTAssertEqual(rules.summary, "Hides 1 genre · Blurs 2 genres · 1 genre, 1 tag not on Home · Up to Teen, others not on Home · Blurs 1 library · 1 library not on Home")
    }

    func testUnreadableMildLevelStaysHidden() throws {
        let json = #"{"hiddenGenres":["Ecchi","Harem"],"hiddenTags":[],"hideUnrated":false,"genreLevels":{"Ecchi":"sparkly","Harem":"offHome"},"tagLevels":"oops"}"#
        let f = try JSONDecoder().decode(ContentFilter.self, from: Data(json.utf8))
        XCTAssertEqual(f.level(ofGenre: "Ecchi"), .hidden, "a level this build can't read fails closed")
        XCTAssertEqual(f.level(ofGenre: "Harem"), .offHome)
        XCTAssertTrue(f.mildTags.isEmpty)
    }

    func testStrictestKeepsTheStricterLevel() {
        let merged = ContentFilter.strictest([
            ContentFilter(maxAgeRating: .teen, ageLimitLevel: .offHome, mildGenres: ["Ecchi": .offHome, "Horror": .coverBlurred]),
            ContentFilter(maxAgeRating: .mature17Plus, blurredGenres: ["horror"], ageLimitLevel: .coverBlurred,
                          mildGenres: ["ecchi": .coverBlurred, "Harem": .offHome]),
        ])
        XCTAssertEqual(merged.level(ofGenre: "Ecchi"), .coverBlurred)
        XCTAssertEqual(merged.level(ofGenre: "Horror"), .blurred)
        XCTAssertEqual(merged.level(ofGenre: "Harem"), .offHome)
        XCTAssertEqual(merged.maxAgeRating, .teen)
        XCTAssertEqual(merged.ageLimitLevel, .coverBlurred)

        let a = ContentRules(categoryLevels: ["s": ["1": .offHome, "2": .coverBlurred]])
        let b = ContentRules(categoryLevels: ["s": ["1": .coverBlurred, "2": .offHome]])
        XCTAssertEqual(ContentRules.strictest([a, b]).categoryLevels, ["s": ["1": .coverBlurred, "2": .coverBlurred]])
    }

    // MARK: Gates and local lists

    func testSeriesGateLevels() {
        let gate = SeriesGate(hidden: ["1"], blurred: ["1", "2"], coverBlurred: ["2", "3"], offHome: ["3", "4"])
        XCTAssertEqual(["1", "2", "3", "4", "5"].map(gate.level(of:)), [.hidden, .blurred, .coverBlurred, .offHome, .visible])
        XCTAssertEqual(gate.ids(at: .coverBlurred), ["3"])
        XCTAssertEqual(gate.ids(at: .offHome), ["4"])
        XCTAssertEqual(gate.notOnHome, ["1", "2", "3", "4"])
    }

    /// Home and Top Shelf take only Visible series; Favorites keeps every
    /// level but Hidden; History (which opens without the PIN) leaves the
    /// locked ones out.
    func testWhereEachLevelShows() {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        let server = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k")!)
        s.addServer(server)
        let series = ["1", "2", "3", "4", "5"].map {
            SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: $0), title: $0, coverURL: nil)
        }
        for one in series { s.setFavorite(one, true, profile: me) }
        let filter = ContentFilter(hiddenGenres: ["A"], blurredGenres: ["B"], mildGenres: ["C": .coverBlurred, "D": .offHome])
        s.setContentRules(ContentRules(filter: filter))
        let gates = [server.id: SeriesGate(hidden: ["1"], blurred: ["2"], coverBlurred: ["3"], offHome: ["4"])]

        XCTAssertEqual(ContentVisibility.visible(series, filter: filter, gates: gates, upTo: .visible).map(\.title), ["5"])
        XCTAssertEqual(ContentVisibility.visible(series, filter: filter, gates: gates, upTo: .strictestOpen).map(\.title),
                       ["3", "4", "5"])
        XCTAssertEqual(Set(s.visibleFavorites(profile: me, gates: gates).map(\.series.ref.seriesID)), ["2", "3", "4", "5"])
        XCTAssertTrue(s.visibleFavorites(profile: me, gates: [:]).isEmpty, "fails closed until gates load")
        let shelf = TopShelfSnapshot.make(from: s, gates: gates)
        XCTAssertEqual(shelf.sections.flatMap(\.items).map(\.title), ["5"], "only Visible series reach the Top Shelf")
    }

    // MARK: ContentFilteredServer

    private func demo() -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                            latency: .zero)
    }

    func testMildLevelsStayInLibraryAndLeaveHome() async throws {
        for level in ContentLevel.mild {
            let server = ContentFilteredServer(base: demo(), filter: ContentFilter(mildGenres: ["Horror": level]))
            let row = try await server.feed(.recentlyUpdated, limit: 10)
            XCTAssertEqual(row.count, 10)
            XCTAssertFalse(row.contains { Int($0.ref.seriesID)! % 5 == 0 }, "\(level) series stay off Home")

            let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 20)
            XCTAssertEqual(page.items.count, 20, "\(level) series stay in the library")
            for s in page.items {
                let horror = Int(s.ref.seriesID)! % 5 == 0
                XCTAssertEqual(s.filterLevel, horror ? level : .visible, "series \(s.ref.seriesID)")
                XCTAssertEqual(s.isBlurred, horror && level == .coverBlurred, "only Blurred blurs the cover")
            }
            let detail = try await server.seriesDetail("5")
            XCTAssertEqual(detail.summary.filterLevel, level)
            XCTAssertFalse(detail.summary.filterLevel.asksPIN, "opens without the PIN")
        }
    }

    func testReadingListsKeepTheLevelsThatOpenFreely() async throws {
        // Reading list rl-1 is series 1, 2, 3, 1; series 2 is Mystery.
        for level in ContentLevel.mild {
            let server = ContentFilteredServer(base: demo(), filter: ContentFilter(mildGenres: ["Mystery": level]))
            let lists = try await server.collections(.readingList)
            let rl = try XCTUnwrap(lists.first { $0.collectionID == "rl-1" })
            let entries = try await server.readingListEntries(rl)
            XCTAssertEqual(entries.map(\.seriesRef.seriesID), ["1", "2", "3", "1"])
        }
    }

    func testGateHasEveryLevelAndTheStrictestWins() async throws {
        // 5 is Mystery and Horror; 10 is Horror; Demo is every series.
        let filter = ContentFilter(blurredGenres: ["Mystery"], mildGenres: ["Horror": .coverBlurred, "Demo": .offHome])
        let server = ContentFilteredServer(base: demo(), filter: filter)
        let gate = try await server.seriesGate(for: filter)
        XCTAssertEqual(gate.level(of: "5"), .blurred)
        XCTAssertEqual(gate.level(of: "10"), .coverBlurred)
        XCTAssertEqual(gate.level(of: "1"), .offHome)
        let cover = try await server.hiddenSeriesIDs(for: filter.part(.coverBlurred))
        XCTAssertEqual(cover, gate.coverBlurred)
        let offHome = try await server.hiddenSeriesIDs(for: filter.part(.offHome))
        XCTAssertEqual(offHome, gate.offHome)
    }

    func testMildCategoryLevels() async throws {
        let base = demo()
        let categories = try await base.categories()
        let short = try XCTUnwrap(categories.first { $0.id != "all" })
        let filter = ContentFilter.none.withCategories([short.id: .coverBlurred, "all": .offHome])
        XCTAssertTrue(filter.isActive)
        XCTAssertFalse(filter.needsGate, "library levels need no server call")
        XCTAssertEqual(filter.categoryIDs(at: .coverBlurred), [short.id])
        var s = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "1", coverURL: nil)
        s.categoryIDs = ["all"]
        XCTAssertEqual(filter.categoryLevel(of: s), .offHome)
        s.categoryIDs = ["all", short.id]
        XCTAssertEqual(filter.categoryLevel(of: s), .coverBlurred, "the strictest of its libraries")
        XCTAssertNotEqual(filter.cacheKey, ContentFilter.none.withCategories([short.id: .offHome, "all": .offHome]).cacheKey)
    }
}
