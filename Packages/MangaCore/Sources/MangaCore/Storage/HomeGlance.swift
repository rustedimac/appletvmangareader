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

        // Only the ladders reading today moves: time, chapters and pages.
        // Days in a Row is the longest run, which the streak part already
        // covers, and Series Finished needs the series list.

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

        /// The ladder closest to its next step, once it is within 10% of it,
        /// from the log's all-time total (what the ladders count).
        static func closest(to total: ReadingDay) -> Nudge? {
            let values: [(Achievement, Double)] = [(.timeRead, total.seconds), (.chapters, Double(total.chapters)),
                                                   (.pages, Double(total.pages))]
            return values.compactMap { achievement, value -> (Nudge, Double)? in
                guard let next = achievement.steps.first(where: { value < $0 }), value >= next * 0.9 else { return nil }
                return (Nudge(achievement: achievement, left: next - value, step: next), value / next)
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
        let activity = statsActivity(profile: profile)
        let seconds = activity?.days(from: now, through: now, calendar: calendar).first?.reading.seconds ?? 0
        return HomeGlance(daily: includesGoal ? dailyGoalProgress(profile: profile, now: now, calendar: calendar) : nil,
                          todayMinutes: Int(seconds / 60),
                          streak: activity?.streak(today: now, restDays: goals(profile: profile).restDays ?? 0,
                                                   calendar: calendar) ?? 0,
                          nudge: includesNudge ? activity.flatMap { HomeGlance.Nudge.closest(to: $0.total) } : nil)
    }

    /// The Home Screen widget's numbers: today, tomorrow (nothing read yet,
    /// the streak still standing) and the days after until the streak is gone:
    /// one, and with rest days as many as the end of a week and the start of
    /// the next can hold.
    func statsWidget(profile: UUID, includesGoal: Bool, now: Date = Date(),
                     calendar: Calendar = .current) -> StatsWidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let rest = goals(profile: profile).restDays ?? 0
        return StatsWidgetSnapshot(days: (0...2 + 2 * rest).compactMap { ahead in
            guard let start = calendar.date(byAdding: .day, value: ahead, to: today) else { return nil }
            let glance = homeGlance(profile: profile, includesGoal: includesGoal, now: start, calendar: calendar)
            return .init(start: start, minutes: glance.todayMinutes, goal: glance.daily?.goal, streak: glance.streak)
        })
    }
}
