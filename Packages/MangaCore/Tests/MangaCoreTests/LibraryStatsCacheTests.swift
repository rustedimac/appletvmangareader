import XCTest
@testable import MangaCore

final class LibraryStatsCacheTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("LibraryStatsCacheTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("stats.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func entry(_ total: Int?, at seconds: TimeInterval = 0, server: UUID = UUID()) -> LibraryStatsCache.Entry {
        LibraryStatsCache.Entry(stats: LibraryStats(categories: ["1": 12, "2": 30], totalSeries: total, categoryCount: 2,
                                                    libraries: [MangaCategory(id: "2", name: "Manga"), MangaCategory(id: "1", name: "Novels")]),
                                loadedAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds), serverID: server)
    }

    func testRoundTripsEntries() throws {
        let entries = ["a": entry(42), "b": entry(nil, at: 5)]
        try LibraryStatsCache.save(entries, to: url)
        XCTAssertEqual(LibraryStatsCache.load(from: url), entries)
    }

    func testMissingFileGivesNothing() {
        XCTAssertTrue(LibraryStatsCache.load(from: url).isEmpty)
    }

    func testUnreadableFileGivesNothing() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(LibraryStatsCache.load(from: url).isEmpty)
    }

    func testBadEntryCostsOnlyItself() throws {
        let server = UUID()
        let json = """
        {"entries":{
          "good":{"categories":{"1":3},"total":3,"categoryCount":1,"libraries":[],"loadedAt":0,"server":"\(server.uuidString)"},
          "noLibraries":{"categories":{"1":3},"total":3,"categoryCount":1,"loadedAt":0,"server":"\(server.uuidString)"},
          "noServer":{"categories":{"1":3},"total":3,"categoryCount":1,"libraries":[],"loadedAt":0},
          "garbage":"x"
        }}
        """
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
        let loaded = LibraryStatsCache.load(from: url)
        XCTAssertEqual(Array(loaded.keys), ["good"])
        XCTAssertEqual(loaded["good"]?.stats.totalSeries, 3)
        XCTAssertEqual(loaded["good"]?.serverID, server)
    }

    func testKeepsOnlyNewestEntries() throws {
        var entries: [String: LibraryStatsCache.Entry] = [:]
        for i in 0..<(LibraryStatsCache.limit + 5) { entries["k\(i)"] = entry(i, at: TimeInterval(i)) }
        try LibraryStatsCache.save(entries, to: url)
        let loaded = LibraryStatsCache.load(from: url)
        XCTAssertEqual(loaded.count, LibraryStatsCache.limit)
        XCTAssertNil(loaded["k0"])
        XCTAssertNotNil(loaded["k\(LibraryStatsCache.limit + 4)"])
    }
}
