import Foundation

/// What the Reading Today widget shows (docs/COLLECTION.md, "Reading Today
/// widget"), written by the app and read by the widget extension, which
/// compiles this file itself. Numbers only: no series, no covers.
public struct StatsWidgetSnapshot: Codable, Hashable, Sendable {
    /// The numbers from `start` until the next day's.
    public struct Day: Codable, Hashable, Sendable {
        public var start: Date
        /// Whole minutes read that day.
        public var minutes: Int
        /// The daily goal in minutes; nil without one.
        public var goal: Int?
        public var streak: Int

        public init(start: Date, minutes: Int, goal: Int?, streak: Int) {
            self.start = start
            self.minutes = minutes
            self.goal = goal
            self.streak = streak
        }
    }

    /// Now, then the days ahead if nothing more is read, so the widget turns
    /// over at midnight without the app. Empty when Stats has nothing to show
    /// outside the app (a guest session, Show Stats off).
    public var days: [Day]

    public init(days: [Day] = []) { self.days = days }

    public static let kind = "ReadingToday"
    /// Opens Collection > Stats.
    public static let link = URL(string: "atoreader://stats")!
    private static let key = "StatsWidgetSnapshot"

    /// The one the app saved last; nil before the first, or without the App Group.
    public static func load() -> StatsWidgetSnapshot? {
        guard AppGroup.containerURL != nil,
              let data = UserDefaults(suiteName: AppGroup.identifier)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(StatsWidgetSnapshot.self, from: data)
    }

    /// Whether anything new was saved.
    public func save() -> Bool {
        guard AppGroup.containerURL != nil, self != Self.load(), let data = try? JSONEncoder().encode(self) else { return false }
        UserDefaults(suiteName: AppGroup.identifier)?.set(data, forKey: Self.key)
        return true
    }
}
