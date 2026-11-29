import XCTest
@testable import MangaCore

final class GenreSearchTests: XCTestCase {
    private func demo(_ count: Int) -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                            seriesCount: count, latency: .zero)
    }

    func testFiltersEveryLibraryAndListsEachSeriesOnce() async {
        // "all" holds every series and "short" every third: Mystery is ids
        // 2, 5, 8, ... (n % 3 == 2), none of them in "short".
        let result = await GenreSearch.run("mystery", on: demo(30))
        XCTAssertNil(result.errorMessage)
        let ids = result.series.map(\.ref.seriesID)
        XCTAssertEqual(Set(ids), Set((1...30).filter { $0 % 3 == 2 }.map(String.init)))
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    func testSharedSeriesAreNotRepeatedAcrossLibraries() async {
        // "Demo" is on every series; multiples of 3 are in both libraries.
        let result = await GenreSearch.run("Demo", on: demo(130))
        let ids = result.series.map(\.ref.seriesID)
        XCTAssertEqual(ids.count, 130, "pages through the 60-series pages")
        XCTAssertEqual(Set(ids).count, 130)
    }

    func testLimitAndEmptyName() async {
        let limited = await GenreSearch.run("Demo", on: demo(130), limit: 70)
        XCTAssertEqual(limited.series.count, 70)
        let empty = await GenreSearch.run("  ", on: demo(10))
        XCTAssertTrue(empty.series.isEmpty)
    }
}
