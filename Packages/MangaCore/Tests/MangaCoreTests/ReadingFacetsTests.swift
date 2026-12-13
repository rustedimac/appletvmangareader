import XCTest
@testable import MangaCore

/// The reading log by genre and tag (Collection > Stats): which series'
/// genres are kept, how the tally adds up, and that it is built only from
/// series the profile may see by name.
final class ReadingFacetsTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)

    private func series(_ id: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil)
    }

    /// Series 1 (30 min), 2 (50 min) and 3 (10 min), all read on Dec 5.
    private func stateWithReading() -> (AppState, UUID) {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.servers.append(server)
        for (id, minutes) in [("1", 30.0), ("2", 50.0), ("3", 10.0)] {
            let s = series(id)
            state.recordProgress(s.ref, chapterID: "c1", page: 2, completed: false, profile: me,
                                 now: date(5, 9), series: s)
            state.recordReading(ReadingDay(seconds: minutes * 60, pages: 5), series: s.ref, profile: me,
                                at: date(5, 9 + Int(id)!), calendar: calendar)
        }
        state.noteFacets(["Fantasy", "Time Travel", "Seinen"], for: series("1").ref)
        state.noteFacets(["Time Travel", "ファンタジー", "Horror"], for: series("2").ref)
        state.noteFacets(["Romance"], for: series("3").ref)
        return (state, me)
    }

    func testOnlySeriesThatWereReadAreKept() {
        var (state, _) = stateWithReading()
        XCTAssertFalse(state.noteFacets(["Fantasy"], for: series("9").ref), "never read: nothing kept")
        XCTAssertNil(state.seriesFacets?[series("9").ref.storageKey])
        XCTAssertFalse(state.noteFacets(["Romance"], for: series("3").ref), "unchanged")
        XCTAssertTrue(state.noteFacets(["Romance", "Drama"], for: series("3").ref))
        XCTAssertEqual(state.seriesFacets?[series("3").ref.storageKey], ["Romance", "Drama"])
        XCTAssertTrue(state.noteFacets([], for: series("3").ref), "the server lists none now")
        XCTAssertNil(state.seriesFacets?[series("3").ref.storageKey])
    }

    func testNamesAreListedOnceAndCapped() {
        var (state, _) = stateWithReading()
        let many = ["Slow Life", "Fantasy", "fantasy", " "] + (0..<40).map { "Tag \($0)" }
        state.noteFacets(many, for: series("1").ref)
        let kept = state.seriesFacets?[series("1").ref.storageKey] ?? []
        XCTAssertEqual(kept.count, AppState.facetLimit)
        XCTAssertEqual(Array(kept.prefix(3)), ["Fantasy", "Slow Life", "Tag 0"], "genres first, each name once")
    }

    func testTallyIsMostTimeFirstWithAliasesTogether() {
        let (state, me) = stateWithReading()
        let tally = state.readingFacets(profile: me, gates: [:], calendar: calendar)
        // Fantasy: series 1 and 2 (the Japanese name is the same genre).
        XCTAssertEqual(tally.genres.map(\.name), ["Fantasy", "Horror", "Seinen", "Romance"])
        XCTAssertEqual(tally.genres.map { Int($0.reading.seconds / 60) }, [80, 50, 30, 10])
        XCTAssertEqual(tally.genres.map(\.series), [2, 1, 1, 1])
        XCTAssertEqual(tally.genres.map(\.kind), [.genre, .genre, .demographic, .genre])
        XCTAssertEqual(tally.tags.map(\.name), ["Time Travel"])
        XCTAssertEqual(tally.tags.first?.reading.seconds, 80 * 60)
        XCTAssertEqual(tally.tags.first?.reading.pages, 10)
    }

    func testTallyFollowsTheDayRange() {
        var (state, me) = stateWithReading()
        state.recordReading(ReadingDay(seconds: 6_000, pages: 5), series: series("3").ref, profile: me,
                            at: date(1, 9), calendar: calendar)
        let day = state.readingFacets(profile: me, gates: [:], from: date(5, 0), through: date(5, 23), calendar: calendar)
        XCTAssertEqual(day.genres.last?.name, "Romance")
        let all = state.readingFacets(profile: me, gates: [:], calendar: calendar)
        XCTAssertEqual(all.genres.first?.name, "Romance", "110 minutes over every day")
        let none = state.readingFacets(profile: me, gates: [:], from: date(2, 0), through: date(3, 23), calendar: calendar)
        XCTAssertTrue(none.isEmpty)
    }

    /// The rule Stats must never break: a hidden or blurred series adds to
    /// no genre or tag, so the tally can't hint at one.
    func testHiddenAndBlurredSeriesAddToNothing() {
        var (state, me) = stateWithReading()
        state.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Romance"])))
        XCTAssertTrue(state.readingFacets(profile: me, gates: [:], calendar: calendar).isEmpty,
                      "fails closed until the server's list of hidden series loads")
        let gates = [server.id: SeriesGate(hidden: ["2"], blurred: ["3"])]
        let tally = state.readingFacets(profile: me, gates: gates, calendar: calendar)
        XCTAssertEqual(tally.genres.map(\.name), ["Fantasy", "Seinen"])
        XCTAssertEqual(tally.genres.map { Int($0.reading.seconds / 60) }, [30, 30])
        XCTAssertEqual(tally.tags.map { Int($0.reading.seconds / 60) }, [30])
    }

    func testRemovingAServerForgetsItsSeries() {
        var (state, _) = stateWithReading()
        XCTAssertEqual(state.seriesFacets?.count, 3)
        state.removeServer(server.id)
        XCTAssertNil(state.seriesFacets)
    }

    func testSavedAndReadBack() throws {
        let (state, _) = stateWithReading()
        let back = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(back.seriesFacets, state.seriesFacets)
        let empty = try JSONEncoder().encode(AppState.initial())
        XCTAssertFalse(String(decoding: empty, as: UTF8.self).contains("seriesFacets"), "not written while empty")
    }
}
