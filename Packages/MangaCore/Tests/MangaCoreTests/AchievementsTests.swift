import XCTest
@testable import MangaCore

/// Collection > Stats > Achievements (TESTING_GUIDE FAV-27).
final class AchievementsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day))!
    }

    /// Firsts: each format and language once, on its first day in the log,
    /// and none from a series the profile can't see by name.
    func testFirstsAreTheFirstDayOfEachFormatAndLanguage() {
        var state = AppState.initial()
        let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
        state.servers.append(server)
        let me = state.activeProfile!.id
        func read(_ id: String, _ format: ContentFormat?, language: String? = nil, on day: Int, seconds: Double = 600) {
            var s = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil)
            s.format = format
            state.recordProgress(s.ref, chapterID: "c1", page: 2, completed: false, profile: me, now: date(day), series: s)
            state.recordReading(ReadingDay(seconds: seconds, pages: 5), series: s.ref, profile: me, at: date(day),
                                calendar: calendar)
            if let language { state.noteLanguage(language, for: s.ref) }
        }
        XCTAssertEqual(state.firsts(profile: me, gates: [:], calendar: calendar), [])
        read("1", nil, language: "ja", on: 2)
        read("2", .epub, on: 4)
        read("1", nil, language: "ja", on: 5)
        read("3", .pdf, on: 6)
        let all = state.firsts(profile: me, gates: [:], calendar: calendar)
        XCTAssertEqual(all.map(\.name), ["Japanese", "Manga and Comics", "EPUB", "PDF"])
        XCTAssertEqual(all.map(\.date), [date(2), date(2), date(4), date(6)])

        state.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
        let seen = state.firsts(profile: me, gates: [server.id: SeriesGate(hidden: ["2"])], calendar: calendar)
        XCTAssertEqual(seen.map(\.name), ["Japanese", "Manga and Comics", "PDF"], "a hidden book shows as a first")
    }

    /// Steps carry the day the running total first reached them; the
    /// streak is the longest run, broken by a day without reading.
    func testStepsAreDatedByTheDayTheTotalReachedThem() {
        var log = ReadingActivity(deviceID: "phone")
        for day in 1...8 {
            log.add(ReadingDay(seconds: 1800, pages: 150, chapters: 2), series: "a", at: date(day), calendar: calendar)
        }
        // Another device on day 3 adds to that day's total.
        log.days[ReadingActivity.dayKey(for: date(3), calendar: calendar), default: [:]]["tv"] =
            ReadingDay(seconds: 3600, pages: 0, chapters: 0)
        // Day 9 skipped, then one more day.
        log.add(ReadingDay(seconds: 1800, pages: 100, chapters: 1), series: "a", at: date(10), calendar: calendar)

        let all = log.achievements(seriesFinished: 2, calendar: calendar)
        XCTAssertEqual(all.map(\.achievement), Achievement.allCases)
        let time = all[0], chapters = all[1], pages = all[2], streak = all[3], finished = all[4]

        XCTAssertEqual(time.value, 5.5 * 3600)
        XCTAssertEqual(time.reached, [3600])
        // Half an hour a day: the first hour on day 2.
        XCTAssertEqual(time.reachedOn[3600], date(2))
        XCTAssertEqual(time.next, 10 * 3600)

        XCTAssertEqual(chapters.value, 17)
        XCTAssertEqual(chapters.reachedOn[10], date(5))
        XCTAssertEqual(pages.value, 1300)
        XCTAssertEqual(pages.reachedOn[1000], date(7))

        XCTAssertEqual(streak.value, 8)
        XCTAssertEqual(streak.reachedOn[7], date(7))
        XCTAssertEqual(streak.next, 30)

        XCTAssertEqual(finished.reached, [1])
        XCTAssertTrue(finished.reachedOn.isEmpty, "Read state has no dates")

        let empty = ReadingActivity(deviceID: "x").achievements(seriesFinished: 0, calendar: calendar)
        XCTAssertEqual(empty.map(\.reached.count), [0, 0, 0, 0, 0])
    }

    /// In Cairo 24 April 2026 starts at 01:00: the clock goes forward at midnight.
    func testAClockChangeAtMidnightKeepsTheStreak() {
        var cairo = Calendar(identifier: .gregorian)
        cairo.timeZone = TimeZone(identifier: "Africa/Cairo")!
        var log = ReadingActivity(deviceID: "tv")
        for day in 22...26 {
            log.add(ReadingDay(seconds: 60), at: cairo.date(from: DateComponents(year: 2026, month: 4, day: day, hour: 12))!,
                    calendar: cairo)
        }
        let streak = log.achievements(seriesFinished: 0, calendar: cairo).first { $0.achievement == .streak }
        XCTAssertEqual(streak?.value, 5)
    }
}
