import XCTest
@testable import MangaCore

/// Collection > Stats, What You Read (TESTING_GUIDE FAV-14).
final class ReadingSplitsTests: XCTestCase {
    private let shelf = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
    private let attic = ServerConfig(kind: .kavita, name: "Attic", baseURL: URL(string: "http://attic.example")!)
    private var state = AppState.initial()
    private var me: UUID { state.activeProfile!.id }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        state = AppState.initial()
        state.servers += [shelf, attic]
    }

    private func series(_ id: String, on server: ServerConfig? = nil, format: ContentFormat? = nil,
                        authors: [String]? = nil, unread: Int? = nil, chapters: Int? = nil) -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: (server ?? shelf).id, seriesID: id), title: "Series \(id)",
                              coverURL: nil, unreadCount: unread, chapterCount: chapters)
        s.format = format
        s.authors = authors
        return s
    }

    private func read(_ s: SeriesSummary, minutes: Double, daysAgo: Double = 0) {
        let at = now.addingTimeInterval(-daysAgo * 86_400)
        state.recordProgress(s.ref, chapterID: "c1", page: 2, completed: false, profile: me, now: at, series: s)
        state.recordReading(ReadingDay(seconds: minutes * 60, pages: 10, chapters: 0), series: s.ref, profile: me, at: at)
    }

    func testSplitsByFormatServerAndAuthor() {
        read(series("1", authors: ["Ito", "Mori"]), minutes: 30)
        read(series("2", on: attic, format: .epub, authors: ["Mori"]), minutes: 20)
        read(series("3", format: .pdf), minutes: 5)
        let splits = state.readingSplits(profile: me, gates: [:])
        XCTAssertEqual(splits.formats.map(\.name), ["Manga and Comics", "EPUB", "PDF"])
        XCTAssertEqual(splits.formats.map(\.seconds), [1800, 1200, 300])
        XCTAssertEqual(splits.servers.map(\.name), ["Shelf", "Attic"])
        XCTAssertEqual(splits.servers.map(\.seconds), [2100, 1200])
        XCTAssertEqual(splits.authors.map(\.name), ["Mori", "Ito"], "a series counts in full toward each author")
        XCTAssertEqual(splits.authors.map(\.seconds), [3000, 1800])
    }

    /// The language a series page gave, kept only for series read; a
    /// series with no language counts in no bar.
    func testSplitsByLanguage() {
        let ja = series("1"), ko = series("2"), unknown = series("3"), unread = series("4")
        XCTAssertFalse(state.noteLanguage("ja", for: unread.ref), "kept for a series nobody read")
        read(ja, minutes: 30)
        read(ko, minutes: 20)
        read(unknown, minutes: 5)
        XCTAssertTrue(state.noteLanguage("ja", for: ja.ref))
        XCTAssertFalse(state.noteLanguage("ja", for: ja.ref), "no change, no save")
        state.noteLanguage("ko-KR", for: ko.ref)
        state.noteLanguage(" ", for: unknown.ref)
        let splits = state.readingSplits(profile: me, gates: [:])
        XCTAssertEqual(splits.languages.map(\.name), ["Japanese", "Korean"])
        XCTAssertEqual(splits.languages.map(\.seconds), [1800, 1200])
        let saved = try! JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(saved.seriesLanguages, state.seriesLanguages)
        state.removeServer(shelf.id)
        XCTAssertNil(state.seriesLanguages, "a removed server's languages go with it")
    }

    /// Kavita libraries and Suwayomi categories by name; a library whose
    /// name isn't loaded counts in no bar, and with more than one server
    /// each bar names its server.
    func testSplitsByLibrary() {
        var manga = series("1"), both = series("2"), unnamed = series("3"), elsewhere = series("4", on: attic)
        manga.libraryID = "1"
        both.categoryIDs = ["1", "2"]
        unnamed.libraryID = "9"
        elsewhere.libraryID = "1"
        read(manga, minutes: 30)
        read(both, minutes: 20)
        read(unnamed, minutes: 5)
        let names = ["1": "Manga", "2": "Comics"]
        let one = state.readingSplits(profile: me, gates: [:]) { $0 == self.shelf.id ? names[$1] : nil }
        XCTAssertEqual(one.libraries.map(\.name), ["Manga", "Comics"])
        XCTAssertEqual(one.libraries.map(\.seconds), [3000, 1200])
        read(elsewhere, minutes: 10)
        let two = state.readingSplits(profile: me, gates: [:]) { _, id in names[id] }
        XCTAssertEqual(two.libraries.map(\.name), ["Manga · Shelf", "Comics · Shelf", "Manga · Attic"])
    }

    /// This week so far against the same days of last week, biggest change
    /// first; a change under a minute isn't listed.
    func testWeekOverWeek() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2 // Monday; `now` is a Friday
        let up = series("1"), down = series("2"), new = series("3"), flat = series("4")
        read(up, minutes: 30)
        read(up, minutes: 10, daysAgo: 7)
        read(down, minutes: 20, daysAgo: 8)
        read(new, minutes: 5, daysAgo: 1)
        read(flat, minutes: 10)
        read(flat, minutes: 10, daysAgo: 7)
        read(down, minutes: 40, daysAgo: 6) // last Saturday: after "so far", not counted
        let changes = state.weekOverWeek(profile: me, gates: [:], now: now, calendar: calendar)
        XCTAssertEqual(changes.map(\.series.ref.seriesID), ["1", "2", "3"])
        XCTAssertEqual(changes.map(\.change), [1200, -1200, 300])
        XCTAssertEqual(state.weekOverWeek(profile: me, gates: [:], now: now, limit: 1, calendar: calendar).count, 1)
    }

    /// A sitting that scrolled the vertical reader was vertical; books,
    /// and sittings from before metres were kept, are in neither bar.
    func testSplitsPagedAndVertical() {
        let manga = series("1"), webtoon = series("2"), book = series("3", format: .epub)
        read(manga, minutes: 30)
        read(webtoon, minutes: 5)
        state.recordReading(ReadingDay(seconds: 20 * 60, pages: 40, chapters: 1), series: webtoon.ref, profile: me,
                            at: now.addingTimeInterval(3 * 3600), metres: 12)
        read(book, minutes: 50)
        // Before metres were kept: in neither bar.
        let before = ReadingActivity.date(fromDayKey: "2026-12-10")!.addingTimeInterval(12 * 3600)
        state.recordReading(ReadingDay(seconds: 600, pages: 10, chapters: 0), series: manga.ref, profile: me, at: before)
        let splits = state.readingSplits(profile: me, gates: [:])
        XCTAssertEqual(splits.modes.map(\.name), ["Paged", "Vertical"])
        XCTAssertEqual(splits.modes.map(\.seconds), [2100, 1200])
    }

    func testAHiddenServersReadingIsInNoSplit() {
        read(series("1"), minutes: 30)
        read(series("2", on: attic), minutes: 20)
        state.servers.removeAll { $0.id == attic.id }
        let splits = state.readingSplits(profile: me, gates: [:])
        XCTAssertEqual(splits.servers.map(\.name), ["Shelf"])
        XCTAssertEqual(splits.formats.map(\.seconds), [1800])
    }

    func testReadingPausedAndFinished() {
        read(series("reading"), minutes: 5, daysAgo: 89)
        read(series("paused"), minutes: 5, daysAgo: 91)
        read(series("done", unread: 0, chapters: 10), minutes: 5, daysAgo: 200)
        let states = state.seriesStates(profile: me, gates: [:], now: now)
        XCTAssertEqual(states, SeriesStates(reading: 1, paused: 1, finished: 1))
        XCTAssertEqual(states.total, 3)
        read(series("reading2"), minutes: 5, daysAgo: 1)
        let lists = state.seriesByState(profile: me, gates: [:], now: now)
        XCTAssertEqual(lists[.reading]?.map(\.series.ref.seriesID), ["reading2", "reading"], "last read first")
        XCTAssertEqual(lists[.finished]?.map(\.series.ref.seriesID), ["done"])
    }

    /// The poster's share, or the profile's own chapters when the saved
    /// listing is behind them; none without a chapter count.
    func testReadFraction() {
        func fraction(_ s: SeriesSummary, read: Int) -> Double? {
            HistoryEntry(series: s, readAt: now, chaptersRead: read).readFraction
        }
        XCTAssertEqual(fraction(series("1", unread: 4, chapters: 10), read: 2), 0.6)
        XCTAssertEqual(fraction(series("2", unread: 10, chapters: 10), read: 3), 0.3)
        XCTAssertEqual(fraction(series("3", chapters: 4), read: 1), 0.25)
        XCTAssertNil(fraction(series("4"), read: 3))
        var volumes = series("5", chapters: 2)
        volumes.countUnit = .volume
        XCTAssertNil(fraction(volumes, read: 9), "chapters read aren't volumes")
    }
}
