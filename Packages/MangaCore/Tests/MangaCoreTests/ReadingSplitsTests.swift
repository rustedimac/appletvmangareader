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

    /// Status and decade from the series page, kept only for series read;
    /// a status or year that isn't one is left out.
    func testSplitsByStatusAndDecade() {
        let old = series("1"), newer = series("2"), odd = series("3")
        XCTAssertFalse(state.noteRelease(status: "Ongoing", year: 1998, for: old.ref), "kept for a series nobody read")
        read(old, minutes: 30)
        read(newer, minutes: 20)
        read(odd, minutes: 5)
        XCTAssertTrue(state.noteRelease(status: "Ended", year: 1998, for: old.ref))
        XCTAssertFalse(state.noteRelease(status: "Completed", year: 1998, for: old.ref), "no change, no save")
        state.noteRelease(status: "Ongoing", year: 2010, for: newer.ref)
        XCTAssertFalse(state.noteRelease(status: "Public Domain", year: 0, for: odd.ref))
        let splits = state.readingSplits(profile: me, gates: [:])
        XCTAssertEqual(splits.statuses.map(\.name), ["Completed", "Ongoing"])
        XCTAssertEqual(splits.decades.map(\.name), ["1990s", "2010s"])
        XCTAssertEqual(splits.decades.map(\.seconds), [1800, 1200])
        let saved = try! JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(saved.seriesReleases, state.seriesReleases)
        state.removeServer(shelf.id)
        XCTAssertNil(state.seriesReleases, "a removed server's releases go with it")
    }

    /// Stats > Words: pages per day in series in Japanese only, from the
    /// first such day when the range has no start.
    func testJapanesePagesPerDay() {
        let ja = series("1"), ko = series("2"), unknown = series("3")
        read(ko, minutes: 5, daysAgo: 4)
        read(ja, minutes: 5, daysAgo: 2)
        read(ja, minutes: 5)
        read(ja, minutes: 5)
        read(ko, minutes: 5)
        read(unknown, minutes: 5)
        state.noteLanguage("ja-JP", for: ja.ref)
        state.noteLanguage("ko", for: ko.ref)
        let all = state.japanesePages(profile: me, gates: [:], from: nil, through: now)
        XCTAssertEqual(all.days.map(\.count), [10, 0, 20])
        XCTAssertEqual(all.words, 30)
        XCTAssertEqual(state.japanesePages(profile: me, gates: [:], from: now, through: now).words, 20)
        XCTAssertTrue(AppState.initial().japanesePages(profile: me, gates: [:], from: nil, through: now).isEmpty)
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

    /// Finished series out of each library's count, the largest part first;
    /// nothing for a library without a name, a count or a finished series.
    func testFinishedByLibrary() {
        func done(_ id: String, in categories: [String], on server: ServerConfig? = nil) {
            var s = series(id, on: server, unread: 0, chapters: 10)
            s.categoryIDs = categories
            read(s, minutes: 5)
        }
        done("1", in: ["manga"])
        done("2", in: ["manga", "short", "unnamed", "uncounted"])
        var open = series("3", unread: 4, chapters: 10)
        open.categoryIDs = ["reading"]
        read(open, minutes: 5)
        let names = ["manga": "Manga", "short": "Short", "uncounted": "Uncounted", "reading": "Reading"]
        let counts = ["manga": 40, "short": 4, "unnamed": 5, "reading": 6]
        func bars() -> [PatternBar] {
            state.finishedByLibrary(profile: me, gates: [:], now: now, libraryName: { names[$1] }, seriesCount: { counts[$1] })
        }
        XCTAssertEqual(bars().map(\.name), ["Short", "Manga"])
        XCTAssertEqual(bars().map(\.seconds), [1, 2])
        XCTAssertEqual(bars().map(\.total), [4, 40])
        // Two servers' libraries stay apart; an old count never reads "5 of 4".
        for n in 4...8 { done("\(n)", in: ["short"], on: attic) }
        XCTAssertEqual(bars().map(\.name), ["Short · Attic", "Short · Shelf", "Manga · Shelf"])
        XCTAssertEqual(bars().first?.total, 5)
    }

    /// Chapters left over the Reading list, and the paces.
    func testBacklogPace() {
        let calendar = Calendar.current
        func log(weeksAgo: Int, chapters: Int) {
            let at = calendar.date(byAdding: .day, value: -weeksAgo * 7, to: now)!
            state.recordReading(ReadingDay(seconds: 60, pages: 1, chapters: chapters), profile: me, at: at)
        }
        func entry(_ s: SeriesSummary, read: Int) -> HistoryEntry { HistoryEntry(series: s, readAt: now, chaptersRead: read) }
        let entries = [entry(series("1", unread: 80, chapters: 100), read: 20), entry(series("2", chapters: 10), read: 6)]
        func line(_ entries: [HistoryEntry]) -> String? { state.backlogLine(entries, profile: me, now: now) }

        log(weeksAgo: 3, chapters: 7)
        XCTAssertNil(line(entries), "three weeks are too few")
        log(weeksAgo: 4, chapters: 21)
        XCTAssertEqual(line(entries), "84 chapters left. At your usual pace that's about 3 months.")
        for week in 9...12 { log(weeksAgo: week, chapters: 28) }
        // 140 chapters over 12 weeks: 28 a week at best, and four weeks
        // with none, which have no end to name.
        XCTAssertEqual(line(entries), "84 chapters left. At your usual pace that's about 8 weeks, "
            + "3 weeks at your fastest.")
        XCTAssertEqual(BacklogPace(usual: 14, fastest: 28, slowest: 7).text(left: 84, isAtLeast: false),
                       "84 chapters left. At your usual pace that's about 6 weeks: 3 weeks at your fastest, "
                       + "3 months at your slowest.")
        XCTAssertEqual(line(entries + [entry(series("3"), read: 1)])?.hasPrefix("At least 84 chapters left."), true)
        XCTAssertNil(line([entry(series("4", chapters: 5), read: 5)]), "nothing left")
        XCTAssertEqual(entry(series("5", unread: 9, chapters: 10), read: 4).chaptersLeft, 6, "the saved count is behind")
    }

    func testBacklogDurations() {
        XCTAssertEqual([0.2, 5.1, 9, 60, 110, 400].map(BacklogPace.duration),
                       ["1 week", "6 weeks", "2 months", "14 months", "2 years", "8 years"])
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
