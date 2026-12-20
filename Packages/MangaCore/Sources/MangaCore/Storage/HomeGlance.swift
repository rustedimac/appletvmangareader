import Foundation

/// Home's At a Glance row (`HomeRowKind.atAGlance`): today's reading against
/// the daily goal, or today's minutes without one, and the streak. Taken
/// from the reading log; nothing of its own is saved.
public struct HomeGlance: Hashable, Sendable {
    /// Today against the daily goal; nil without a daily goal.
    public var daily: DailyGoalProgress?
    /// Whole minutes read today.
    public var todayMinutes: Int
    /// Days in a row with reading (`ReadingActivity.streak`).
    public var streak: Int

    public init(daily: DailyGoalProgress?, todayMinutes: Int, streak: Int) {
        self.daily = daily
        self.todayMinutes = todayMinutes
        self.streak = streak
    }

    /// The row's parts, in order: "12 of 30 min today" (or "12 min today"
    /// without a goal, left out under a minute) and "5-day streak" (left
    /// out at none). Empty when there is nothing to show, and then Home
    /// leaves the row out.
    public var parts: [String] {
        var parts: [String] = []
        if let daily {
            parts.append("\(daily.minutes) of \(daily.goal) min today")
        } else if todayMinutes > 0 {
            parts.append("\(todayMinutes) min today")
        }
        if streak > 0 { parts.append("\(streak)-day streak") }
        return parts
    }
}

public extension AppState {
    /// Home's At a Glance row for the profile. `includesGoal` is false while
    /// the goals feature is locked, so the row then shows minutes alone.
    func homeGlance(profile: UUID, includesGoal: Bool, now: Date = Date(),
                    calendar: Calendar = .current) -> HomeGlance {
        let activity = profileData[profile.uuidString]?.activity
        let seconds = activity?.days(from: now, through: now, calendar: calendar).first?.reading.seconds ?? 0
        return HomeGlance(daily: includesGoal ? dailyGoalProgress(profile: profile, now: now, calendar: calendar) : nil,
                          todayMinutes: Int(seconds / 60),
                          streak: activity?.streak(today: now, calendar: calendar) ?? 0)
    }
}
