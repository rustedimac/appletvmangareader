import XCTest
@testable import MangaCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A server is only flagged "Can't connect" when it keeps failing, and any
/// answer clears it (John 2026-12-01: the warning was far too sensitive).
final class ServerHealthTests: XCTestCase {
    private let server = UUID()
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let down = ServerIssue(error: URLError(.cannotConnectToHost))
    private let slow = ServerIssue.timedOut(after: .seconds(8))

    private func settled() -> ServerHealth {
        var health = ServerHealth()
        health.beginSettling(at: start, for: 0)
        return health
    }

    func testOneFailedCheckIsNotShownAndAsksForAQuietRecheck() {
        var health = settled()
        let next = health.noteFailure(server, issue: slow, at: start)
        XCTAssertEqual(next, .recheck(after: ServerHealth.recheckDelay))
        XCTAssertNil(health.visibleIssue(slow, for: server), "a single slow answer isn't a down server")
        XCTAssertFalse(health.isConfirmedDown(server))
    }

    func testRepeatedFailuresAreShown() {
        var health = settled()
        _ = health.noteFailure(server, issue: slow, at: start)
        let next = health.noteFailure(server, issue: down, at: start.addingTimeInterval(4))
        XCTAssertEqual(next, .nothing)
        XCTAssertEqual(health.visibleIssue(down, for: server)?.title, "Can't connect")
    }

    func testAnyAnswerClearsAConfirmedIssue() {
        var health = settled()
        _ = health.noteFailure(server, issue: down, at: start)
        _ = health.noteFailure(server, issue: down, at: start)
        XCTAssertTrue(health.hasFailures(server))
        health.noteAnswered(server)
        XCTAssertNil(health.visibleIssue(down, for: server), "the stale note goes once the server answers")
        XCTAssertFalse(health.hasFailures(server))
        // Counting starts over: one more failure isn't shown.
        _ = health.noteFailure(server, issue: down, at: start)
        XCTAssertNil(health.visibleIssue(down, for: server))
    }

    func testAnAnswerBetweenFailuresResetsTheCount() {
        var health = settled()
        _ = health.noteFailure(server, issue: down, at: start)
        health.noteAnswered(server)
        _ = health.noteFailure(server, issue: down, at: start.addingTimeInterval(90))
        XCTAssertNil(health.visibleIssue(down, for: server))
    }

    func testFailuresRightAfterLaunchOrTheForegroundDontCount() {
        var health = ServerHealth()
        health.beginSettling(at: start, for: 8)
        XCTAssertTrue(health.isSettling(at: start.addingTimeInterval(2)))
        let next = health.noteFailure(server, issue: down, at: start.addingTimeInterval(2))
        XCTAssertEqual(next, .recheck(after: 6 + ServerHealth.recheckDelay), "rechecks once the network has settled")
        _ = health.noteFailure(server, issue: down, at: start.addingTimeInterval(5))
        XCTAssertNil(health.visibleIssue(down, for: server))
        XCTAssertFalse(health.isSettling(at: start.addingTimeInterval(9)))
        // After settling, it takes two failures again.
        _ = health.noteFailure(server, issue: down, at: start.addingTimeInterval(11))
        XCTAssertNil(health.visibleIssue(down, for: server))
        _ = health.noteFailure(server, issue: down, at: start.addingTimeInterval(14))
        XCTAssertNotNil(health.visibleIssue(down, for: server))
    }

    func testSettlingAgainKeepsAServerThatIsReallyDownFlagged() {
        var health = settled()
        _ = health.noteFailure(server, issue: down, at: start)
        _ = health.noteFailure(server, issue: down, at: start)
        health.beginSettling(at: start.addingTimeInterval(60), for: 8)
        XCTAssertNotNil(health.visibleIssue(down, for: server))
    }

    func testRequestsCutOffInTheBackgroundNeverCount() {
        for error: Error in [URLError(.cancelled), URLError(.networkConnectionLost), CancellationError()] {
            let issue = ServerIssue(error: error)
            XCTAssertTrue(issue.interrupted, "\(error)")
            var health = settled()
            for _ in 0..<5 {
                XCTAssertEqual(health.noteFailure(server, issue: issue, at: start), .recheck(after: ServerHealth.recheckDelay))
            }
            XCTAssertNil(health.visibleIssue(issue, for: server))
            XCTAssertFalse(health.hasFailures(server))
        }
        XCTAssertFalse(ServerIssue(error: URLError(.cannotConnectToHost)).interrupted)
        XCTAssertFalse(ServerIssue.timedOut(after: .seconds(8)).interrupted)
    }

    func testSignInAndFilterIssuesShowAtOnce() {
        var health = settled()
        let signIn = ServerIssue(error: MangaError.unauthorized)
        XCTAssertEqual(health.noteFailure(server, issue: signIn, at: start), .nothing)
        XCTAssertEqual(health.visibleIssue(signIn, for: server)?.kind, .signIn)
        let filtered = ServerIssue(error: MangaError.contentFilterUnsupported)
        XCTAssertEqual(health.visibleIssue(filtered, for: server)?.kind, .hiddenByFilters)
    }

    func testServersAreTrackedSeparately() {
        var health = settled()
        let other = UUID()
        _ = health.noteFailure(server, issue: down, at: start)
        _ = health.noteFailure(server, issue: down, at: start)
        XCTAssertNotNil(health.visibleIssue(down, for: server))
        XCTAssertNil(health.visibleIssue(down, for: other))
    }

    // MARK: Rechecks wait longer than Home

    private func demo(latency: Duration) -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Lantern", baseURL: URL(string: "https://lantern.invalid")!),
                            seriesCount: 10, latency: latency)
    }

    func testARecheckGivesASlowServerTheTimeHomeDidNot() async {
        let slowServer = demo(latency: .milliseconds(600))
        var first: HomeServerSection?
        for await (_, section) in HomeLoader.each([HomeSource(server: slowServer)], limit: 5, timeout: .milliseconds(200)) {
            first = section
        }
        XCTAssertEqual(first?.issue?.kind, .connection, "Home stopped waiting")
        let recheck = await HomeLoader.check(HomeSource(server: slowServer), limit: 5, timeout: .seconds(5))
        XCTAssertNil(recheck.issue)
        XCTAssertFalse(recheck.rows.isEmpty, "the recheck brings the rows")
    }

    func testARecheckOfAServerThatStillDoesNotAnswerTimesOut() async {
        let section = await HomeLoader.check(HomeSource(server: demo(latency: .seconds(30))), limit: 5,
                                             timeout: .milliseconds(200))
        XCTAssertEqual(section.issue?.kind, .connection)
        XCTAssertFalse(section.issue?.interrupted ?? true)
    }

    // MARK: A recheck's section goes in place

    func testReplacePutsOneServersSectionInPlace() {
        let a = ServerConfig(kind: .kavita, name: "A", baseURL: URL(string: "https://a.invalid")!)
        let b = ServerConfig(kind: .suwayomi, name: "B", baseURL: URL(string: "https://b.invalid")!)
        var home = HomeSnapshot()
        let reload = home.beginReload(key: "k", order: [a.id, b.id])
        home.apply([HomeServerSection(server: a, rows: []),
                    HomeServerSection(server: b, rows: [], issue: ServerIssue.timedOut(after: .seconds(8)))], for: reload)
        let series = SeriesSummary(ref: SeriesRef(serverID: b.id, seriesID: "1"), title: "Harbor Lights", coverURL: nil)
        XCTAssertTrue(home.replace(HomeServerSection(server: b, rows: [HomeRow(feed: .newlyAdded, series: [series])]), key: "k"))
        XCTAssertEqual(home.sections.map(\.server.name), ["A", "B"])
        XCTAssertNil(home.sections[1].issue)
        XCTAssertEqual(home.sections[1].rows.first?.series.first?.title, "Harbor Lights")
        XCTAssertFalse(home.replace(HomeServerSection(server: b, rows: []), key: "other"), "rows of another profile stay out")
    }

    // MARK: Any answer reports itself

    func testAnswersAreReportedButFilesOnDiskAreNot() async throws {
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func bump() { lock.lock(); value += 1; lock.unlock() }
            var count: Int { lock.lock(); defer { lock.unlock() }; return value }
        }
        struct Answers: HTTPTransport {
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                (Data(), HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!)
            }
        }
        struct Fails: HTTPTransport {
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.cannotConnectToHost) }
        }
        let counter = Counter()
        let answering = AnswerReportingTransport(inner: Answers()) { counter.bump() }
        _ = try await answering.send(URLRequest(url: URL(string: "http://lantern.invalid/api")!))
        XCTAssertEqual(counter.count, 1, "any status is an answer")
        _ = try await answering.send(URLRequest(url: URL(fileURLWithPath: "/tmp/page.jpg")))
        XCTAssertEqual(counter.count, 1, "a file on disk says nothing about the server")
        let failing = AnswerReportingTransport(inner: Fails()) { counter.bump() }
        _ = try? await failing.send(URLRequest(url: URL(string: "http://lantern.invalid/api")!))
        XCTAssertEqual(counter.count, 1)
    }
}
