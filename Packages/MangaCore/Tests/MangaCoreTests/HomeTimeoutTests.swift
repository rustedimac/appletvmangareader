import XCTest
@testable import MangaCore

/// Home waits a short while for each server, then reveals everything at
/// once (John 2026-12-01). Server names are made up.
final class HomeTimeoutTests: XCTestCase {
    private func demo(_ name: String, latency: Duration) -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: .kavita, name: name, baseURL: URL(string: "https://\(name).invalid")!),
                            seriesCount: 10, latency: latency)
    }

    func testAServerThatDoesNotAnswerInTimeIsFlaggedNotWaitedFor() async {
        let fast = demo("Fast", latency: .milliseconds(10))
        let slow = demo("Slow", latency: .seconds(30))
        let started = ContinuousClock.now
        var sections = [HomeServerSection?](repeating: nil, count: 2)
        for await (index, section) in HomeLoader.each([HomeSource(server: fast), HomeSource(server: slow)],
                                                      limit: 5, timeout: .milliseconds(400)) {
            sections[index] = section
        }
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(5), "the slow server doesn't hold Home up")
        XCTAssertNil(sections[0]?.issue)
        XCTAssertFalse(sections[0]?.rows.isEmpty ?? true)
        XCTAssertEqual(sections[1]?.server.name, "Slow")
        XCTAssertEqual(sections[1]?.issue?.kind, .connection)
        XCTAssertTrue(sections[1]?.issue?.canRetry ?? false)
        XCTAssertTrue(sections[1]?.rows.isEmpty ?? false)
    }

    func testATimedOutServerKeepsTheProfilesOwnContinueReading() {
        let slow = demo("Slow", latency: .seconds(30))
        let mine = SeriesSummary(ref: SeriesRef(serverID: slow.config.id, seriesID: "3"), title: "Harbor Lights", coverURL: nil)
        let section = HomeLoader.timedOut(HomeSource(server: slow, includeContinueReading: false, localContinueReading: [mine]),
                                          after: .seconds(8), limit: 20)
        XCTAssertEqual(section.rows.map(\.feed), [.continueReading])
        XCTAssertEqual(section.issue?.title, "Can't connect")
        XCTAssertTrue(section.issue?.message.contains("8 seconds") ?? false)
    }

    func testDeadlineReturnsWorkThatFinishesInTime() async {
        let value = await Deadline.race(.seconds(2)) { 42 }
        XCTAssertEqual(value, 42)
    }

    func testDeadlineDoesNotWaitForWorkThatIgnoresCancellation() async {
        let started = ContinuousClock.now
        let value: Int? = await Deadline.race(.milliseconds(100)) {
            // Busy-waits without checking for cancellation.
            let end = ContinuousClock.now + .seconds(2)
            while ContinuousClock.now < end { usleep(10_000) }
            return 1
        }
        XCTAssertNil(value)
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(1))
    }

    func testWaitAtMostLetsSlowWorkFinishInTheBackground() async {
        let done = expectation(description: "work finishes after the wait ends")
        let started = ContinuousClock.now
        await Deadline.waitAtMost(.milliseconds(100)) {
            try? await Task.sleep(for: .milliseconds(400))
            done.fulfill()
        }
        XCTAssertLessThan(ContinuousClock.now - started, .milliseconds(350))
        await fulfillment(of: [done], timeout: 3)
    }

    // MARK: Revealed whole

    private let free = ServerConfig(kind: .freeLibrary, name: "Free Library", baseURL: URL(string: "https://free.invalid")!)
    private let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "https://kavita.invalid")!)

    private func section(_ server: ServerConfig, _ ids: [String], issue: ServerIssue? = nil) -> HomeServerSection {
        let series = ids.map { SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: $0), title: "Lantern \($0)", coverURL: nil) }
        return HomeServerSection(server: server, rows: series.isEmpty ? [] : [HomeRow(feed: .recentlyUpdated, series: series)], issue: issue)
    }

    func testApplyRevealsEveryServerTogetherInServerOrder() {
        var home = HomeSnapshot()
        let reload = home.beginReload(key: "k", order: [free.id, kavita.id])
        XCTAssertTrue(home.sections(for: "k").isEmpty)
        XCTAssertFalse(home.isLoaded("k"))
        home.apply([section(kavita, ["k1"]), section(free, ["f1"])], for: reload)
        XCTAssertEqual(home.sections(for: "k").map(\.server.name), ["Free Library", "Kavita"])
        XCTAssertTrue(home.isLoaded("k"))
    }

    func testApplyReplacesOldRowsAndFlagsAServerThatTimedOut() {
        var home = HomeSnapshot()
        let first = home.beginReload(key: "k", order: [free.id, kavita.id])
        home.apply([section(free, ["f1"]), section(kavita, ["k1"])], for: first)
        let second = home.beginReload(key: "k", order: [free.id, kavita.id])
        // Old rows stay on screen until the whole reload is in.
        XCTAssertEqual(home.sections(for: "k")[1].rows.first?.series.first?.ref.seriesID, "k1")
        home.apply([section(free, ["f2"]), section(kavita, [], issue: .timedOut(after: .seconds(8)))], for: second)
        XCTAssertEqual(home.sections(for: "k")[0].rows.first?.series.first?.ref.seriesID, "f2")
        XCTAssertTrue(home.sections(for: "k")[1].rows.isEmpty)
        XCTAssertEqual(home.sections(for: "k")[1].issue?.kind, .connection)
    }

    func testAnOlderReloadNeverApplies() {
        var home = HomeSnapshot()
        let old = home.beginReload(key: "k", order: [free.id])
        let new = home.beginReload(key: "k", order: [free.id])
        home.apply([section(free, ["stale"])], for: old)
        XCTAssertFalse(home.isLoaded("k"))
        home.apply([section(free, ["f1"])], for: new)
        XCTAssertEqual(home.sections(for: "k").first?.rows.first?.series.first?.ref.seriesID, "f1")
    }
}
