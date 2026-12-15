import Foundation

/// A profile's reading goals (Collection > Stats). Both are off until the
/// profile sets them; a goal is never set by the app.
public struct ReadingGoals: Codable, Hashable, Sendable {
    /// Minutes to read a day; nil = no daily goal.
    public var dailyMinutes: Int?
    /// Chapters to read in a calendar year; nil = no yearly goal.
    public var yearlyChapters: Int?

    public static let dailyChoices = [5, 10, 15, 20, 30, 45, 60, 90, 120]
    public static let yearlyChoices = [50, 100, 200, 300, 500, 750, 1000, 1500, 2000]

    public init(dailyMinutes: Int? = nil, yearlyChapters: Int? = nil) {
        self.dailyMinutes = dailyMinutes
        self.yearlyChapters = yearlyChapters
    }

    public var isEmpty: Bool { dailyMinutes == nil && yearlyChapters == nil }

    private enum CodingKeys: String, CodingKey { case dailyMinutes, yearlyChapters }

    // A value this build can't read, or one below 1, means no goal.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dailyMinutes = (c.tolerant(.dailyMinutes) as Int?).flatMap { $0 > 0 ? $0 : nil }
        yearlyChapters = (c.tolerant(.yearlyChapters) as Int?).flatMap { $0 > 0 ? $0 : nil }
    }
}

/// Today against the daily goal.
public struct DailyGoalProgress: Hashable, Sendable {
    public var minutes: Int
    public var goal: Int
    /// 0...1 for the ring.
    public var fraction: Double { goal > 0 ? min(1, Double(minutes) / Double(goal)) : 0 }
    public var isMet: Bool { minutes >= goal }
}

/// The year so far against the yearly goal.
public struct YearlyGoalPace: Hashable, Sendable {
    public var chapters: Int
    public var goal: Int
    /// Chapters read by today when reading the same number every day.
    public var onPace: Int
    /// More chapters a week, from today, that reach the goal by the end
    /// of the year; nil when it is reached or the year ends today.
    public var perWeekToReach: Int?

    public var fraction: Double { goal > 0 ? min(1, Double(chapters) / Double(goal)) : 0 }
    public var paceFraction: Double { goal > 0 ? min(1, Double(onPace) / Double(goal)) : 0 }
    public var isMet: Bool { chapters >= goal }
    /// Chapters behind the even pace; 0 when on or ahead of it.
    public var behind: Int { max(0, onPace - chapters) }
}

public extension AppState {
    func goals(profile: UUID) -> ReadingGoals {
        profileData[profile.uuidString]?.goals ?? ReadingGoals()
    }

    mutating func setGoals(_ goals: ReadingGoals, profile: UUID) {
        mutateData(profile) { $0.goals = goals.isEmpty ? nil : goals }
    }

    /// Today's minutes against the daily goal; nil without one.
    func dailyGoalProgress(profile: UUID, now: Date = Date(), calendar: Calendar = .current) -> DailyGoalProgress? {
        guard let goal = goals(profile: profile).dailyMinutes else { return nil }
        let today = profileData[profile.uuidString]?.activity?
            .days(from: now, through: now, calendar: calendar).first?.reading.seconds ?? 0
        return DailyGoalProgress(minutes: Int(today / 60), goal: goal)
    }

    /// This calendar year's chapters against the yearly goal; nil without one.
    func yearlyGoalPace(profile: UUID, now: Date = Date(), calendar: Calendar = .current) -> YearlyGoalPace? {
        guard let goal = goals(profile: profile).yearlyChapters,
              let year = calendar.dateInterval(of: .year, for: now) else { return nil }
        let today = calendar.startOfDay(for: now)
        let chapters = profileData[profile.uuidString]?.activity?
            .days(from: year.start, through: today, calendar: calendar).reduce(0) { $0 + $1.reading.chapters } ?? 0
        let length = max(1, calendar.dateComponents([.day], from: year.start, to: year.end).day ?? 365)
        let passed = (calendar.dateComponents([.day], from: year.start, to: today).day ?? 0) + 1
        let left = length - passed
        let perWeek = chapters < goal && left > 0
            ? Int((Double(goal - chapters) * 7 / Double(left)).rounded(.up)) : nil
        return YearlyGoalPace(chapters: chapters, goal: goal,
                              onPace: Int((Double(goal) * Double(passed) / Double(length)).rounded(.down)),
                              perWeekToReach: perWeek)
    }
}
