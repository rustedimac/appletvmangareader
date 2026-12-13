import XCTest
@testable import MangaCore

/// `WholeCategory.load`, which Random and Author order load the library
/// with: past 3,000 series, pages in parallel, repeats and loops.
final class WholeCategoryTests: XCTestCase {
    private static let server = UUID(uuidString: "7C9E6679-7425-40DE-944B-E07FC1F90AE7")!

    private static func series(_ ids: some Sequence<Int>) -> [SeriesSummary] {
        ids.map { SeriesSummary(ref: SeriesRef(serverID: server, seriesID: "\($0)"), title: "Series \($0)", coverURL: nil) }
    }

    /// A fake server: `total` series in pages, counting requests and how
    /// many were in flight at once. Later pages answer sooner, so pages
    /// arrive out of order.
    private actor FakeServer {
        let all: [SeriesSummary]
        private(set) var requested: [Int] = []
        private(set) var inFlight = 0
        private(set) var mostInFlight = 0

        init(total: Int) { all = WholeCategoryTests.series(1...max(1, total)).prefix(total).map { $0 } }

        func page(_ page: Int, _ size: Int) async throws -> Paged<SeriesSummary> {
            requested.append(page)
            inFlight += 1
            mostInFlight = max(mostInFlight, inFlight)
            try await Task.sleep(nanoseconds: UInt64(max(0, 6 - page % 5)) * 1_000_000)
            inFlight -= 1
            return RandomOrder.page(page, of: all, pageSize: size)
        }
    }

    @MainActor
    func testLoadsMoreThan3000SeriesInOrderWithPagesInParallel() async throws {
        let server = FakeServer(total: 10_050)
        var reported: [Int] = []
        let result = try await WholeCategory.load(pageSize: 200, fetch: { try await server.page($0, $1) },
                                                  progress: { reported.append($0) })
        XCTAssertEqual(result.series.count, 10_050)
        XCTAssertEqual(result.series.map(\.ref.seriesID), (1...10_050).map(String.init), "title order kept")
        XCTAssertFalse(result.truncated)
        let most = await server.mostInFlight
        XCTAssertEqual(most, WholeCategory.parallelPages)
        let requested = await server.requested
        XCTAssertEqual(requested.first, 1, "the first page is asked for alone")
        XCTAssertLessThanOrEqual(requested.count, 51 + WholeCategory.parallelPages, "few pages past the end")
        XCTAssertEqual(reported.last, 10_050)
        XCTAssertEqual(reported, reported.sorted(), "progress only grows")
    }

    /// A small library asks for 2 pages after the first, not 4, so it asks
    /// for at most one page past its end.
    func testSmallLibraryAsksForFewPagesPastTheEnd() async throws {
        let server = FakeServer(total: 300)
        let result = try await WholeCategory.load(pageSize: 200) { try await server.page($0, $1) }
        XCTAssertEqual(result.series.count, 300)
        let most = await server.mostInFlight
        let requested = await server.requested
        XCTAssertLessThanOrEqual(most, 2)
        XCTAssertEqual(requested.sorted(), [1, 2, 3])
    }

    func testOnePageAtATimeWhenTheServerCantJump() async throws {
        let server = FakeServer(total: 450)
        let result = try await WholeCategory.load(pageSize: 200, parallel: 1) { try await server.page($0, $1) }
        XCTAssertEqual(result.series.count, 450)
        let most = await server.mostInFlight
        let requested = await server.requested
        XCTAssertEqual(most, 1)
        XCTAssertEqual(requested, [1, 2, 3])
    }

    func testStopsAtTheLimitAndSaysSo() async throws {
        let server = FakeServer(total: 1_000)
        let result = try await WholeCategory.load(maxItems: 450, pageSize: 100) { try await server.page($0, $1) }
        XCTAssertTrue(result.truncated)
        XCTAssertEqual(result.series.map(\.ref.seriesID), (1...450).map(String.init))
        let requested = await server.requested
        XCTAssertLessThanOrEqual(requested.count, 5, "no pages asked for past the limit")

        let exact = FakeServer(total: 400)
        let whole = try await WholeCategory.load(maxItems: 400, pageSize: 100) { try await exact.page($0, $1) }
        XCTAssertFalse(whole.truncated, "a category exactly at the limit is whole")
        XCTAssertEqual(whole.series.count, 400)
    }

    /// Pages that overlap (a series added while loading shifts the pages)
    /// keep each series once.
    func testDropsRepeats() async throws {
        let result = try await WholeCategory.load(pageSize: 3) { page, _ in
            let start = (page - 1) * 2 + 1  // each page repeats the last of the one before
            return Paged(items: Self.series((start..<start + 3).filter { $0 <= 10 }), hasMore: start + 3 <= 10)
        }
        XCTAssertEqual(result.series.map(\.ref.seriesID), (1...10).map(String.init))
        XCTAssertFalse(result.truncated)
    }

    /// A content filter answers for a page it hides wholly with the next
    /// shown one (`ContentFilteredServer.filteredPage`), so pages 2 to 4
    /// repeat page 5: loading goes on past them.
    func testGoesOnPastARunOfHiddenPages() async throws {
        let result = try await WholeCategory.load(pageSize: 10) { page, _ in
            let shown = (2...4).contains(page) ? 5 : page
            return Paged(items: Self.series((shown - 1) * 10 + 1...shown * 10), hasMore: page < 8)
        }
        XCTAssertEqual(result.series.count, 50, "pages 1 and 5 to 8")
        XCTAssertEqual(result.series.last?.ref.seriesID, "80")
    }

    /// A feed whose next link points back at itself, or a server that
    /// ignores the page number, repeats the same page: loading stops after
    /// `maxRepeatedPages` pages with nothing new instead of looping, in
    /// parallel too.
    func testStopsWhenAPageRepeats() async throws {
        for parallel in [1, 4] {
            let result = try await WholeCategory.load(pageSize: 2, parallel: parallel) { _, _ in
                Paged(items: Self.series([1, 2]), hasMore: true)
            }
            XCTAssertEqual(result.series.map(\.title), ["Series 1", "Series 2"])
            XCTAssertFalse(result.truncated)
        }
    }

    /// Author order: a failed author lookup still gives the list, and the
    /// next call tries the lookup again without loading the pages again.
    @MainActor
    func testListKeepsTheLoadAndRetriesAFailedAuthorLookup() async throws {
        struct Boom: Error {}
        let server = FakeServer(total: 30)
        var saved: WholeCategoryList?
        var reported: [Int?] = []
        var lookups = 0
        let fill: ([SeriesSummary]) async throws -> [SeriesSummary] = { list in
            lookups += 1
            if lookups == 1 { throw Boom() }
            return list.map { var s = $0; s.authors = ["Ana Lis"]; return s }
        }
        let first = try await WholeCategory.list(cached: saved, authors: true, fetch: { try await server.page($0, $1) },
                                                 fill: fill, progress: { reported.append($0) }, save: { saved = $0 })
        XCTAssertEqual(first.series.count, 30)
        XCTAssertFalse(first.hasAuthors)
        XCTAssertNil(first.series[0].authors)
        XCTAssertEqual(reported, [30, nil], "the count, then finding authors")

        let second = try await WholeCategory.list(cached: saved, authors: true, fetch: { try await server.page($0, $1) },
                                                  fill: fill, save: { saved = $0 })
        XCTAssertTrue(second.hasAuthors)
        XCTAssertEqual(second.series[0].authors, ["Ana Lis"])
        let requested = await server.requested
        XCTAssertEqual(requested, [1], "loaded once")

        let random = try await WholeCategory.list(cached: saved, authors: false, fetch: { try await server.page($0, $1) },
                                                  fill: { _ in XCTFail("no lookup for Random"); return [] }, save: { saved = $0 })
        XCTAssertEqual(lookups, 2)
        XCTAssertEqual(random.series[0].authors, ["Ana Lis"])

        // An hour later the list loads again, so new series show.
        let later = Date().addingTimeInterval(WholeCategory.lifetime + 1)
        _ = try await WholeCategory.list(cached: saved, now: later, authors: false,
                                         fetch: { try await server.page($0, $1) }, fill: { $0 }, save: { saved = $0 })
        let again = await server.requested
        XCTAssertEqual(again, [1, 1], "loaded again after the lifetime")
    }

    func testAFailedPageFailsTheLoad() async {
        struct Boom: Error {}
        do {
            _ = try await WholeCategory.load(pageSize: 10) { page, _ in
                if page == 3 { throw Boom() }
                return Paged(items: Self.series((page - 1) * 10 + 1...page * 10), hasMore: true)
            }
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error is Boom)
        }
    }
}
