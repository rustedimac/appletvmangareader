import XCTest
@testable import MangaCore

/// Home's rows kept between launches (`HomeRowsCache`) and shown at once
/// through `HomeSnapshot.restore`.
final class HomeRowsCacheTests: XCTestCase {
    private var url: URL!
    private let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "https://kavita.invalid")!)
    private let suwayomi = ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: URL(string: "https://suwayomi.invalid")!)

    override func setUp() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("HomeRowsCacheTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("rows.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func series(_ server: ServerConfig, _ ids: [String]) -> [SeriesSummary] {
        ids.map { SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: $0), title: "Lantern \($0)", coverURL: nil) }
    }

    private func section(_ server: ServerConfig, _ ids: [String], hasMore: Bool = false) -> HomeServerSection {
        HomeServerSection(server: server, rows: [
            HomeRow(feed: .continueReading, series: series(server, ids)),
            HomeRow(feed: .newlyAdded, series: series(server, ids.reversed()), hasMore: hasMore),
        ])
    }

    private func entry(at seconds: TimeInterval = 0) -> HomeRowsCache.Entry {
        HomeRowsCache.Entry(sections: [section(kavita, ["k1", "k2"], hasMore: true), section(suwayomi, ["s1"])],
                            savedAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds))
    }

    func testRoundTripsEntries() throws {
        let entries = ["a": entry(), "b": entry(at: 5)]
        try HomeRowsCache.save(entries, to: url)
        XCTAssertEqual(HomeRowsCache.load(from: url), entries)
    }

    func testMissingOrUnreadableFileGivesNothing() throws {
        XCTAssertTrue(HomeRowsCache.load(from: url).isEmpty)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(HomeRowsCache.load(from: url).isEmpty)
    }

    func testBadPartsCostOnlyThemselves() throws {
        let server = UUID()
        let json = """
        {"entries":{
          "good":{"savedAt":0,"servers":[
            {"id":"\(server.uuidString)","rows":[
              {"feed":"newlyAdded","hasMore":true,"series":[
                {"ref":{"serverID":"\(server.uuidString)","seriesID":"1"},"title":"Lantern 1"},
                {"title":"no ref"}
              ]},
              {"feed":"noSuchFeed","series":[]}
            ]},
            {"rows":[]},
            "garbage"
          ]},
          "noDate":{"servers":[]},
          "garbage":"x"
        }}
        """
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
        let loaded = HomeRowsCache.load(from: url)
        XCTAssertEqual(Array(loaded.keys), ["good"])
        let rows = try XCTUnwrap(loaded["good"]?.rows[server])
        XCTAssertEqual(rows.map(\.feed), [.newlyAdded])
        XCTAssertEqual(rows[0].series.map(\.title), ["Lantern 1"])
        XCTAssertTrue(rows[0].hasMore)
    }

    func testKeepsOnlyNewestEntries() throws {
        var entries: [String: HomeRowsCache.Entry] = [:]
        for i in 0..<(HomeRowsCache.limit + 3) { entries["k\(i)"] = entry(at: TimeInterval(i)) }
        try HomeRowsCache.save(entries, to: url)
        let loaded = HomeRowsCache.load(from: url)
        XCTAssertEqual(loaded.count, HomeRowsCache.limit)
        XCTAssertNil(loaded["k0"])
        XCTAssertNotNil(loaded["k\(HomeRowsCache.limit + 2)"])
    }

    func testServerWithNoRowsIsNotKept() {
        let failed = HomeServerSection(server: suwayomi, rows: [], issue: ServerIssue(kind: .connection, message: "Can't connect"))
        let entry = HomeRowsCache.Entry(sections: [section(kavita, ["k1"]), failed], savedAt: Date())
        XCTAssertEqual(entry.serverIDs, [kavita.id])
    }

    func testSectionsFollowTodaysServersAndOrder() {
        var renamed = kavita
        renamed.name = "Kavita at home"
        let other = ServerConfig(kind: .kavita, name: "New", baseURL: URL(string: "https://new.invalid")!)
        let sections = entry().sections(for: [suwayomi, other, renamed])
        XCTAssertEqual(sections.map(\.server.name), ["Suwayomi", "Kavita at home"], "today's order and names; nothing saved for New")
    }

    // MARK: HomeSnapshot.restore

    func testRestoredRowsShowAsLoadedThenUpdateInPlace() {
        var home = HomeSnapshot()
        XCTAssertTrue(home.restore(entry().sections(for: [kavita, suwayomi]), key: "k"))
        XCTAssertTrue(home.isLoaded("k"), "no spinner and no splash wait over saved rows")
        XCTAssertEqual(home.sections(for: "k").map(\.server.name), ["Kavita", "Suwayomi"])

        // The launch's reload keeps every saved server until it answers.
        let reload = home.beginReload(key: "k", order: [kavita.id, suwayomi.id])
        XCTAssertEqual(home.sections(for: "k").count, 2)
        home.apply([section(kavita, ["k9"])], for: reload)
        XCTAssertEqual(home.sections(for: "k")[0].rows[0].series.map(\.ref.seriesID), ["k9"], "fresh rows replace saved ones")
        XCTAssertEqual(home.sections(for: "k")[1].rows[0].series.map(\.ref.seriesID), ["s1"], "a server that didn't answer keeps its saved rows")
    }

    func testRestoreNeverCoversRowsAlreadyShown() {
        var home = HomeSnapshot()
        let reload = home.beginReload(key: "k", order: [kavita.id])
        home.apply([section(kavita, ["fresh"])], for: reload)
        XCTAssertFalse(home.restore([section(kavita, ["old"])], key: "k"))
        XCTAssertEqual(home.sections(for: "k")[0].rows[0].series.map(\.ref.seriesID), ["fresh"])
    }

    func testRestoreForAnotherKeyReplacesOldKeysRows() {
        var home = HomeSnapshot()
        let reload = home.beginReload(key: "profileA", order: [kavita.id])
        home.apply([section(kavita, ["a"])], for: reload)
        XCTAssertTrue(home.restore([section(kavita, ["b"])], key: "profileB"))
        XCTAssertTrue(home.sections(for: "profileA").isEmpty)
        XCTAssertEqual(home.sections(for: "profileB")[0].rows[0].series.map(\.ref.seriesID), ["b"])
    }

    func testNothingToRestoreChangesNothing() {
        var home = HomeSnapshot()
        XCTAssertFalse(home.restore([], key: "k"))
        XCTAssertFalse(home.isLoaded("k"))
    }
}
