import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Runs `StumpClient` against a real Stump server. Skipped unless
/// `STUMP_LIVE_URL` is set, plus `STUMP_LIVE_API_KEY` or
/// `STUMP_LIVE_USERNAME` / `STUMP_LIVE_PASSWORD`. The server needs at least
/// one library with a series. Progress is saved on an unread book and then
/// cleared.
///
///     STUMP_LIVE_URL=http://localhost:10801 STUMP_LIVE_API_KEY=… swift test --filter StumpLiveTests
final class StumpLiveTests: XCTestCase {
    func makeClient() throws -> StumpClient {
        let env = ProcessInfo.processInfo.environment
        guard let address = env["STUMP_LIVE_URL"], let url = URL(string: address) else {
            throw XCTSkip("Set STUMP_LIVE_URL to run against a real Stump")
        }
        return StumpClient(config: ServerConfig(kind: .stump, name: "Live Stump", baseURL: url),
                           apiKey: env["STUMP_LIVE_API_KEY"], username: env["STUMP_LIVE_USERNAME"],
                           password: env["STUMP_LIVE_PASSWORD"], transport: URLSessionTransport())
    }

    func testBrowseAndSearch() async throws {
        let client = try makeClient()
        try await LiveServerWalk.run(client)
        let libraries = try await client.categories()
        let library = try XCTUnwrap(libraries.first)
        let page = try await client.series(in: library, page: 1, pageSize: 1)
        let series = try XCTUnwrap(page.items.first)
        let hits = try await client.search(String(series.title.prefix(4)).uppercased())
        XCTAssertTrue(hits.contains { $0.ref == series.ref }, "search didn't find \(series.title)")
        if let author = series.authors?.first {
            let byAuthor = try await client.search(author)
            XCTAssertTrue(byAuthor.contains { $0.ref == series.ref }, "search didn't find \(author)")
        }
        for progress in ReadProgressFilter.allCases {
            _ = try await client.series(in: library, page: 1, pageSize: 5, sort: .default,
                                        filter: LibraryFilter(statuses: [.ongoing], readProgress: progress))
        }
        for sort in LibrarySort.allCases {
            _ = try await client.series(in: library, page: 1, pageSize: 5, sort: sort)
        }
        _ = try await client.contentFacets()
        _ = try await client.people()
        _ = try await client.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen, hideUnrated: true))
    }

    /// An unread picture book and an unread EPUB, when the server has them.
    func testSaveProgressAndClearIt() async throws {
        let client = try makeClient()
        var pictures: Chapter?, epub: Chapter?
        for library in try await client.categories() {
            for item in try await client.series(in: library, page: 1, pageSize: 20).items {
                for c in try await client.seriesDetail(item.ref.seriesID).chapters where !c.isRead && c.lastReadAt == nil {
                    if c.format == .epub { epub = epub ?? c } else if c.pageCount > 2 { pictures = pictures ?? c }
                }
            }
        }
        for chapter in [pictures, epub].compactMap({ $0 }) {
            func now() async throws -> Chapter? {
                try await client.seriesDetail(chapter.seriesRef.seriesID).chapters.first { $0.id == chapter.id }
            }
            try await client.saveProgress(chapter: chapter, libraryID: nil, page: 1, completed: false)
            var saved = try await now()
            XCTAssertEqual(saved?.lastPageRead, 1)
            XCTAssertEqual(saved?.isRead, false)
            XCTAssertNotNil(saved?.lastReadAt)
            let reading = try await client.feed(.continueReading, limit: 5)
            XCTAssertEqual(reading.first?.ref, chapter.seriesRef)

            try await client.saveProgress(chapter: chapter, libraryID: nil, page: chapter.pageCount - 1, completed: true)
            saved = try await now()
            XCTAssertEqual(saved?.isRead, true)
            try await client.markUnread(chapters: [chapter])
            saved = try await now()
            XCTAssertEqual(saved?.isRead, false)
            XCTAssertNil(saved?.lastReadAt)
        }
    }
}
