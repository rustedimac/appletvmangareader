import XCTest
@testable import MangaCore

final class BrowseFacetsTests: XCTestCase {
    func testKnownGenresMergeAcrossServersAndOtherNamesAreTags() {
        let facets = BrowseFacet.build(["SF", "Romance", "Science Fiction", "romance", "Time Travel", "Seinen", " "])
        XCTAssertEqual(facets.map(\.name), ["Romance", "Sci-Fi", "Seinen", "Time Travel"])
        XCTAssertEqual(facets.map(\.kind), [.genre, .genre, .demographic, .tag])
    }

    func testSpellingsCoverEveryAliasOfAKnownGenre() {
        let sciFi = GenreVocabulary.spellings("SF")
        XCTAssertEqual(sciFi.first, "SF")
        XCTAssertTrue(sciFi.contains("Sci-Fi") && sciFi.contains("Science Fiction"))
        XCTAssertEqual(GenreVocabulary.spellings("Time Travel"), ["Time Travel"])
    }

    func testNewestOrdersPutSeriesWithoutADateLast() {
        func series(_ title: String, added: TimeInterval?, updated: TimeInterval?) -> SeriesSummary {
            var s = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: title), title: title, coverURL: nil)
            s.serverAddedAt = added.map(Date.init(timeIntervalSince1970:))
            s.latestChapterAt = updated.map(Date.init(timeIntervalSince1970:))
            return s
        }
        let all = [series("B", added: nil, updated: 5), series("A", added: 1, updated: nil), series("C", added: 9, updated: 2)]
        XCTAssertEqual(LibrarySort.recentlyAdded.ordered(all).map(\.title), ["C", "A", "B"])
        XCTAssertEqual(LibrarySort.recentlyUpdated.ordered(all).map(\.title), ["B", "C", "A"])
        XCTAssertEqual(LibrarySort.titleDescending.ordered(all).map(\.title), ["C", "B", "A"])
    }

    func testPeopleMergeByNameAndSplitCreditLines() {
        XCTAssertEqual(Person.names(inCredit: "Ana Lee, Bo Kim & Cy Moss"), ["Ana Lee", "Bo Kim", "Cy Moss"])
        let merged = Person.merged([[Person(name: "Bo Kim", roles: [.writer])],
                                    [Person(name: "bo kim ", roles: [.artist]), Person(name: "Ana Lee", roles: [.artist])]])
        XCTAssertEqual(merged.map(\.name), ["Ana Lee", "Bo Kim"])
        XCTAssertEqual(merged.last?.roles, [.writer, .artist])
    }

    func testFacetPageAsksForEveryAliasAndSorts() async {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                         seriesCount: 30, latency: .zero)
        let all = await GenreSearch.facet("Mystery", on: server, sort: .titleDescending)
        XCTAssertFalse(all.series.isEmpty)
        XCTAssertEqual(all.series.map(\.title), all.series.map(\.title).sorted { $0.localizedStandardCompare($1) == .orderedDescending })
        let people = try? await server.people()
        XCTAssertEqual(people?.map(\.name), ["Demo Author"])
    }

    func testPeopleWhoseEverySeriesIsHiddenAreLeftOut() async throws {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                         seriesCount: 30, latency: .zero)
        let someHidden = ContentFilteredServer.wrapping(server, filter: ContentFilter(hiddenGenres: ["Horror"]))
        let someHiddenPeople = try await someHidden.people()
        XCTAssertEqual(someHiddenPeople.map(\.name), ["Demo Author"])
        let allHidden = ContentFilteredServer.wrapping(server, filter: ContentFilter(hiddenGenres: ["Demo"]))
        let allHiddenPeople = try await allHidden.people()
        XCTAssertEqual(allHiddenPeople, [])
    }
}
