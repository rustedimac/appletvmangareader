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
    /// The Achievements step the profile is closest to, once within 10%.
    public var nudge: Nudge?

    /// How far the next Achievements step is: "12 chapters to 500".
    public struct Nudge: Hashable, Sendable {
        public var achievement: Achievement
        /// What is left, in the ladder's unit (seconds for Time Read).
        public var left: Double
        public var step: Double

        public init(achievement: Achievement, left: Double, step: Double) {
            self.achievement = achievement
            self.left = left
            self.step = step
        }

        /// Only the ladders reading today moves: time, chapters and pages.
        /// Days in a Row is the longest run, which the streak part already
        /// covers, and Series Finished needs the series list.
        static let ladders: [Achievement] = [.timeRead, .chapters, .pages]

        public var text: String {
            switch achievement {
            case .timeRead:
                let hours = Int((left / 3600).rounded(.up))
                return "\(hours) hr to \(Int(step / 3600).formatted()) hours"
            case .chapters:
                let n = Int(left.rounded(.up))
                return "\(n) \(n == 1 ? "chapter" : "chapters") to \(Int(step).formatted())"
            case .pages:
                let n = Int(left.rounded(.up))
                return "\(n.formatted()) \(n == 1 ? "page" : "pages") to \(Int(step).formatted())"
            case .streak, .seriesFinished:
                return ""
            }
        }

        /// The ladder closest to its next step, once it is within 10% of it.
        static func closest(in ladders: [AchievementProgress]) -> Nudge? {
            ladders.filter { Self.ladders.contains($0.achievement) }
                .compactMap { p -> (Nudge, Double)? in
                    guard let next = p.next, p.value >= next * 0.9 else { return nil }
                    return (Nudge(achievement: p.achievement, left: next - p.value, step: next), p.value / next)
                }
                .max { $0.1 < $1.1 }?.0
        }
    }

    public init(daily: DailyGoalProgress?, todayMinutes: Int, streak: Int, nudge: Nudge? = nil) {
        self.daily = daily
        self.todayMinutes = todayMinutes
        self.streak = streak
        self.nudge = nudge
    }

    /// The row's parts, in order: "12 of 30 min today" (or "12 min today"
    /// without a goal, left out under a minute), "5-day streak" (from two
    /// days) and the nudge, "12 chapters to 500". Empty when there is nothing to show, and then Home
    /// leaves the row out.
    public var parts: [String] {
        var parts: [String] = []
        if let daily {
            parts.append("\(daily.minutes) of \(daily.goal) min today")
        } else if todayMinutes > 0 {
            parts.append("\(todayMinutes) min today")
        }
        if streak > 1 { parts.append("\(streak)-day streak") }
        if let nudge { parts.append(nudge.text) }
        return parts
    }
}

public extension AppState {
    /// Home's At a Glance row for the profile. `includesGoal` and
    /// `includesNudge` are false while Goals or Achievements are locked.
    func homeGlance(profile: UUID, includesGoal: Bool, includesNudge: Bool = false, now: Date = Date(),
                    calendar: Calendar = .current) -> HomeGlance {
        let activity = profileData[profile.uuidString]?.activity
        let seconds = activity?.days(from: now, through: now, calendar: calendar).first?.reading.seconds ?? 0
        return HomeGlance(daily: includesGoal ? dailyGoalProgress(profile: profile, now: now, calendar: calendar) : nil,
                          todayMinutes: Int(seconds / 60),
                          streak: activity?.streak(today: now, calendar: calendar) ?? 0,
                          nudge: includesNudge && activity != nil
                              ? HomeGlance.Nudge.closest(in: achievements(profile: profile, seriesFinished: 0, calendar: calendar))
                              : nil)
    }
}
