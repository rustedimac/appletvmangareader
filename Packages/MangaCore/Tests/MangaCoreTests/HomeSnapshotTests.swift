import XCTest
@testable import MangaCore

/// Home's rows outlive the Home view (`HomeSnapshot`): a Home rebuilt by a
/// theme change shows the rows it had while it reloads, instead of only
/// the fastest source. Titles are made up.
final class HomeSnapshotTests: XCTestCase {
    private let free = ServerConfig(kind: .freeLibrary, name: "Free Library", baseURL: URL(string: "https://free.invalid")!)
    private let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "https://kavita.invalid")!)

    private func section(_ server: ServerConfig, _ ids: [String]) -> HomeServerSection {
        let series = ids.map { SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: $0), title: "Lantern \($0)", coverURL: nil) }
        return HomeServerSection(server: server, rows: [HomeRow(feed: .recentlyUpdated, series: series)])
    }

    private func loaded(_ key: String) -> HomeSnapshot {
        var home = HomeSnapshot()
        var reload = home.beginReload(key: key, order: [free.id, kavita.id])
        home.receive(section(free, ["f1"]), in: &reload)
        home.receive(section(kavita, ["k1"]), in: &reload)
        home.finish(reload)
        return home
    }

    private func servers(_ home: HomeSnapshot, _ key: String) -> [String] {
        home.sections(for: key).map(\.server.name)
    }

    func testReloadForSameKeyKeepsEveryServerUntilItAnswers() {
        var home = loaded("k")
        // A rebuilt Home starts a new reload: every server's rows still show.
        var reload = home.beginReload(key: "k", order: [free.id, kavita.id])
        XCTAssertEqual(servers(home, "k"), ["Free Library", "Kavita"])
        XCTAssertTrue(home.isLoaded("k"), "no spinner while refreshing")

        // The fast built-in source answers first; Kavita's old rows stay, in order.
        home.receive(section(free, ["f2"]), in: &reload)
        XCTAssertEqual(servers(home, "k"), ["Free Library", "Kavita"])
        XCTAssertEqual(home.sections(for: "k")[0].rows[0].series.map(\.ref.seriesID), ["f2"])
        XCTAssertEqual(home.sections(for: "k")[1].rows[0].series.map(\.ref.seriesID), ["k1"])

        home.receive(section(kavita, ["k2"]), in: &reload)
        home.finish(reload)
        XCTAssertEqual(home.sections(for: "k")[1].rows[0].series.map(\.ref.seriesID), ["k2"])
    }

    func testOtherKeyNeverShowsOldRows() {
        var home = loaded("k")
        XCTAssertTrue(servers(home, "other").isEmpty)
        var reload = home.beginReload(key: "other", order: [kavita.id])
        XCTAssertTrue(servers(home, "other").isEmpty)
        XCTAssertTrue(servers(home, "k").isEmpty, "rows of the old key are dropped")
        XCTAssertFalse(home.isLoaded("other"))
        home.receive(section(kavita, ["k3"]), in: &reload)
        XCTAssertEqual(servers(home, "other"), ["Kavita"])
    }

    func testAReloadWithTheSameRowsLooksTheSame() {
        let before = loaded("k")
        var home = before
        let reload = home.beginReload(key: "k", order: [free.id, kavita.id])
        XCTAssertTrue(home.looksSame(as: before), "starting a reload changes nothing on screen")
        home.apply([section(free, ["f1"]), section(kavita, ["k1"])], for: reload)
        XCTAssertTrue(home.looksSame(as: before))
        home.apply([section(free, ["f1"]), section(kavita, ["k2"])], for: reload)
        XCTAssertFalse(home.looksSame(as: before))
        XCTAssertFalse(HomeSnapshot().looksSame(as: before))
    }

    func testOnlyNewestReloadWrites() {
        var home = loaded("k")
        var old = home.beginReload(key: "k", order: [free.id, kavita.id])
        var new = home.beginReload(key: "k", order: [free.id, kavita.id])
        XCTAssertFalse(home.isCurrent(old))
        home.receive(section(kavita, ["stale"]), in: &old)
        XCTAssertEqual(home.sections(for: "k")[1].rows[0].series.map(\.ref.seriesID), ["k1"])
        home.receive(section(kavita, ["k4"]), in: &new)
        XCTAssertEqual(home.sections(for: "k")[1].rows[0].series.map(\.ref.seriesID), ["k4"])
    }

    // MARK: Reading shows on Home without a reload (John, 2026-11-29)

    private func summary(_ server: ServerConfig, _ id: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Lantern \(id)", coverURL: nil)
    }

    private func continueReading(_ home: HomeSnapshot, _ server: ServerConfig) -> [String] {
        home.sections.first { $0.id == server.id }?.rows.first { $0.feed == .continueReading }?.series.map(\.ref.seriesID) ?? []
    }

    func testReadingANewSeriesAddsAContinueReadingRow() {
        var home = loaded("k")
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(home.noteReading(summary(kavita, "k9"), at: now))
        XCTAssertEqual(continueReading(home, kavita), ["k9"])
        XCTAssertEqual(home.sections(for: "k")[1].rows.first?.feed, .continueReading, "Continue Reading goes first")
        XCTAssertEqual(home.sections(for: "k")[1].rows.first?.series.first?.feedDate, now)
        XCTAssertTrue(continueReading(home, free).isEmpty, "other servers are untouched")
    }

    func testReadingMovesTheSeriesToTheFrontOnce() {
        var home = loaded("k")
        let start = Date(timeIntervalSince1970: 1_000)
        home.noteReading(summary(kavita, "a"), at: start)
        home.noteReading(summary(kavita, "b"), at: start.addingTimeInterval(1))
        XCTAssertEqual(continueReading(home, kavita), ["b", "a"])
        XCTAssertTrue(home.noteReading(summary(kavita, "a"), at: start.addingTimeInterval(2)))
        XCTAssertEqual(continueReading(home, kavita), ["a", "b"], "moved, not duplicated")
        // Page after page of the same series changes nothing...
        XCTAssertFalse(home.noteReading(summary(kavita, "a"), at: start.addingTimeInterval(30)))
        // ...until the date is worth moving.
        XCTAssertTrue(home.noteReading(summary(kavita, "a"), at: start.addingTimeInterval(200)))
        XCTAssertEqual(continueReading(home, kavita), ["a", "b"])
    }

    func testReadingKeepsTheRowWithinItsLimit() {
        var home = loaded("k")
        for n in 0..<5 { home.noteReading(summary(kavita, "s\(n)"), at: Date(timeIntervalSince1970: Double(n)), limit: 3) }
        XCTAssertEqual(continueReading(home, kavita), ["s4", "s3", "s2"])
    }

    func testReadingFromAServerNotOnHomeDoesNothing() {
        var home = HomeSnapshot()
        XCTAssertFalse(home.noteReading(summary(kavita, "k1"), at: Date()))
        XCTAssertTrue(home.sections.isEmpty)
    }

    func testReloadReplacesWhatReadingPutIn() {
        var home = loaded("k")
        home.noteReading(summary(kavita, "k9"), at: Date())
        var reload = home.beginReload(key: "k", order: [free.id, kavita.id])
        home.receive(section(kavita, ["k2"]), in: &reload)
        home.finish(reload)
        XCTAssertTrue(continueReading(home, kavita).isEmpty, "the server's answer wins")
    }

    // MARK: When Home reloads on its own

    func testPollBacksOffWhileAServerFailsAndRecovers() {
        var interval = HomeRefreshPolicy.pollInterval
        interval = HomeRefreshPolicy.nextPollInterval(after: interval, failed: true)
        XCTAssertEqual(interval, 180)
        for _ in 0..<5 { interval = HomeRefreshPolicy.nextPollInterval(after: interval, failed: true) }
        XCTAssertEqual(interval, HomeRefreshPolicy.maxPollInterval)
        XCTAssertEqual(HomeRefreshPolicy.nextPollInterval(after: interval, failed: false), HomeRefreshPolicy.pollInterval)
    }

    func testReloadIsDueOnlyOnceRowsAreOldEnough() {
        let now = Date(timeIntervalSince1970: 10_000)
        XCTAssertFalse(HomeRefreshPolicy.isDue(lastStarted: nil, now: now, minimumAge: 30), "Home hasn't loaded yet")
        XCTAssertFalse(HomeRefreshPolicy.isDue(lastStarted: now.addingTimeInterval(-10), now: now, minimumAge: 30))
        XCTAssertTrue(HomeRefreshPolicy.isDue(lastStarted: now.addingTimeInterval(-45), now: now, minimumAge: 30))
    }
}
