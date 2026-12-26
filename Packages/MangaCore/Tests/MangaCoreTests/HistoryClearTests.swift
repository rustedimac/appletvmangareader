import XCTest
@testable import MangaCore

/// Settings > Clear History & Stats with choices: a range, the History
/// list, the reading log.
final class HistoryClearTests: XCTestCase {
    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
    private var state = AppState.initial()
    private var me: UUID { state.activeProfile!.id }
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    override func setUp() {
        state = AppState.initial()
        state.servers.append(server)
    }

    /// 2026-12-`day` at `hour`:`minute` UTC.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func series(_ id: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil)
    }

    /// Reads `id` for ten minutes ending at `at`: progress and a sitting.
    private func read(_ id: String, at: Date) {
        let s = series(id)
        state.recordProgress(s.ref, chapterID: "c1", page: 2, completed: false, profile: me, now: at, series: s)
        state.recordReading(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: s.ref, profile: me,
                            at: at, calendar: calendar)
    }

    private var history: [String] { state.history(profile: me, gates: [:], calendar: calendar).map(\.series.ref.seriesID) }
    private var activity: ReadingActivity { state.profileData[me.uuidString]!.activity! }
    private func clear(_ choices: ClearChoices, at now: Date) {
        state.clearHistoryAndStats(profile: me, choices: choices, now: now, calendar: calendar)
    }

    func testOpensWithOnlyHistoryOverAllTime() {
        let choices = ClearChoices()
        XCTAssertEqual(choices.range, .allTime)
        XCTAssertTrue(choices.history)
        XCTAssertFalse(choices.readingTime)
        XCTAssertFalse(choices.isEmpty)
        XCTAssertTrue(ClearChoices(history: false, readingTime: false).isEmpty)
    }

    func testSummaryNamesWhatIsLost() {
        XCTAssertEqual(ClearChoices().summary, "History list")
        XCTAssertEqual(ClearChoices(range: .lastSevenDays, history: true, readingTime: true).summary,
                       "History list and reading time from the last 7 days")
        XCTAssertEqual(ClearChoices(range: .lastHour, history: false, readingTime: true).summary,
                       "reading time from the last hour")
        XCTAssertEqual(ClearChoices(history: false, readingTime: false).summary, "")
    }

    func testRangesStartAtLocalMidnightAndCountToday() {
        let now = date(8, 15, 30)
        XCTAssertEqual(ClearRange.lastHour.start(now: now, calendar: calendar), date(8, 14, 30))
        XCTAssertEqual(ClearRange.today.start(now: now, calendar: calendar), date(8, 0))
        XCTAssertEqual(ClearRange.lastSevenDays.start(now: now, calendar: calendar), date(2, 0))
        XCTAssertEqual(ClearRange.lastThirtyDays.start(now: now, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 11, day: 9)))
        XCTAssertNil(ClearRange.allTime.start(now: now, calendar: calendar))
    }

    func testHistoryOnlyKeepsTheReadingLog() {
        read("1", at: date(5, 9))
        read("2", at: date(8, 9))
        clear(ClearChoices(), at: date(8, 15))
        XCTAssertEqual(history, [])
        XCTAssertEqual(activity.total, ReadingDay(seconds: 1_200, pages: 40, chapters: 2), "reading time wasn't picked")
        XCTAssertEqual(state.progress(series("1").ref, profile: me)?.page, 2, "progress untouched")
        read("1", at: date(8, 16))
        XCTAssertEqual(history, ["1"], "reading again brings it back")
    }

    func testHistoryOverARangeLeavesOlderRows() {
        read("1", at: date(1, 9))
        read("2", at: date(7, 9))
        read("3", at: date(8, 14, 45))
        clear(ClearChoices(range: .lastHour), at: date(8, 15))
        XCTAssertEqual(history, ["2", "1"])
        clear(ClearChoices(range: .lastSevenDays), at: date(8, 15))
        XCTAssertEqual(history, ["1"])
        read("3", at: date(8, 16))
        XCTAssertEqual(history, ["3", "1"], "read again after the clear")
    }

    func testReadingTimeOnlyKeepsHistory() {
        read("1", at: date(5, 9))
        clear(ClearChoices(history: false, readingTime: true), at: date(8, 15))
        XCTAssertEqual(history, ["1"])
        XCTAssertEqual(activity.total, .zero)
        XCTAssertEqual(activity.sessions, [:])
        XCTAssertEqual(activity.seriesKeys, [])
    }

    func testReadingTimeOverDaysDropsThoseDays() {
        read("1", at: date(1, 9))
        read("2", at: date(2, 9))
        read("3", at: date(8, 9))
        clear(ClearChoices(range: .lastSevenDays, history: false, readingTime: true), at: date(8, 15))
        XCTAssertEqual(activity.days.keys.sorted(), ["2026-12-01"], "the 2nd is the first of the seven days")
        XCTAssertEqual(activity.sessions.keys.sorted(), ["2026-12-01"])
        clear(ClearChoices(range: .today, history: false, readingTime: true), at: date(8, 15))
        XCTAssertEqual(activity.days.keys.sorted(), ["2026-12-01"])
    }

    func testLastHourTakesOnlyThatHoursSittingsOffTheDay() {
        read("1", at: date(8, 9))
        read("2", at: date(8, 14, 40))
        // Chapters finished in a book: on the day, in no sitting.
        state.recordReading(ReadingDay(chapters: 2), profile: me, at: date(8, 14, 50), calendar: calendar)
        clear(ClearChoices(range: .lastHour, history: false, readingTime: true), at: date(8, 15))
        XCTAssertEqual(activity.day("2026-12-08"), ReadingDay(seconds: 600, pages: 20, chapters: 3))
        XCTAssertEqual(activity.sessions(on: "2026-12-08").count, 1)
        XCTAssertEqual(activity.sessions(on: "2026-12-08").first.flatMap(activity.seriesKey(of:)), series("1").ref.storageKey)
    }

    /// A sitting under way when the hour began keeps its share from
    /// before it, and the day's totals stay the sum of what is left.
    func testLastHourKeepsTheEarlierPartOfALongSitting() {
        for minute in [50, 58] { read("1", at: date(8, 13, minute)) }
        for minute in [6, 14, 22] { read("1", at: date(8, 14, minute)) }
        XCTAssertEqual(activity.sessions(on: "2026-12-08").count, 1, "one sitting, 13:40 or so to 14:22")
        clear(ClearChoices(range: .lastHour, history: false, readingTime: true), at: date(8, 15))
        let left = activity.sessions(on: "2026-12-08")
        XCTAssertEqual(left.count, 1, "the part before 14:00 stays")
        XCTAssertEqual(left.first?.end, 13 * 60 + 59)
        let day = activity.day("2026-12-08")
        XCTAssertGreaterThan(day.seconds, 0)
        XCTAssertLessThan(day.seconds, 3000)
        XCTAssertEqual(day.seconds, left.first?.seconds ?? -1, accuracy: 0.001)
        XCTAssertEqual(day.pages, left.first?.pages)
        XCTAssertEqual(day.chapters, left.first?.chapters)
    }

    /// Spring-forward day in New York: a sitting that ended before the
    /// hour began stays (clock minutes aren't minutes since midnight).
    func testLastHourOnADaylightSavingDayKeepsEarlierReading() {
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let at = { (h: Int, m: Int) in
            self.calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: h, minute: m))!
        }
        read("1", at: at(10, 20))
        clear(ClearChoices(range: .lastHour, history: false, readingTime: true), at: at(11, 30))
        XCTAssertEqual(activity.day("2026-03-08"), ReadingDay(seconds: 600, pages: 20, chapters: 1))
    }

    func testLastHourAcrossMidnightReachesYesterday() {
        read("1", at: date(7, 23, 50))
        read("2", at: date(7, 20))
        clear(ClearChoices(range: .lastHour, history: false, readingTime: true), at: date(8, 0, 20))
        XCTAssertEqual(activity.day("2026-12-07"), ReadingDay(seconds: 600, pages: 20, chapters: 1))
    }

    func testNothingPickedChangesNothing() {
        read("1", at: date(5, 9))
        let before = state
        clear(ClearChoices(history: false, readingTime: false), at: date(8, 15))
        XCTAssertEqual(state, before)
    }
}
