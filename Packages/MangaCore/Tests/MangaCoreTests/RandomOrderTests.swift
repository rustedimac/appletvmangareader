import XCTest
@testable import MangaCore

final class RandomOrderTests: XCTestCase {
    private let server = UUID(uuidString: "7C9E6679-7425-40DE-944B-E07FC1F90AE7")!

    private func series(_ n: Int) -> [SeriesSummary] {
        (1...n).map { SeriesSummary(ref: SeriesRef(serverID: server, seriesID: "\($0)"), title: "Series \($0)", coverURL: nil) }
    }

    func testSameSeedSameOrderNewSeedNewOrder() {
        let items = series(50)
        let a = RandomOrder.shuffled(items, seed: 42).map(\.ref)
        XCTAssertEqual(a, RandomOrder.shuffled(items, seed: 42).map(\.ref), "stable for a seed")
        XCTAssertEqual(a, RandomOrder.shuffled(items.reversed(), seed: 42).map(\.ref),
                       "doesn't depend on the order the series arrived in")
        XCTAssertNotEqual(a, RandomOrder.shuffled(items, seed: 43).map(\.ref), "a new seed reshuffles")
        XCTAssertNotEqual(a, items.map(\.ref), "actually shuffled")
        XCTAssertEqual(Set(a), Set(items.map(\.ref)), "nothing lost or repeated")
    }

    func testAddingASeriesDoesNotMoveTheOthers() {
        let items = series(30)
        let before = RandomOrder.shuffled(items, seed: 7).map(\.ref)
        let after = RandomOrder.shuffled(items + series(31).suffix(1), seed: 7).map(\.ref)
        XCTAssertEqual(after.filter { before.contains($0) }, before)
    }

    func testLoadPagesThroughTheCategoryThenShuffles() async throws {
        let all = series(45)
        var requested: [Int] = []
        let result = try await RandomOrder.load(seed: 9, pageSize: 20) { page, size in
            requested.append(page)
            return RandomOrder.page(page, of: all, pageSize: size)
        }
        XCTAssertEqual(requested, [1, 2, 3])
        XCTAssertFalse(result.truncated)
        XCTAssertEqual(result.series.map(\.ref), RandomOrder.shuffled(all, seed: 9).map(\.ref))
    }

    func testLoadStopsAtTheLimit() async throws {
        let all = series(100)
        let result = try await RandomOrder.load(seed: 1, maxItems: 30, pageSize: 20) { page, size in
            RandomOrder.page(page, of: all, pageSize: size)
        }
        XCTAssertTrue(result.truncated)
        XCTAssertEqual(result.series.count, 30)
        XCTAssertEqual(Set(result.series.map(\.ref)), Set(all.prefix(30).map(\.ref)))
    }

    func testLocalPaging() {
        let items = Array(1...25)
        XCTAssertEqual(RandomOrder.page(1, of: items, pageSize: 10).items, Array(1...10))
        XCTAssertTrue(RandomOrder.page(2, of: items, pageSize: 10).hasMore)
        XCTAssertEqual(RandomOrder.page(3, of: items, pageSize: 10).items, Array(21...25))
        XCTAssertFalse(RandomOrder.page(3, of: items, pageSize: 10).hasMore)
        XCTAssertEqual(RandomOrder.page(4, of: items, pageSize: 10).items, [])
    }

    func testRandomIsNotTitleOrderAndDecodesTolerantly() throws {
        XCTAssertFalse(LibrarySort.random.isTitleOrder, "the A–Z index hides")
        XCTAssertEqual(LibrarySort.random.title, "Random")
        let defaults = try JSONDecoder().decode(LibraryDefaults.self, from: Data(#"{"sort":"random"}"#.utf8))
        XCTAssertEqual(defaults.sort, .random)
    }
}
