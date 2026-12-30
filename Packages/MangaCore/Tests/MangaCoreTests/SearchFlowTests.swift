import XCTest
@testable import MangaCore

/// Search's recent list and the suggestions shown while typing.
final class SearchFlowTests: XCTestCase {
    private let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.invalid")!)
    private let komga = ServerConfig(kind: .komga, name: "Komga", baseURL: URL(string: "http://komga.invalid")!)

    private func series(_ id: String, _ title: String, on server: ServerConfig, authors: [String] = []) -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: title, coverURL: nil)
        s.authors = authors
        return s
    }

    // MARK: Recent searches

    func testRecentsAreNewestFirstWithoutRepeatsAndCapped() {
        var prefs = SearchPreferences()
        for n in 1...12 { prefs.record(RecentSearch(kind: .query, text: "query \(n)")) }
        XCTAssertEqual(prefs.recents.count, SearchPreferences.recentLimit)
        XCTAssertEqual(prefs.recents.first?.text, "query 12")
        XCTAssertEqual(prefs.recents.last?.text, "query 3")

        prefs.record(RecentSearch(kind: .query, text: " QUERY 5 "))
        XCTAssertEqual(prefs.recents.first?.text, "QUERY 5", "searched again moves to the top, case ignored")
        XCTAssertEqual(prefs.recents.filter { SearchMatch.fold($0.text) == "query 5" }.count, 1)

        prefs.record(RecentSearch(kind: .person, text: "query 12"))
        XCTAssertEqual(prefs.recents.filter { SearchMatch.fold($0.text) == "query 12" }.count, 2,
                       "a person and a query with the same text are different entries")
        prefs.record(RecentSearch(kind: .query, text: "   "))
        XCTAssertNotEqual(prefs.recents.first?.text, "", "empty text isn't kept")
    }

    func testRemoveClearAndOffSwitch() {
        var prefs = SearchPreferences()
        prefs.record(RecentSearch(kind: .query, text: "lantern"))
        prefs.record(RecentSearch(kind: .tag, text: "Romance"))
        prefs.remove(prefs.recents[0].id)
        XCTAssertEqual(prefs.recents.map(\.text), ["lantern"])

        prefs.setKeepsRecents(false)
        XCTAssertEqual(prefs.recents, [], "turning recents off clears them")
        prefs.record(RecentSearch(kind: .query, text: "harbor"))
        XCTAssertEqual(prefs.recents, [], "nothing is kept while off")
        prefs.setKeepsRecents(true)
        prefs.record(RecentSearch(kind: .query, text: "harbor"))
        XCTAssertEqual(prefs.recents.map(\.text), ["harbor"])
    }

    func testPreferencesAreSavedPerProfileAndDefaultsSaveNothing() throws {
        var state = AppState()
        let me = UUID()
        XCTAssertNil(state.profileData[me.uuidString]?.search)
        state.updateSearchPreferences(profile: me) { $0.record(RecentSearch(kind: .query, text: "lantern")) }
        state.updateSearchPreferences(profile: me) { $0.mergesServers = true }
        let decoded = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.searchPreferences(profile: me).recents.map(\.text), ["lantern"])
        XCTAssertTrue(decoded.searchPreferences(profile: me).mergesServers)

        state.updateSearchPreferences(profile: me) {
            $0.remove($0.recents[0].id)
            $0.mergesServers = false
        }
        XCTAssertNil(state.profileData[me.uuidString]?.search, "back to the defaults: nothing saved")
    }

    func testUnreadableRecentIsSkipped() throws {
        let json = #"{"recents":[{"kind":"somethingNew","text":"x"},{"kind":"query","text":"lantern","date":0}],"mergesServers":true}"#
        let prefs = try JSONDecoder().decode(SearchPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(prefs.recents.map(\.text), ["lantern"])
        XCTAssertTrue(prefs.keepsRecents)
        XCTAssertTrue(prefs.mergesServers)
    }

    // MARK: Suggestions while typing

    func testTitlesThenPeopleThenTags() {
        let results = [
            ServerSearchResults(server: kavita, series: [
                series("1", "Lantern Courier", on: kavita, authors: ["Aiko Example"]),
                series("2", "The Last Lantern", on: kavita, authors: ["Lana Sample"]),
                series("3", "Harbor Lights", on: kavita, authors: ["Lana Sample"]),
            ]),
            ServerSearchResults(server: komga, series: [
                series("k1", "Lantern", on: komga, authors: ["Lana Sample", "Ren Lantz"]),
            ]),
        ]
        let s = SearchSuggestions.build(query: "lan", results: results,
                                        tagNames: ["Lantern Festivals", "Island Life", "Romance", "Plants"])
        XCTAssertEqual(s.titles.map(\.title), ["Lantern", "Lantern Courier", "The Last Lantern"],
                       "starts with the query first, then a word starting with it; Harbor Lights isn't a title match")
        XCTAssertEqual(s.people.map(\.name), ["Lana Sample", "Ren Lantz"], "starting with the query first")
        XCTAssertEqual(s.people.first?.seriesCount, 3)
        XCTAssertEqual(s.tags.map(\.name), ["Lantern Festivals", "Island Life", "Plants"])
    }

    func testTitlesWithTheWordsApartComeLast() {
        let results = [ServerSearchResults(server: kavita, series: [
            series("1", "Lantern in the Harbor", on: kavita), series("2", "Harbor Lantern", on: kavita), series("3", "Harbor Lights", on: kavita),
        ])]
        func titles(_ query: String) -> [String] { SearchSuggestions.build(query: query, results: results, tagNames: []).titles.map(\.title) }
        XCTAssertEqual(titles("harbor lantern"), ["Harbor Lantern", "Lantern in the Harbor"])
        XCTAssertEqual(titles("\"harbor lantern\""), ["Harbor Lantern"])
    }

    func testTagsMergeAliasesAndGenresComeFirst() {
        let s = SearchSuggestions.build(query: "sci", results: [],
                                        tagNames: ["Sci-Fi", "science fiction", "Scissors", "Sci-Fi"])
        XCTAssertEqual(s.tags.map(\.name), ["Sci-Fi", "Scissors"])
        XCTAssertEqual(s.tags.map(\.kind), [.genre, .tag])
        let alias = SearchSuggestions.build(query: "SF", results: [], tagNames: ["Science Fiction"])
        XCTAssertEqual(alias.tags.map(\.name), ["Science Fiction"], "an alias finds the server's spelling")
    }

    // MARK: Merged results

    func testMergedPutsTitlesFirstThenTakesTurns() {
        let results = [
            ServerSearchResults(server: kavita, series: [
                series("1", "Lantern", on: kavita),
                series("2", "Harbor Lights", on: kavita),
                series("3", "Quiet Tides", on: kavita),
            ]),
            ServerSearchResults(server: komga, series: [
                series("k1", "Garden Days", on: komga),
                series("k2", "Lantern Courier", on: komga),
            ]),
        ]
        XCTAssertEqual(CrossServerSearch.merged(results, query: "lantern").map(\.title),
                       ["Lantern", "Lantern Courier", "Garden Days", "Harbor Lights", "Quiet Tides"],
                       "title matches first; author and genre matches alternate between servers")
    }

    func testEmptyQuerySuggestsNothing() {
        let s = SearchSuggestions.build(query: "  ", results: [ServerSearchResults(server: kavita, series: [
            series("1", "Lantern", on: kavita)])], tagNames: ["Romance"])
        XCTAssertTrue(s.isEmpty)
    }

    func testTheArrowsGoThroughTheSuggestions() {
        let rows = ["a", "b"]
        XCTAssertEqual(SearchSuggestions.step(1, from: nil, in: rows), "a")
        XCTAssertEqual(SearchSuggestions.step(1, from: "b", in: rows), "b")
        XCTAssertNil(SearchSuggestions.step(-1, from: "a", in: rows))
        XCTAssertNil(SearchSuggestions.step(-1, from: nil, in: rows))
        XCTAssertEqual(SearchSuggestions.step(1, from: "gone", in: rows), "a")
        XCTAssertNil(SearchSuggestions.step(1, from: nil, in: []))
    }
}
