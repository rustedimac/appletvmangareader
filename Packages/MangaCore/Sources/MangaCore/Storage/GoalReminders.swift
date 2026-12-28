import Foundation

/// One reminder of the daily goal (Settings > Reading Goals).
public struct GoalReminder: Hashable, Sendable {
    /// Days in a row it comes without the app being opened, then no more.
    public static let days = 3

    public var date: Date
    public var body: String
}

public extension AppState {
    /// The reminders to hand to iOS as the app leaves the screen: at
    /// `minutes` past midnight for `GoalReminder.days` days, today only
    /// while the goal isn't reached and the time hasn't passed. Reading
    /// happens in the app, so what today's says still holds when it comes.
    /// None without a daily goal, or while Stats is off or paused.
    func goalReminders(profile: UUID, at minutes: Int, now: Date = Date(), calendar: Calendar = .current) -> [GoalReminder] {
        let stats = statsPreferences(profile: profile)
        guard !stats.hidesSection, !stats.pausesRecording,
              let today = dailyGoalProgress(profile: profile, now: now, calendar: calendar) else { return [] }
        return (0..<GoalReminder.days).compactMap { offset in
            guard !(offset == 0 && today.isMet),
                  let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                  date > now else { return nil }
            let read = offset == 0 ? today.minutes : 0
            let left = today.goal - read
            return GoalReminder(date: date, body: read == 0 ? "\(left) minutes of reading today."
                                : "\(left) \(left == 1 ? "minute" : "minutes") left. You've read \(read) of \(today.goal) today.")
        }
    }
}
