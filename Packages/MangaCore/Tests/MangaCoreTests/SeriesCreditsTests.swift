import XCTest
@testable import MangaCore

final class SeriesCreditsTests: XCTestCase {
    private func detail(authors: [String], writers: [String]? = nil, artists: [String]? = nil) -> SeriesDetail {
        var d = SeriesDetail(summary: SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "T", coverURL: nil),
                             synopsis: nil, authors: authors, genres: [], status: nil, chapters: [])
        d.writers = writers
        d.artists = artists
        return d
    }

    func testRolesOnlyWhenTheServerNamesAnArtist() {
        XCTAssertEqual(detail(authors: ["A", "a", " "]).credits, [SeriesCredit(role: nil, names: ["A"])])
        XCTAssertEqual(detail(authors: []).credits, [])
        XCTAssertEqual(detail(authors: ["A", "B"], writers: ["A"], artists: ["B"]).credits,
                       [SeriesCredit(role: "Writer", names: ["A"]), SeriesCredit(role: "Artist", names: ["B"])])
        XCTAssertEqual(detail(authors: ["A"], writers: ["A"], artists: ["a"]).credits,
                       [SeriesCredit(role: "Writer & Artist", names: ["A"])])
        XCTAssertEqual(detail(authors: ["B"], writers: [], artists: ["B"]).credits,
                       [SeriesCredit(role: "Artist", names: ["B"])])
    }
}
