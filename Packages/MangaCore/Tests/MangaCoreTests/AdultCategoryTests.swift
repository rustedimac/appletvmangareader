import XCTest
@testable import MangaCore

/// Libraries and categories marked Adult in Content & PIN
/// (`ContentRules.adultCategories`, TESTING_GUIDE PRF-15): never on the Top
/// Shelf whoever is active, counted as X18+ by a profile's age limit, and
/// saved, merged and dropped with their server like Not Tracked.
final class AdultCategoryTests: XCTestCase {
    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
    private var state = AppState.initial()
    private var me: UUID { state.activeProfile!.id }

    override func setUp() {
        state = AppState.initial()
        state.servers.append(server)
    }

    /// A series in library `library`, with no age rating and no genres:
    /// what an untagged adult CBZ library looks like.
    private func series(_ id: String, library: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil,
                      libraryID: library)
    }

    private func mark(_ library: String, limit: ContentFilter = .none) {
        var rules = state.rules
        rules.filter = limit
        rules.setAdult(true, category: library, server: server.id)
        state.setContentRules(rules)
    }

    func testTopShelfLeavesOutAdultLibrariesForAnUnlimitedProfile() {
        mark("7")
        let filter = state.topShelfFilter(profile: me, server: server.id)
        XCTAssertEqual(ContentVisibility.level(of: series("1", library: "7"), filter: filter, gates: [server.id: SeriesGate()]),
                       .hidden, "unrated, untagged, in an Adult library: off the Top Shelf")
        XCTAssertEqual(ContentVisibility.level(of: series("2", library: "8"), filter: filter, gates: [server.id: SeriesGate()]),
                       .visible, "unrated elsewhere still shows")
        // The profile itself has no limit, so the library shows in the app.
        XCTAssertEqual(state.contentFilter(profile: me, server: server.id).categoryLevel(of: series("1", library: "7")),
                       .visible)
    }

    func testAnAgeLimitTreatsAdultLibrariesAsX18() {
        mark("7", limit: ContentFilter(maxAgeRating: .teen, ageLimitLevel: .blurred))
        let filter = state.contentFilter(profile: me, server: server.id)
        XCTAssertEqual(filter.categoryLevel(of: series("1", library: "7")), .blurred, "takes the age limit's level")
        XCTAssertEqual(filter.categoryLevel(of: series("2", library: "8")), .visible)
        // A library already Hidden stays Hidden (the stricter level wins).
        var rules = state.rules
        rules.setLevel(.hidden, category: "7", server: server.id)
        state.setContentRules(rules)
        XCTAssertEqual(state.contentFilter(profile: me, server: server.id).categoryLevel(of: series("1", library: "7")),
                       .hidden)
        // A limit at X18+ or none leaves Adult libraries alone.
        XCTAssertEqual(ContentRules(adultCategories: [server.id.uuidString: ["9"]])
                           .levels(server: server.id, under: ContentFilter(maxAgeRating: .x18Plus)), [:])
    }

    func testAdultMarkSavesMergesAndDropsWithItsServer() throws {
        var rules = ContentRules()
        rules.setAdult(true, category: "2", server: server.id)
        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: JSONEncoder().encode(rules)), rules)
        XCTAssertTrue(rules.isAdult(category: "2", server: server.id))
        XCTAssertFalse(rules.isAdult(category: "2", server: UUID()), "the mark is per server")

        // Saved before Adult existed: nothing is marked.
        let old = #"{"filter":{"hiddenGenres":[],"hiddenTags":[],"hideUnrated":false}}"#
        XCTAssertEqual(try JSONDecoder().decode(ContentRules.self, from: Data(old.utf8)).adultCategories, [:])

        let other = ContentRules(adultCategories: ["t": ["9"], server.id.uuidString: ["4"]])
        XCTAssertEqual(ContentRules.strictest([rules, other]).adultCategories,
                       [server.id.uuidString: ["2", "4"], "t": ["9"]])

        rules.setAdult(false, category: "2", server: server.id)
        XCTAssertEqual(rules.adultCategories, [:], "an empty set isn't stored")
        rules.setAdult(true, category: "2", server: server.id)
        rules.removeServer(server.id)
        XCTAssertEqual(rules.adultCategories, [:])
    }
}
