import XCTest
@testable import MangaCore

/// Reading goals on Collection > Stats (FAV-15).
final class ReadingGoalsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func state(_ goals: ReadingGoals) -> (AppState, UUID) {
        var state = AppState.initial()
        let profile = state.activeProfile!.id
        var log = ReadingActivity(deviceID: "tv")
        log.add(ReadingDay(seconds: 20 * 60, pages: 40, chapters: 30), at: date(3, 1), calendar: calendar)
        log.add(ReadingDay(seconds: 25 * 60 + 59, pages: 50, chapters: 20), at: date(7, 2), calendar: calendar)
        // Last year's reading counts toward no goal of this year.
        log.add(ReadingDay(seconds: 600, pages: 10, chapters: 99),
                at: calendar.date(from: DateComponents(year: 2025, month: 12, day: 31, hour: 12))!, calendar: calendar)
        state.profileData[profile.uuidString, default: ProfileData()].activity = log
        state.setGoals(goals, profile: profile)
        return (state, profile)
    }

    func testNoGoalMeansNoProgress() {
        let (state, profile) = state(ReadingGoals())
        XCTAssertNil(state.profileData[profile.uuidString]?.goals, "no goals are saved as nothing")
        XCTAssertNil(state.dailyGoalProgress(profile: profile, now: date(7, 2), calendar: calendar))
        XCTAssertNil(state.yearlyGoalPace(profile: profile, now: date(7, 2), calendar: calendar))
    }

    func testTheDailyGoalCountsTodaysWholeMinutes() {
        let (state, profile) = state(ReadingGoals(dailyMinutes: 30))
        let day = state.dailyGoalProgress(profile: profile, now: date(7, 2, hour: 23), calendar: calendar)
        XCTAssertEqual(day?.minutes, 25)
        XCTAssertEqual(day?.isMet, false)
        XCTAssertEqual(day?.fraction ?? 0, 25.0 / 30, accuracy: 0.001)
        XCTAssertEqual(state.dailyGoalProgress(profile: profile, now: date(7, 3), calendar: calendar)?.minutes, 0)
        let (met, p) = self.state(ReadingGoals(dailyMinutes: 20))
        XCTAssertEqual(met.dailyGoalProgress(profile: p, now: date(7, 2), calendar: calendar)?.fraction, 1)
    }

    func testTheYearlyGoalComparesThisYearWithAnEvenPace() {
        let (state, profile) = state(ReadingGoals(yearlyChapters: 365))
        // 2 July is day 183 of 365: on pace is 183, 50 are read.
        let pace = state.yearlyGoalPace(profile: profile, now: date(7, 2), calendar: calendar)
        XCTAssertEqual(pace?.chapters, 50)
        XCTAssertEqual(pace?.onPace, 183)
        XCTAssertEqual(pace?.behind, 133)
        // 315 to go in 182 days: 12.1 a week, rounded up.
        XCTAssertEqual(pace?.perWeekToReach, 13)
        let (done, p) = self.state(ReadingGoals(yearlyChapters: 50))
        let reached = done.yearlyGoalPace(profile: p, now: date(7, 2), calendar: calendar)
        XCTAssertEqual(reached?.isMet, true)
        XCTAssertNil(reached?.perWeekToReach)
        XCTAssertEqual(reached?.behind, 0)
    }

    func testAGoalBelowOneReadsAsNone() throws {
        let goals = try JSONDecoder().decode(ReadingGoals.self, from: Data(#"{"dailyMinutes":0,"yearlyChapters":"many"}"#.utf8))
        XCTAssertTrue(goals.isEmpty)
    }
}
