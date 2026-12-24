import XCTest
@testable import MangaCore

final class ReadingActivityTests: XCTestCase {
    func testAChapterCountsOnceAVisitRereadsToo() {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        func save(_ visit: ReadingVisit, _ completed: Bool, read: Bool, chapter: String = "c1") -> Bool {
            visit.finishes(ref, chapterID: chapter, completed: completed, alreadyRead: read)
        }
        let first = ReadingVisit()
        XCTAssertFalse(save(first, false, read: false))
        XCTAssertTrue(save(first, true, read: false))
        XCTAssertFalse(save(first, false, read: true), "back to the last page")
        XCTAssertFalse(save(first, true, read: true), "and to the end again")
        XCTAssertTrue(save(first, true, read: false, chapter: "c2"), "a one-page chapter opens finished")

        let reread = ReadingVisit()
        XCTAssertFalse(save(reread, false, read: true))
        XCTAssertTrue(save(reread, true, read: true), "a new visit counts it again")
        XCTAssertFalse(save(reread, true, read: true))

        XCTAssertFalse(save(ReadingVisit(), true, read: true), "opened on its last page")
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: Clock

    func testClockCountsTimeAndPagesTurnedPast() {
        var clock = ReadingClock()
        let start = date(30, 20)
        XCTAssertEqual(clock.pageShown(chapterID: "c1", page: 0, at: start), .zero, "opening counts nothing yet")
        XCTAssertEqual(clock.pageShown(chapterID: "c1", page: 1, at: start.addingTimeInterval(12)),
                       ReadingDay(seconds: 12, pages: 1))
        // The same page saved again keeps timing from its first show.
        XCTAssertEqual(clock.pageShown(chapterID: "c1", page: 1, at: start.addingTimeInterval(15)), .zero)
        XCTAssertEqual(clock.pageShown(chapterID: "c2", page: 0, at: start.addingTimeInterval(20)),
                       ReadingDay(seconds: 8, pages: 1))
    }

    func testClockCapsAPageLeftOpen() {
        var clock = ReadingClock()
        let start = date(30, 20)
        _ = clock.pageShown(chapterID: "c1", page: 0, at: start)
        XCTAssertEqual(clock.pageShown(chapterID: "c1", page: 1, at: start.addingTimeInterval(3600)).seconds,
                       ReadingClock.idleLimit)
    }

    /// A slow reader's time on a full book page counts, so the speed is
    /// right; the page after it is back to the usual limit.
    func testAFullBookPageCountsForLonger() {
        var clock = ReadingClock()
        let start = date(30, 20)
        _ = clock.pageShown(chapterID: "ja", page: 0, at: start)
        clock.showing(BookText(characters: 500))
        XCTAssertEqual(clock.pageShown(chapterID: "ja", page: 1, at: start.addingTimeInterval(240)).seconds, 240)
        XCTAssertEqual(clock.pageShown(chapterID: "ja", page: 2, at: start.addingTimeInterval(3840)).seconds,
                       ReadingClock.idleLimit)
        clock.showing(BookText(words: 300))
        XCTAssertEqual(clock.stop(at: start.addingTimeInterval(7440)).seconds, 300, "left open")
        // A short page keeps the usual limit.
        _ = clock.pageShown(chapterID: "ja", page: 2, at: start)
        clock.showing(BookText(words: 5))
        XCTAssertEqual(clock.stop(at: start.addingTimeInterval(3600)).seconds, ReadingClock.idleLimit)
    }

    func testStoppingCountsTheLastPageOnlyIfItWasRead() {
        var clock = ReadingClock()
        let start = date(30, 20)
        _ = clock.pageShown(chapterID: "c1", page: 5, at: start)
        XCTAssertEqual(clock.stop(at: start.addingTimeInterval(30)), ReadingDay(seconds: 30, pages: 1))
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(clock.stop(at: start.addingTimeInterval(60)), .zero, "already stopped")

        _ = clock.pageShown(chapterID: "c1", page: 5, at: start)
        XCTAssertEqual(clock.stop(at: start.addingTimeInterval(1)), ReadingDay(seconds: 1, pages: 0))
    }

    func testClockNeverCountsBackwardsTime() {
        var clock = ReadingClock()
        let start = date(30, 20)
        _ = clock.pageShown(chapterID: "c1", page: 0, at: start)
        XCTAssertEqual(clock.pageShown(chapterID: "c1", page: 1, at: start.addingTimeInterval(-50)).seconds, 0)
    }

    // MARK: Log

    func testDaysFollowTheLocalCalendar() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 60, pages: 3), at: date(30, 23, 50), calendar: calendar)
        a.add(ReadingDay(seconds: 30, pages: 1), at: date(1, 0, 10, month: 12), calendar: calendar)
        XCTAssertEqual(a.day("2026-11-30"), ReadingDay(seconds: 60, pages: 3))
        XCTAssertEqual(a.day("2026-12-01"), ReadingDay(seconds: 30, pages: 1))
        XCTAssertEqual(a.total, ReadingDay(seconds: 90, pages: 4))
        XCTAssertEqual(ReadingActivity.date(fromDayKey: "2026-12-01", calendar: calendar), date(1, 0, month: 12))
        XCTAssertNil(ReadingActivity.date(fromDayKey: "someday"))
    }

    func testDevicesAddUp() {
        let a = ReadingActivity(deviceID: "tv", days: ["2026-11-30": [
            "tv": ReadingDay(seconds: 100, pages: 10, chapters: 1),
            "ipad": ReadingDay(seconds: 50, pages: 5, chapters: 1),
        ]])
        XCTAssertEqual(a.day("2026-11-30"), ReadingDay(seconds: 150, pages: 15, chapters: 2))
    }

    func testStreakAllowsTodayToBeUnreadYet() {
        var a = ReadingActivity(deviceID: "tv")
        for day in [26, 27, 28, 29] { a.add(ReadingDay(pages: 1), at: date(day, 12), calendar: calendar) }
        XCTAssertEqual(a.streak(today: date(30, 9), calendar: calendar), 4, "today not read yet")
        a.add(ReadingDay(pages: 1), at: date(30, 10), calendar: calendar)
        XCTAssertEqual(a.streak(today: date(30, 11), calendar: calendar), 5)
        XCTAssertEqual(a.streak(today: date(2, 11, month: 12), calendar: calendar), 0, "a whole day missed")
    }

    /// FAV-35: rest days a calendar week don't end a streak, don't count, and
    /// one too many starts the run after the week's first.
    func testRestDaysKeepAStreak() {
        // Sunday to Saturday weeks: 29 November 2026 is a Sunday.
        var a = ReadingActivity(deviceID: "tv")
        for day in [22, 23, 25, 26, 29] { a.add(ReadingDay(pages: 1), at: date(day, 12), calendar: calendar) }
        func streak(_ rest: Int, _ day: Int = 29) -> Int { a.streak(today: date(day, 13), restDays: rest, calendar: calendar) }
        func longest(_ rest: Int) -> Int? {
            a.summary(.all, today: date(29, 13), restDays: rest, calendar: calendar).longestStreak?.days
        }
        XCTAssertEqual([0, 1, 2, 3].map { streak($0) }, [1, 1, 3, 5], "Friday and Saturday, then Tuesday as well")
        XCTAssertEqual([0, 1, 2, 3].map(longest), [2, 4, 4, 5])
        XCTAssertEqual(streak(1, 28), 2, "Friday is the rest day, Saturday isn't over, Tuesday is one too many")
        XCTAssertEqual(ReadingActivity(deviceID: "tv").streak(today: date(29, 13), restDays: 2, calendar: calendar), 0)
    }

    func testRecentDaysAreOldestFirstWithGaps() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 10, pages: 1), at: date(28, 12), calendar: calendar)
        let days = a.recentDays(3, today: date(30, 12), calendar: calendar)
        XCTAssertEqual(days.map { $0.day }, [date(28, 0), date(29, 0), date(30, 0)])
        XCTAssertEqual(days.map { $0.reading.pages }, [1, 0, 0])
    }

    func testRecordReadingSkipsEmptyAndKeepsProfilesApart() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.recordReading(.zero, profile: me)
        XCTAssertNil(state.profileData[me.uuidString]?.activity, "nothing read, nothing saved")
        state.recordReading(ReadingDay(seconds: 5, pages: 1), profile: me, at: date(30, 12), calendar: calendar)
        let other = UUID()
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.total.pages, 1)
        XCTAssertNil(state.profileData[other.uuidString]?.activity)
    }

    func testDamagedDayIsDroppedNotTheLog() throws {
        let json = """
        {"deviceID":"tv","days":{"2026-11-30":{"tv":{"seconds":5,"pages":1,"chapters":0}},"garbage":{"tv":{}}},
         "hiddenFromHistory":{"s|1":786100000}}
        """
        let a = try JSONDecoder().decode(ReadingActivity.self, from: Data(json.utf8))
        XCTAssertEqual(Array(a.days.keys), ["2026-11-30"])
        XCTAssertEqual(a.hiddenFromHistory.count, 1)
    }

    func testRemovingAServerDropsItsHistoryHides() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)
        state.servers.append(server)
        let ref = SeriesRef(serverID: server.id, seriesID: "1")
        state.recordReading(ReadingDay(seconds: 5, pages: 1), profile: me)
        state.profileData[me.uuidString]?.activity?.hiddenFromHistory[ref.storageKey] = Date()
        state.removeServer(server.id)
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.hiddenFromHistory, [:])
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.total.pages, 1, "time read stays")
    }

    // MARK: Sync and backup

    func testBackupRestoresTheLogWithoutTakingTheDeviceID() throws {
        var source = AppState.initial()
        let me = source.activeProfile!.id
        source.profileData[me.uuidString, default: ProfileData()].activity = ReadingActivity(
            deviceID: "old-tv",
            days: ["2026-11-29": ["old-tv": ReadingDay(seconds: 300, pages: 20, chapters: 1),
                                  "ipad": ReadingDay(seconds: 60, pages: 4)]],
            hiddenFromHistory: ["s|1": Date(timeIntervalSinceReferenceDate: 786100000)],
            historyClearedAt: Date(timeIntervalSinceReferenceDate: 786000000))
        let backup = try MangaBackup.parse(MangaBackup.export(state: source))
        var fresh = AppState.initial()
        fresh.profiles = source.profiles
        fresh.activeProfileID = me
        fresh.profileData[me.uuidString, default: ProfileData()].activity = ReadingActivity(deviceID: "new-tv")
        SyncMapper.apply(MangaBackup.restorePatch(state: fresh, backup: backup), to: &fresh)

        let activity = try XCTUnwrap(fresh.profileData[me.uuidString]?.activity)
        XCTAssertEqual(activity.deviceID, "new-tv", "this device keeps its own id")
        XCTAssertEqual(activity.day("2026-11-29"), ReadingDay(seconds: 360, pages: 24, chapters: 1))
        XCTAssertEqual(activity.hiddenFromHistory["s|1"], Date(timeIntervalSinceReferenceDate: 786100000))
        XCTAssertEqual(activity.historyClearedAt, Date(timeIntervalSinceReferenceDate: 786000000))
    }

    func testEachDeviceDayIsItsOwnRecord() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.profileData[me.uuidString, default: ProfileData()].activity = ReadingActivity(
            deviceID: "tv", days: ["2026-11-30": ["tv": ReadingDay(pages: 2), "ipad": ReadingDay(pages: 3),
                                                  "phone": .zero]])
        let keys = SyncMapper.payloads(from: state).filter { $0.value.kind == .readingDay }.keys.sorted()
        XCTAssertEqual(keys, ["readingDay/\(me.uuidString)/2026-11-30|ipad",
                              "readingDay/\(me.uuidString)/2026-11-30|tv"], "empty entries don't travel")
    }

    func testMergingProfilesKeepsBothLogs() throws {
        let a = ReadingActivity(deviceID: "tv", days: ["2026-11-30": ["tv": ReadingDay(seconds: 10, pages: 1)]],
                                historyClearedAt: Date(timeIntervalSinceReferenceDate: 1))
        let b = ReadingActivity(deviceID: "other", days: ["2026-11-30": ["ipad": ReadingDay(seconds: 5, pages: 1)],
                                                          "2026-11-29": ["tv": ReadingDay(seconds: 7, pages: 1)]],
                                hiddenFromHistory: ["s|1": Date(timeIntervalSinceReferenceDate: 3)],
                                historyClearedAt: Date(timeIntervalSinceReferenceDate: 2))
        let merged = try XCTUnwrap(ReadingActivity.merged(a, b))
        XCTAssertEqual(merged.deviceID, "tv")
        XCTAssertEqual(merged.total.pages, 3)
        XCTAssertEqual(merged.hiddenFromHistory.count, 1)
        XCTAssertEqual(merged.historyClearedAt, Date(timeIntervalSinceReferenceDate: 2))
        XCTAssertNil(ReadingActivity.merged(nil, nil))
    }
}
