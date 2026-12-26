import XCTest
@testable import MangaCore

/// When new-chapter notifications go out and what is in them
/// (docs/COLLECTION.md, "Notifications").
final class ChapterNotificationsTests: XCTestCase {
    private let profile = UUID()
    private let server = UUID()
    private var ledger = ChapterNotificationLedger()
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    /// December 2026; the 21st is a Monday.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func settings(_ change: (inout ChapterNotificationSettings) -> Void = { _ in }) -> ChapterNotificationSettings {
        var s = ChapterNotificationSettings()
        s.isOn = true
        change(&s)
        return s
    }

    private func row(_ title: String, _ numbers: [Double]) -> FavoriteUpdate {
        let ref = SeriesRef(serverID: server, seriesID: title)
        return FavoriteUpdate(series: SeriesSummary(ref: ref, title: title, coverURL: nil), chapters: numbers.map {
            FavoriteUpdates.Item(Chapter(id: "\($0)", seriesRef: ref, title: "Chapter \($0)", number: $0, pageCount: 1, chapterNumber: $0))
        })
    }

    private func check(_ rows: [FavoriteUpdate], _ s: ChapterNotificationSettings, _ now: Date,
                       names: Bool = true) -> ChapterNotificationLedger.Plan {
        ledger.plan(rows, settings: s, profile: profile, names: names, now: now, calendar: calendar)
    }

    func testNextSend() {
        func next(_ now: Date, _ change: (inout ChapterNotificationSettings) -> Void) -> Date? {
            settings(change).nextSend(after: now, calendar: calendar)
        }
        XCTAssertEqual(next(at(21, 19)) { _ in }, at(21, 20))
        XCTAssertEqual(next(at(21, 20)) { _ in }, at(22, 20), "the one going out now is not the next")
        XCTAssertEqual(next(at(21, 9)) { $0.times = [1200, 480] }, at(21, 20))
        XCTAssertEqual(next(at(21, 21)) { $0.days = [1] }, at(27, 20))
        XCTAssertEqual(next(at(27, 21)) { $0.days = [1] }, calendar.date(byAdding: .day, value: 7, to: at(27, 20)))
        XCTAssertEqual(next(at(21, 13)) { $0.mode = .hours }, at(21, 16))
        XCTAssertEqual(next(at(21, 23)) { $0.mode = .hours; $0.from = 20 * 60; $0.until = 2 * 60 }, at(22, 0))
        XCTAssertNil(next(at(21, 13)) { $0.mode = .arrive })
        XCTAssertNil(next(at(21, 13)) { $0.isOn = false })
    }

    func testAGroupedNotificationGrowsUntilItGoesOut() throws {
        let s = settings()
        XCTAssertNil(check([row("Fern Stair", [3])], s, at(21, 10)).next, "what was there when it was turned on")
        var plan = check([row("Fern Stair", [3, 4])], s, at(21, 12))
        XCTAssertEqual(plan.next?.title, "Fern Stair")
        XCTAssertEqual(plan.next?.body, "1 new · Ch. 4")
        plan = check([row("Tide", [8]), row("Fern Stair", [3, 4])], s, at(21, 15))
        XCTAssertEqual(plan.nextAt, at(21, 20))
        XCTAssertEqual(plan.next?.title, "2 new chapters in 2 series")
        XCTAssertEqual(plan.next?.body, "Tide and Fern Stair")

        // Sent at 8 PM: only what is found later goes in the next one.
        XCTAssertNil(check([row("Tide", [8]), row("Fern Stair", [3, 4])], s, at(21, 21)).next)
        plan = check([row("Tide", [8, 9])], s, at(22, 9))
        XCTAssertEqual(plan.next?.body, "1 new · Ch. 9")
        XCTAssertEqual(plan.nextAt, at(22, 20))
        XCTAssertEqual(plan.since, at(21, 20))
        XCTAssertNil(check([row("Tide", [8])], s, at(22, 10)).next, "read before it went out")
    }

    func testChangingTheTimeLosesNothing() {
        _ = check([], settings(), at(21, 10))
        _ = check([row("Tide", [8])], settings(), at(21, 15))
        let plan = check([row("Tide", [8])], settings { $0.times = [480] }, at(21, 16))
        XCTAssertEqual(plan.next?.body, "1 new · Ch. 8")
        XCTAssertEqual(plan.nextAt, at(22, 8))
    }

    /// A server that doesn't say which series it hides holds back only its own.
    func testAnUnknownServersChaptersWait() {
        let s = settings()
        func check(_ rows: [FavoriteUpdate], unknown: [FavoriteUpdate], _ now: Date) -> ChapterNotification? {
            ledger.plan(rows, unknown: unknown, settings: s, profile: profile, now: now, calendar: calendar).next
        }
        XCTAssertNil(check([], unknown: [row("Tide", [1])], at(21, 10)))
        XCTAssertEqual(check([row("Fern Stair", [4]), row("Tide", [1, 2])], unknown: [], at(21, 12))?.rows.count, 2)
        XCTAssertEqual(check([row("Fern Stair", [4])], unknown: [row("Tide", [1, 2])], at(21, 13))?.title, "Fern Stair")
        XCTAssertNil(check([row("Fern Stair", [4])], unknown: [row("Tide", [1, 2])], at(21, 21)), "sent at 8 PM")
        XCTAssertEqual(check([row("Fern Stair", [4]), row("Tide", [1, 2])], unknown: [], at(22, 9))?.body, "1 new · Ch. 2")
    }

    func testAsTheyArriveSendsEachSeriesOnce() {
        let s = settings { $0.mode = .arrive }
        XCTAssertEqual(check([row("Tide", [7])], s, at(21, 10)), .init())
        let rows = [row("Tide", [7, 8]), row("Fern Stair", [1])]
        XCTAssertEqual(check(rows, s, at(21, 11)).now.map(\.title), ["Tide", "Fern Stair"])
        XCTAssertEqual(check(rows, s, at(21, 12)), .init())
    }

    func testTextNamesTwoOfManyAndNoneWhenLocked() {
        _ = check([], settings(), at(21, 10))
        let rows = ["A", "B", "C", "D"].map { row($0, [1, 2]) }
        XCTAssertEqual(check(rows, settings(), at(21, 11)).next?.body, "A, B and 2 more")
        XCTAssertEqual(check(Array(rows.prefix(3)), settings(), at(21, 11)).next?.body, "A, B and C")
        let locked = check(Array(rows.prefix(1)), settings(), at(21, 11), names: false).next
        XCTAssertEqual(locked?.title, "2 new chapters")
        XCTAssertEqual(locked?.body, "In one of your favorites")
    }

    func testTurningOffForgets() {
        _ = check([], settings(), at(21, 10))
        XCTAssertEqual(check([row("Tide", [8])], ChapterNotificationSettings(), at(21, 11)), .init())
        XCTAssertNil(check([row("Tide", [8])], settings(), at(21, 12)).next)
    }

    func testSettingsReadWhatTheyCan() throws {
        let saved = #"{"isOn":true,"mode":"moon","days":[2,9],"times":[5000,"x",480],"everyHours":5}"#
        let s = try JSONDecoder().decode(ChapterNotificationSettings.self, from: Data(saved.utf8))
        XCTAssertEqual(s, settings { $0.days = [2]; $0.times = [480] })
        XCTAssertEqual(try JSONDecoder().decode(ChapterNotificationSettings.self, from: JSONEncoder().encode(s)), s)
    }

    func testDaysTitleAndTimes() {
        XCTAssertEqual(settings { $0.days = [1, 7] }.daysTitle, "Weekends")
        XCTAssertEqual(settings { $0.days = [1, 2, 4] }.daysTitle, "Mon, Wed, Sun")
        XCTAssertEqual(settings { $0.days = [3]; $0.toggle(day: 3) }.daysTitle, "Tuesday", "one day stays")
        let full = settings { s in (0..<6).forEach { _ in s.addTime() } }
        XCTAssertEqual(full.times, [1200, 480, 720, 1320])
    }
}
