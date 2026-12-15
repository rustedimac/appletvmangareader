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
}
