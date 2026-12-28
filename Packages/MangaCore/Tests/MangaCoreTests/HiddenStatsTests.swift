import XCTest
@testable import MangaCore

/// Collection > Stats, Hidden Stats (TESTING_GUIDE FAV-16).
final class HiddenStatsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func testMilestonesUnlockAndUncountedSeriesStayOut() {
        var log = ReadingActivity(deviceID: "tv")
        // Each is logged at its end. Night: 3 h from 1 and 2 h from 1.
        // Early: 1 h from 6. Day: 21 chapters.
        log.add(ReadingDay(seconds: 3 * 3600, pages: 10, chapters: 1), series: "a", at: date(7, 4), calendar: calendar)
        log.add(ReadingDay(seconds: 2 * 3600, pages: 10, chapters: 1), series: "a", at: date(8, 3), calendar: calendar)
        log.add(ReadingDay(seconds: 3600, pages: 10, chapters: 1), series: "b", at: date(9, 7), calendar: calendar)
        log.add(ReadingDay(seconds: 600, pages: 10, chapters: 21), series: "b", at: date(10, 13), calendar: calendar)
        // A series that doesn't count: longer and later than everything.
        log.add(ReadingDay(seconds: 9 * 3600, pages: 10, chapters: 40), series: "hidden", at: date(11, 5), calendar: calendar)

        let all = log.hiddenStats { $0 != "hidden" }
        XCTAssertEqual(all.map(\.stat), HiddenStat.allCases)
        XCTAssertEqual(all.map(\.value), [5 * 3600, 3600, 3 * 3600, 21, 0, 0, 1, 0, 0, 0] as [Double])
        XCTAssertEqual(all.map(\.isUnlocked), [true, false, true, true, false, false, false, false, false, false])

        XCTAssertEqual(ReadingActivity(deviceID: "tv").hiddenStats { _ in true }.map(\.isUnlocked),
                       HiddenStat.allCases.map { _ in false })
    }

    /// Kanji Hunter: 100 different kanji in the Word List's words; one
    /// seen twice, kana and phrases add nothing.
    func testKanjiHunterCountsDifferentKanjiInSavedWords() {
        func word(_ text: String) -> WordListEntry {
            .word(entryID: nil, text: text, reading: nil, meanings: [], meaningLanguage: "eng")
        }
        XCTAssertEqual(WordList(entries: [word("食べる"), word("食事"), word("ねこ"), .phrase(text: "犬がいる")]).kanjiSaved, 2)
        let hunter = { (kanji: Int) in
            ReadingActivity(deviceID: "phone").hiddenStats(kanji: kanji) { _ in true }.first { $0.stat == .kanjiHunter }!
        }
        XCTAssertFalse(hunter(99).isUnlocked)
        XCTAssertTrue(hunter(100).isUnlocked)
        XCTAssertEqual(hunter(124).value, 124)
    }

    /// Comeback: the longest break between two reading days, 60 at least. A
    /// day with only a series that can't be named is a reading day too.
    func testComebackIsTheLongestBreak() {
        var log = ReadingActivity(deviceID: "phone")
        let first = date(1, 12)
        for (after, series) in [(0, "a"), (5, "a"), (64, "hidden")] {
            log.add(ReadingDay(seconds: 60, pages: 1), series: series,
                    at: calendar.date(byAdding: .day, value: after, to: first)!, calendar: calendar)
        }
        let comeback = { (log: ReadingActivity) in
            log.hiddenStats(calendar: self.calendar) { $0 != "hidden" }.first { $0.stat == .comeback }!
        }
        XCTAssertEqual(comeback(log).value, 59)
        XCTAssertFalse(comeback(log).isUnlocked)
        log.add(ReadingDay(seconds: 60, pages: 1), series: "a",
                at: calendar.date(byAdding: .day, value: 124, to: first)!, calendar: calendar)
        XCTAssertEqual(comeback(log).value, 60)
        XCTAssertTrue(comeback(log).isUnlocked)
    }

    /// Polyglot: an hour in each of three languages; less, an unknown
    /// language or a series that doesn't count adds none.
    func testPolyglotNeedsAnHourInEachLanguage() {
        var log = ReadingActivity(deviceID: "phone")
        let languages = ["a": "Japanese", "b": "Korean", "c": "English", "hidden": "French"]
        for (day, series) in ["a", "b", "hidden", "unknown"].enumerated() {
            log.add(ReadingDay(seconds: 3600, pages: 1), series: series, at: date(day + 1, 12), calendar: calendar)
        }
        log.add(ReadingDay(seconds: 1800, pages: 1), series: "c", at: date(7, 12), calendar: calendar)
        let polyglot = { (log: ReadingActivity) in
            log.hiddenStats(language: { languages[$0] }, counts: { $0 != "hidden" }).first { $0.stat == .polyglot }!
        }
        XCTAssertEqual(polyglot(log).value, 2)
        log.add(ReadingDay(seconds: 1800, pages: 1), series: "c", at: date(8, 12), calendar: calendar)
        XCTAssertEqual(polyglot(log).value, 3)
        XCTAssertTrue(polyglot(log).isUnlocked)
    }

    /// Time Traveler: a chapter finished of a series 50 years old that year;
    /// a younger one, one only opened, one without a year or one that
    /// doesn't count adds nothing.
    func testTimeTravelerIsTheOldestSeriesRead() {
        var log = ReadingActivity(deviceID: "phone")
        let years = ["a": 1977, "opened": 1900, "hidden": 1900, "b": 1968]
        for (series, chapters) in [("a", 1), ("opened", 0), ("hidden", 1), ("unknown", 1)] {
            log.add(ReadingDay(seconds: 600, pages: 9, chapters: chapters), series: series, at: date(7, 12), calendar: calendar)
        }
        let traveler = { (log: ReadingActivity) in
            log.hiddenStats(released: { years[$0] }, counts: { $0 != "hidden" }).first { $0.stat == .timeTraveler }!
        }
        XCTAssertEqual(traveler(log).value, 49)
        XCTAssertFalse(traveler(log).isUnlocked)
        log.add(ReadingDay(seconds: 600, pages: 9, chapters: 1), series: "b", at: date(8, 12), calendar: calendar)
        XCTAssertEqual(traveler(log).value, 58)
        XCTAssertTrue(traveler(log).isUnlocked)
    }

    /// The day keys count years as the device's calendar does (2569 on a
    /// Buddhist one); a release year is always Gregorian.
    func testTimeTravelerOnABuddhistCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = calendar.timeZone
        var log = ReadingActivity(deviceID: "phone")
        log.add(ReadingDay(seconds: 600, pages: 9, chapters: 1), series: "a", at: date(7, 12), calendar: buddhist)
        let traveler = log.hiddenStats(calendar: buddhist, released: { _ in 1998 }, counts: { _ in true })
            .first { $0.stat == .timeTraveler }!
        XCTAssertEqual(traveler.value, 28)
        XCTAssertFalse(traveler.isUnlocked)
    }

    /// Couch Time counts this Apple TV's own sittings, only on Apple TV.
    func testCouchTimeCountsThisAppleTVsSittings() {
        var log = ReadingActivity(deviceID: "tv")
        log.add(ReadingDay(seconds: 6 * 3600, pages: 10, chapters: 1), series: "a", at: date(7, 20), calendar: calendar)
        log.add(ReadingDay(seconds: 5 * 3600, pages: 10, chapters: 1), series: "a", at: date(8, 20), calendar: calendar)
        // Read on another device (a restored backup): not couch time.
        log.sessions[ReadingActivity.dayKey(for: date(9, 20), calendar: calendar), default: [:]]["phone"] =
            [ReadingSession(series: 0, start: 600, end: 1200, seconds: 8 * 3600, pages: 1, chapters: 0)]
        let couch = { (onTV: Bool) in log.hiddenStats(onTV: onTV) { _ in true }.first { $0.stat == .couchTime }! }
        XCTAssertEqual(couch(true).value, 11 * 3600)
        XCTAssertTrue(couch(true).isUnlocked)
        XCTAssertEqual(couch(false).value, 0)
        XCTAssertEqual(log.hiddenStats(onTV: true) { $0 != "a" }.first { $0.stat == .couchTime }!.value, 0)
    }

    /// Webtoon Distance: metres scrolled stay on the sitting, survive a
    /// save (as centimetres) and a log saved by an older build, and only
    /// count for series the profile may see.
    func testWebtoonDistanceIsKeptOnSittings() throws {
        var log = ReadingActivity(deviceID: "phone")
        log.add(ReadingDay(seconds: 60, pages: 3), series: "a", at: date(7, 20), calendar: calendar, metres: 600.25)
        // Scrolling with no page turn yet: the sitting still grows.
        log.add(.zero, series: "a", at: date(7, 20), calendar: calendar, metres: 450)
        log.add(ReadingDay(seconds: 60, pages: 3), series: "hidden", at: date(8, 20), calendar: calendar, metres: 5000)
        let distance = { (log: ReadingActivity) in
            log.hiddenStats { $0 != "hidden" }.first { $0.stat == .webtoonDistance }!
        }
        XCTAssertEqual(distance(log).value, 1050.25, accuracy: 0.001)
        XCTAssertTrue(distance(log).isUnlocked)

        let saved = try JSONDecoder().decode(ReadingActivity.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(distance(saved).value, 1050.25, accuracy: 0.001)

        // A sitting saved before the 7th element existed reads as 0 m, and
        // one without distance saves as six elements, as before.
        let old = try JSONDecoder().decode(ReadingSession.self, from: Data("[0,600,610,60,3,0]".utf8))
        XCTAssertEqual(old.metres, 0)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(old), as: UTF8.self), "[0,600,610,60,3,0]")
    }
}
