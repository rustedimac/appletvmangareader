import XCTest
@testable import MangaCore

/// Settings > Diagnostics > Home Loading: every step of getting Home's rows,
/// timed, with what each server answered (John 2026-12-09). Server names
/// are made up.
final class HomeLoadLogTests: XCTestCase {
    /// A clock the test moves by hand.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Date(timeIntervalSince1970: 1_000)
        var now: Date { lock.withLock { value } }
        func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
    }

    func testRecordsTimesFromTheStartAndForEachStep() {
        let clock = Clock()
        let log = HomeLoadLog(now: { clock.now })
        clock.advance(1)
        let start = log.mark()
        clock.advance(2.5)
        log.record(.launchConnect, server: "Harbor", since: start, outcome: "Answered at harbor.invalid")
        let event = log.events.first
        XCTAssertEqual(event?.step, .launchConnect)
        XCTAssertEqual(event?.server, "Harbor")
        XCTAssertEqual(event?.seconds ?? 0, 2.5, accuracy: 0.001)
        XCTAssertEqual(event?.at ?? 0, 3.5, accuracy: 0.001)
        XCTAssertFalse(event?.failed ?? true)
        XCTAssertEqual(HomeLoadLog.format(2.5), "2.50 s")
    }

    func testKeepsOnlyTheNewestStepsAndClears() {
        let log = HomeLoadLog(capacity: 3)
        for i in 0..<5 { log.record(.preparation, since: log.mark(), outcome: "step \(i)") }
        XCTAssertEqual(log.events.map(\.outcome), ["step 2", "step 3", "step 4"])
        log.clear()
        XCTAssertTrue(log.events.isEmpty)
    }

    func testAddressIsHostAndPort() {
        XCTAssertEqual(HomeLoadLog.address(URL(string: "http://lantern.invalid:5000/api")!), "lantern.invalid:5000")
        XCTAssertEqual(HomeLoadLog.address(URL(string: "https://lantern.invalid")!), "lantern.invalid")
    }

    /// A step names its server; the address its request went to stays out.
    func testAnErrorIsLoggedWithoutTheAddress() throws {
        let url = try XCTUnwrap(URL(string: "http://kavita.local:5000/api/Plugin/authenticate?apiKey=SECRET"))
        for domain in [NSURLErrorDomain, NSPOSIXErrorDomain, "kCFErrorDomainCFNetwork"] {
            let line = HomeLoadLog.describe(NSError(domain: domain, code: -1005, userInfo: [NSURLErrorFailingURLErrorKey: url]))
            XCTAssertFalse(line.contains("SECRET") || line.contains("kavita.local"), line)
            XCTAssertTrue(line.contains("-1005"), line)
        }
        XCTAssertEqual(HomeLoadLog.describe(MangaError.notFound), "notFound")
    }

    /// The case behind the log: a server answers, one of its feeds fails,
    /// and Home shows the rest with no flag. The log says which feed and why.
    func testAFailedFeedIsLoggedEvenWhenTheServerAnswers() async {
        let log = HomeLoadLog()
        let server = OneFeedFails(failing: .newlyAdded)
        let section = await HomeLoader.load(HomeSource(server: server), limit: 5, log: log)
        XCTAssertNil(section.issue, "Home doesn't flag a server when only some feeds fail")
        XCTAssertFalse(section.rows.contains { $0.feed == .newlyAdded })

        let feeds = log.events.filter { if case .feed = $0.step { return true } else { return false } }
        XCTAssertEqual(Set(feeds.map(\.step)), [.feed(.continueReading), .feed(.recentlyUpdated), .feed(.newlyAdded)])
        let failed = feeds.first { $0.step == .feed(.newlyAdded) }
        XCTAssertTrue(failed?.failed ?? false)
        XCTAssertTrue(failed?.outcome.contains("URLError") ?? false, failed?.outcome ?? "")
        XCTAssertEqual(feeds.first { $0.step == .feed(.recentlyUpdated) }?.outcome, "6 series")
        XCTAssertEqual(feeds.first?.server, "Lantern")
    }

    func testEachLogsEveryServerIncludingOneThatTimesOut() async {
        let log = HomeLoadLog()
        let fast = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Fast", baseURL: URL(string: "https://fast.invalid")!),
                                       seriesCount: 10, latency: .milliseconds(10))
        let slow = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Slow", baseURL: URL(string: "https://slow.invalid:8080")!),
                                       seriesCount: 10, latency: .seconds(30))
        for await _ in HomeLoader.each([HomeSource(server: fast), HomeSource(server: slow)],
                                       limit: 5, timeout: .milliseconds(400), log: log) {}
        let servers = log.events.filter { $0.step == .server }
        XCTAssertEqual(Set(servers.compactMap(\.server)), ["Fast", "Slow"])
        let slowEvent = servers.first { $0.server == "Slow" }
        XCTAssertTrue(slowEvent?.failed ?? false)
        XCTAssertTrue(slowEvent?.outcome.hasPrefix("slow.invalid:8080: ") ?? false, slowEvent?.outcome ?? "")
        XCTAssertGreaterThanOrEqual(slowEvent?.seconds ?? 0, 0.39)
        let fastEvent = servers.first { $0.server == "Fast" }
        XCTAssertFalse(fastEvent?.failed ?? true)
        XCTAssertTrue(fastEvent?.outcome.contains("rows") ?? false, fastEvent?.outcome ?? "")
    }

    func testARecheckIsLoggedAsOne() async {
        let log = HomeLoadLog()
        let server = OneFeedFails(failing: .newlyAdded)
        _ = await HomeLoader.check(HomeSource(server: server), limit: 5, timeout: .seconds(5), log: log)
        XCTAssertEqual(log.events.filter { $0.step == .recheck }.count, 1)
    }

    func testWithoutALogNothingIsRecorded() async {
        let before = HomeLoadLog.shared.events.count
        _ = await HomeLoader.load(HomeSource(server: OneFeedFails(failing: .newlyAdded)), limit: 5)
        XCTAssertEqual(HomeLoadLog.shared.events.count, before)
    }
}

/// Answers like a small demo library, except one feed fails as if the
/// request timed out.
private struct OneFeedFails: MangaServer {
    let failing: HomeFeed
    let inner = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Lantern", baseURL: URL(string: "https://lantern.invalid")!),
                                    seriesCount: 30, latency: .zero)
    var config: ServerConfig { inner.config }
    func validate() async throws -> String { try await inner.validate() }
    func categories() async throws -> [MangaCategory] { try await inner.categories() }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await inner.series(in: category, page: page, pageSize: pageSize)
    }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        if feed == failing { throw URLError(.timedOut) }
        return try await inner.feed(feed, limit: limit)
    }
    func search(_ query: String) async throws -> [SeriesSummary] { try await inner.search(query) }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { try await inner.seriesDetail(seriesID) }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] { try await inner.pages(for: chapter) }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
}
