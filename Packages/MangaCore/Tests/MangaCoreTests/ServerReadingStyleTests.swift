import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// The direction a series starts in comes from what its server says
/// about the series, never from the language of its text.
final class ServerReadingStyleTests: XCTestCase {
    let serverID = UUID()

    func series(_ id: String, style: LibraryReadingStyle?, server: UUID? = nil,
                library: String = "lib") -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: server ?? serverID, seriesID: id), title: "Series \(id)",
                              coverURL: nil, libraryID: library)
        s.serverReadingStyle = style
        return s
    }

    func testKomgaValues() {
        XCTAssertEqual(ServerReadingStyle.komga("RIGHT_TO_LEFT"), .rightToLeft)
        XCTAssertEqual(ServerReadingStyle.komga("LEFT_TO_RIGHT"), .leftToRight)
        XCTAssertEqual(ServerReadingStyle.komga("VERTICAL"), .vertical)
        XCTAssertEqual(ServerReadingStyle.komga("WEBTOON"), .vertical)
        XCTAssertNil(ServerReadingStyle.komga(""))
        XCTAssertNil(ServerReadingStyle.komga(nil))
    }

    func testStumpLibraryDefaults() {
        XCTAssertEqual(ServerReadingStyle.stump(direction: "RTL", mode: "PAGED"), .rightToLeft)
        XCTAssertNil(ServerReadingStyle.stump(direction: "LTR", mode: "PAGED"), "what every library starts with")
        XCTAssertEqual(ServerReadingStyle.stump(direction: "LTR", mode: "CONTINUOUS_VERTICAL"), .vertical)
    }

    func testKavitaLibraryTypes() {
        XCTAssertNil(ServerReadingStyle.kavita(libraryType: 0), "Manga says nothing: right to left as before")
        XCTAssertEqual(ServerReadingStyle.kavita(libraryType: 1), .leftToRight, "Comic")
        XCTAssertEqual(ServerReadingStyle.kavita(libraryType: 5), .leftToRight, "ComicVine")
        XCTAssertNil(ServerReadingStyle.kavita(libraryType: 2), "books go by their format")
        XCTAssertNil(ServerReadingStyle.kavita(libraryType: nil))
    }

    func testServerStyleSetsTheStartingDirection() {
        let state = AppState.initial()
        let p = state.activeProfile!.id
        XCTAssertEqual(state.readerSettings(for: series("1", style: .leftToRight), profile: p).direction, .leftToRight)
        XCTAssertEqual(state.readerSettings(for: series("2", style: .rightToLeft), profile: p).direction, .rightToLeft)
        XCTAssertEqual(state.readerSettings(for: series("3", style: .vertical), profile: p).mode, .webtoon)
        let silent = state.readerSettings(for: series("4", style: nil), profile: p)
        XCTAssertEqual(silent.direction, .rightToLeft,
                       "a server that says nothing (Suwayomi, OPDS, folders) starts right to left")
        XCTAssertEqual(silent.mode, ReaderSettings.default.mode)
    }

    func testFreeLibraryReadsLeftToRight() {
        let state = AppState.initial()
        let p = state.activeProfile!.id
        let free = series("pd-1", style: nil, server: FreeLibrary.serverID)
        XCTAssertEqual(state.readerSettings(for: free, profile: p).direction, .leftToRight)
    }

    func testPersonsChoicesWin() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        let comic = series("1", style: .leftToRight, library: "comics")

        // The library's own Reading Style wins over the server.
        state.updateBrowse(profile: p) {
            $0.setOptions(LibraryOptions(readingStyle: .rightToLeft), for: LibraryKey(serverID: serverID, categoryID: "comics"))
        }
        XCTAssertEqual(state.readerSettings(for: comic, profile: p).direction, .rightToLeft)
        state.updateBrowse(profile: p) {
            $0.setOptions(LibraryOptions(), for: LibraryKey(serverID: serverID, categoryID: "comics"))
        }

        // A series' own direction wins, and Reset to Default goes back to the server's.
        let own = state.readerSettings(for: comic, profile: p).with(\.direction, .rightToLeft)
        state.recordReaderSettingsChange(from: state.readerSettings(for: comic, profile: p), to: own,
                                         for: comic, profile: p)
        XCTAssertEqual(state.readerSettings(for: comic, profile: p).direction, .rightToLeft)
        XCTAssertEqual(state.defaultReaderSettings(for: comic, profile: p).direction, .leftToRight)
    }

    func testChangedDefaultsAreKept() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        state.setDefaultReaderSettings(ReaderSettings(mode: .webtoon, direction: .leftToRight), profile: p)
        let manga = series("1", style: .rightToLeft)
        XCTAssertEqual(state.readerSettings(for: manga, profile: p).direction, .leftToRight,
                       "a direction the person picked in Default Reader Settings is kept")
        let paged = series("2", style: .vertical)
        XCTAssertEqual(state.readerSettings(for: paged, profile: p).mode, .webtoon)

        state.setDefaultReaderSettings(ReaderSettings(mode: .paged, direction: .rightToLeft).with(\.layout, .single),
                                       profile: p)
        XCTAssertEqual(state.readerSettings(for: series("3", style: .leftToRight), profile: p).layout, .single,
                       "only the direction changes")
    }

    func testSavedSummaryKeepsTheStyle() throws {
        let saved = series("1", style: .leftToRight)
        let decoded = try JSONDecoder().decode(SeriesSummary.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(decoded.serverReadingStyle, .leftToRight)
        let old = try JSONDecoder().decode(SeriesSummary.self, from: JSONEncoder().encode(series("2", style: nil)))
        XCTAssertNil(old.serverReadingStyle)
    }

    // MARK: Clients

    func testKomgaSeriesCarryTheirDirection() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/v1/series/list", body: loadFixture("komga-series-list"))
        let config = ServerConfig(kind: .komga, name: "Komga", baseURL: URL(string: "http://komga.local:25600")!)
        let client = KomgaClient(config: config, apiKey: "KEY", username: nil, password: nil,
                                 categoryScope: nil, transport: mock)
        let page = try await client.series(in: MangaCategory(id: "0SB719FAHCE3H", name: "Manga"), page: 1, pageSize: 20)
        XCTAssertEqual(page.items.map(\.serverReadingStyle), [.rightToLeft, nil])
    }

    func testKavitaComicLibrarySeriesReadLeftToRight() async throws {
        let mock = MockTransport()
        mock.on("GET", "api/Library/libraries", body: #"[{"id":1,"name":"Manga","type":0},{"id":2,"name":"Comics","type":1}]"#)
        mock.on("POST", "api/Series/v2", body: #"[{"id":5,"name":"Harbor Lights","pages":20,"pagesRead":0,"libraryId":2}]"#)
        let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
        let client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        let comics = try await client.series(in: MangaCategory(id: "2", name: "Comics"), page: 1, pageSize: 20)
        XCTAssertEqual(comics.items.first?.serverReadingStyle, .leftToRight)

        // Listed once per client, not per page.
        _ = try await client.series(in: MangaCategory(id: "2", name: "Comics"), page: 2, pageSize: 20)
        XCTAssertEqual(mock.requests.filter { $0.url?.path == "/api/Library/libraries" }.count, 1)
    }

    func testKavitaWithoutLibraryTypesStaysUnknown() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Series/v2", body: #"[{"id":5,"name":"Harbor Lights","pages":20,"pagesRead":0,"libraryId":2}]"#)
        let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
        let client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        let page = try await client.series(in: MangaCategory(id: "2", name: "Comics"), page: 1, pageSize: 20)
        XCTAssertEqual(page.items.count, 1, "a failed library list doesn't fail the page")
        XCTAssertNil(page.items.first?.serverReadingStyle)
        _ = try await client.series(in: MangaCategory(id: "2", name: "Comics"), page: 2, pageSize: 20)
        XCTAssertEqual(mock.requests.filter { $0.url?.path == "/api/Library/libraries" }.count, 1,
                       "a failed library list isn't retried by every listing")
    }

    func testKavitaLooksUpASavedSeries() async throws {
        let mock = MockTransport()
        mock.on("GET", "api/Library/libraries", body: #"[{"id":1,"name":"Manga","type":0},{"id":2,"name":"Comics","type":1}]"#)
        let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
        let client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        let saved = series("5", style: nil, server: config.id, library: "2")
        let style = await client.readingStyle(for: saved)
        XCTAssertEqual(style, .leftToRight)
        let manga = await client.readingStyle(for: series("6", style: nil, server: config.id, library: "1"))
        XCTAssertNil(manga)
        let filtered = await ContentFilteredServer(base: client, filter: ContentFilter()).readingStyle(for: saved)
        XCTAssertEqual(filtered, .leftToRight, "the content filter passes it through")
        XCTAssertEqual(mock.requests.filter { $0.url?.path == "/api/Library/libraries" }.count, 1)
    }

    /// Giving up on a slow server isn't an answer: the next series asks again.
    func testKavitaAsksAgainAfterACancelledLookUp() async {
        final class SlowOnce: HTTPTransport, @unchecked Sendable {
            let inner: MockTransport
            private let lock = NSLock()
            private var asked = false
            init(_ inner: MockTransport) { self.inner = inner }
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                let first = lock.withLock { () -> Bool in defer { asked = true }; return !asked }
                if first { try await Task.sleep(for: .seconds(60)) }
                return try await inner.send(request)
            }
        }
        let mock = MockTransport()
        mock.on("GET", "api/Library/libraries", body: #"[{"id":2,"name":"Comics","type":1}]"#)
        let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
        let client = KavitaClient(config: config, apiKey: "KEY", transport: SlowOnce(mock))
        let saved = series("5", style: nil, server: config.id, library: "2")
        let gaveUp = Task { await client.readingStyle(for: saved) }
        gaveUp.cancel()
        _ = await gaveUp.value
        let style = await client.readingStyle(for: saved)
        XCTAssertEqual(style, .leftToRight)
    }

    func testOtherServersKeepTheSummarysStyle() async {
        let free = FreeLibraryClient()
        let style = await free.readingStyle(for: series("1", style: .vertical))
        XCTAssertEqual(style, .vertical)
    }
}
