import XCTest
@testable import MangaCore

/// Settings > History and Stats: Pause Stats (TESTING_GUIDE FAV-17).
final class StatsPreferencesTests: XCTestCase {
    func testPausedReadingIsNotLoggedAndProgressIs() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        state.setStatsPreferences(StatsPreferences(pausesRecording: true), profile: me)
        state.recordReading(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: ref, profile: me)
        state.recordProgress(ref, chapterID: "1-1", page: 3, completed: false, profile: me)
        XCTAssertTrue(state.profileData[me.uuidString]?.activity?.total.isEmpty ?? true, "Paused reading was logged")
        XCTAssertNotNil(state.progress(ref, profile: me), "Pausing stats must not stop progress")

        // Back to the defaults: nothing is saved for them, and reading counts.
        state.setStatsPreferences(StatsPreferences(), profile: me)
        XCTAssertNil(state.profileData[me.uuidString]?.stats)
        state.recordReading(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: ref, profile: me)
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.total.seconds, 600)
    }

    /// Hide Activity takes a series' time, pages and chapters out of Stats,
    /// before and after, and gives them back whole.
    func testHideActivityCountsNowhereAndComesBack() {
        var state = AppState.initial()
        let me = state.activeProfile!.id, server = UUID()
        let kept = SeriesRef(serverID: server, seriesID: "1"), left = SeriesRef(serverID: server, seriesID: "2")
        func read(_ ref: SeriesRef, _ day: ReadingDay) { state.recordReading(day, series: ref, profile: me, at: Date(timeIntervalSince1970: 1_700_000_000)) }
        read(kept, ReadingDay(seconds: 600, pages: 20, chapters: 1))
        read(left, ReadingDay(seconds: 300, pages: 10, chapters: 2))
        let all = state.statsActivity(profile: me)
        XCTAssertEqual(all?.total, ReadingDay(seconds: 900, pages: 30, chapters: 3))

        state.setHidesActivity(true, of: left, profile: me)
        read(left, ReadingDay(seconds: 60, pages: 2, chapters: 0))
        XCTAssertTrue(state.hidesActivity(of: left, profile: me))
        XCTAssertEqual(state.statsActivity(profile: me)?.total, ReadingDay(seconds: 600, pages: 20, chapters: 1))
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.total.seconds, 960, "The log keeps it")

        state.setHidesActivity(false, of: left, profile: me)
        XCTAssertNil(state.profileData[me.uuidString]?.stats, "Nothing is saved for the default")
        XCTAssertEqual(state.statsActivity(profile: me)?.total.seconds, 960)
    }

    /// A day with nothing but a series with Hide Activity on isn't a day read.
    func testADayOfOnlyHiddenActivityIsNotADayRead() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        state.recordReading(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: ref, profile: me)
        state.setHidesActivity(true, of: ref, profile: me)
        XCTAssertEqual(state.statsActivity(profile: me)?.days, [:])
        XCTAssertEqual(state.statsActivity(profile: me)?.sessions, [:])
    }

    /// Removing a server forgets which of its series hid their activity, and
    /// their reading, which would count again once no series is named.
    func testRemovingAServerForgetsItsHiddenActivity() {
        var state = AppState.initial()
        let me = state.activeProfile!.id, gone = UUID()
        let other = SeriesRef(serverID: UUID(), seriesID: "1")
        let left = SeriesRef(serverID: gone, seriesID: "1")
        state.recordReading(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: left, profile: me)
        state.recordReading(ReadingDay(seconds: 60, pages: 2, chapters: 0),
                            series: SeriesRef(serverID: gone, seriesID: "2"), profile: me)
        state.setHidesActivity(true, of: left, profile: me)
        state.setHidesActivity(true, of: other, profile: me)
        state.removeServer(gone)
        XCTAssertEqual(state.statsActivity(profile: me)?.total.seconds, 60)
        XCTAssertEqual(state.statsPreferences(profile: me).activityHiddenSeries, [other.storageKey])
    }
}
