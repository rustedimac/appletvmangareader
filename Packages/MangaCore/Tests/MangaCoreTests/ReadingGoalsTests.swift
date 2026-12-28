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
        XCTAssertNil(state.yearlyGoalPath(profile: profile, now: date(7, 2), calendar: calendar))
        XCTAssertNil(state.dailyGoalWeeks(profile: profile, now: date(7, 2), calendar: calendar))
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

    /// The daily goal's reminder: today's says what is left, a reached goal
    /// or a time gone by waits for tomorrow, and it stops after three days.
    func testRemindersComeOnlyWhileTheGoalIsOpen() {
        var (state, profile) = state(ReadingGoals(dailyMinutes: 30))
        let noon = date(7, 2)
        let all = state.goalReminders(profile: profile, at: 20 * 60 + 30, now: noon, calendar: calendar)
        XCTAssertEqual(all.map(\.date), [2, 3, 4].map { date(7, $0, hour: 20).addingTimeInterval(1800) })
        XCTAssertEqual(all.map(\.body), ["5 minutes left. You've read 25 of 30 today.",
                                         "30 minutes of reading today.", "30 minutes of reading today."])
        XCTAssertEqual(state.goalReminders(profile: profile, at: 9 * 60, now: noon, calendar: calendar).map(\.date),
                       [date(7, 3, hour: 9), date(7, 4, hour: 9)])
        state.setGoals(ReadingGoals(dailyMinutes: 25), profile: profile)
        XCTAssertEqual(state.goalReminders(profile: profile, at: 20 * 60, now: noon, calendar: calendar).count, 2)

        state.setStatsPreferences(StatsPreferences(pausesRecording: true), profile: profile)
        XCTAssertEqual(state.goalReminders(profile: profile, at: 20 * 60, now: noon, calendar: calendar), [])
        state.setStatsPreferences(StatsPreferences(), profile: profile)
        state.setGoals(ReadingGoals(yearlyChapters: 100), profile: profile)
        XCTAssertEqual(state.goalReminders(profile: profile, at: 20 * 60, now: noon, calendar: calendar), [])
    }

    /// Home's At a Glance row (HOM-16): the goal while unlocked, else
    /// today's minutes, the streak from two days; nothing to show means no row.
    func testHomeGlanceShowsTheGoalOrMinutesAndTheStreak() {
        var (state, profile) = state(ReadingGoals(dailyMinutes: 30))
        let today = date(7, 2, hour: 23)
        XCTAssertEqual(state.homeGlance(profile: profile, includesGoal: true, now: today, calendar: calendar).parts,
                       ["25 of 30 min today"], "a one-day streak isn't shown")
        XCTAssertEqual(state.homeGlance(profile: profile, includesGoal: false, now: today, calendar: calendar).parts,
                       ["25 min today"])
        XCTAssertEqual(state.homeGlance(profile: profile, includesGoal: false, now: date(7, 9), calendar: calendar).parts, [])
        XCTAssertEqual(state.homeGlance(profile: profile, includesGoal: true, now: date(7, 9), calendar: calendar).parts,
                       ["0 of 30 min today"], "a set goal shows even before reading")
        state.profileData[profile.uuidString]?.activity?.add(ReadingDay(seconds: 60, pages: 1, chapters: 0),
                                                              at: date(7, 1), calendar: calendar)
        XCTAssertEqual(state.homeGlance(profile: profile, includesGoal: false, now: date(7, 3), calendar: calendar).parts,
                       ["2-day streak"], "the streak holds until a whole day passes")
    }

    /// The Home Screen widget (FAV-31) turns over at midnight by itself:
    /// tomorrow keeps the streak, the day after drops it.
    func testStatsWidgetDays() {
        var (state, profile) = state(ReadingGoals(dailyMinutes: 30))
        state.profileData[profile.uuidString]?.activity?.add(ReadingDay(seconds: 60, pages: 1, chapters: 0),
                                                              at: date(7, 1), calendar: calendar)
        let days = state.statsWidget(profile: profile, includesGoal: true, now: date(7, 2, hour: 23), calendar: calendar).days
        XCTAssertEqual(days, [
            .init(start: date(7, 2, hour: 0), minutes: 25, goal: 30, streak: 2),
            .init(start: date(7, 3, hour: 0), minutes: 0, goal: 30, streak: 2),
            .init(start: date(7, 4, hour: 0), minutes: 0, goal: 30, streak: 0),
        ])
        XCTAssertNil(state.statsWidget(profile: profile, includesGoal: false, now: date(7, 2), calendar: calendar).days.first?.goal)
        // With rest days the snapshot goes on until the streak is gone.
        state.setGoals(ReadingGoals(restDays: 1), profile: profile)
        let rested = state.statsWidget(profile: profile, includesGoal: true, now: date(7, 2, hour: 23), calendar: calendar).days
        XCTAssertEqual(rested.map(\.streak).last, 0)
        XCTAssertGreaterThan(rested[2].streak, 0)
    }

    /// The nudge (HOM-16): the ladder closest to its next step, once within
    /// 10%, and only while Achievements is unlocked.
    func testHomeGlanceNudgesTheClosestStep() {
        var state = AppState.initial()
        let profile = state.activeProfile!.id
        var log = ReadingActivity(deviceID: "tv")
        log.add(ReadingDay(seconds: 600, pages: 920, chapters: 95), at: date(7, 2), calendar: calendar)
        state.profileData[profile.uuidString, default: ProfileData()].activity = log
        let glance = state.homeGlance(profile: profile, includesGoal: false, includesNudge: true,
                                      now: date(7, 2, hour: 23), calendar: calendar)
        XCTAssertEqual(glance.parts, ["10 min today", "5 chapters to 100"], "chapters are closer than pages")
        XCTAssertNil(state.homeGlance(profile: profile, includesGoal: false, now: date(7, 2, hour: 23),
                                      calendar: calendar).nudge)
        XCTAssertEqual(HomeGlance.Nudge(achievement: .timeRead, left: 3601, step: 36000).text, "2 hr to 10 hours")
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
        XCTAssertEqual(pace?.isWithinReach, true)
        // Ten days before the year ends the same gap is out of reach.
        XCTAssertEqual(state.yearlyGoalPace(profile: profile, now: date(12, 21), calendar: calendar)?.isWithinReach, false)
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

    /// Goals page (FAV-28): the path adds up this year's chapters day by
    /// day; each week counts the days that reached the daily goal.
    func testThePathAddsUpTheYearAndWeeksCountMetDays() {
        let (state, profile) = state(ReadingGoals(dailyMinutes: 25, yearlyChapters: 100))
        let path = state.yearlyGoalPath(profile: profile, now: date(7, 3), calendar: calendar)
        XCTAssertEqual(path?.goal, 100)
        XCTAssertEqual(path?.points.first?.day, date(1, 1, hour: 0))
        XCTAssertEqual(path?.points.last?.day, date(7, 3, hour: 0))
        XCTAssertEqual(path?.points.first { $0.day == date(3, 1, hour: 0) }?.chapters, 30)
        XCTAssertEqual(path?.points.last?.chapters, 50, "last year's chapters stay out")

        var monday = calendar
        monday.firstWeekday = 2
        let weeks = state.dailyGoalWeeks(profile: profile, weeks: 2, now: date(7, 3), calendar: monday)
        XCTAssertEqual(weeks?.count, 2)
        // Thursday 2 July 2026: 25 min 59 s meets 25 min; the week before has none.
        XCTAssertEqual(weeks?.map(\.daysMet), [0, 1])
        XCTAssertEqual(weeks?.last?.start, date(6, 29, hour: 0))
    }

    /// In Santiago Sunday 6 September 2026 starts at 01:00: the clock goes
    /// forward at midnight. Weeks still start at the start of a day.
    func testWeeksKeepTheirFirstDayWhereAClockChangeStartsOne() {
        var santiago = Calendar(identifier: .gregorian)
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        santiago.firstWeekday = 1
        func noon(_ month: Int, _ day: Int) -> Date {
            santiago.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
        }
        let (start, profile) = state(ReadingGoals(dailyMinutes: 10))
        var state = start
        state.recordReading(ReadingDay(seconds: 900), profile: profile, at: noon(8, 30), calendar: santiago)
        let weeks = state.dailyGoalWeeks(profile: profile, weeks: 3, now: noon(9, 9), calendar: santiago)
        XCTAssertEqual(weeks?.map(\.daysMet), [0, 1, 0])
        XCTAssertEqual(weeks?.map(\.start), [noon(8, 23), noon(8, 30), noon(9, 6)].map { santiago.startOfDay(for: $0) })
    }
}
