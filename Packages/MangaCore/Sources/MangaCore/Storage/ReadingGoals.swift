import Foundation

/// A profile's reading goals and rest days (Collection > Stats). All are off
/// until the profile sets them; a goal is never set by the app.
public struct ReadingGoals: Codable, Hashable, Sendable {
    /// Minutes to read a day; nil = no daily goal.
    public var dailyMinutes: Int?
    /// Chapters to read in a calendar year; nil = no yearly goal.
    public var yearlyChapters: Int?
    /// Pages a day in series their server says are in Japanese; nil = no
    /// Japanese goal.
    public var japanesePages: Int?
    /// Days a calendar week that may pass without reading before a streak
    /// ends; nil = none.
    public var restDays: Int?

    public static let dailyChoices = [5, 10, 15, 20, 30, 45, 60, 90, 120]
    public static let yearlyChoices = [50, 100, 200, 300, 500, 750, 1000, 1500, 2000]
    public static let japaneseChoices = [5, 10, 20, 30, 50, 100, 200]
    public static let restChoices = [1, 2]

    public init(dailyMinutes: Int? = nil, yearlyChapters: Int? = nil, japanesePages: Int? = nil, restDays: Int? = nil) {
        self.dailyMinutes = dailyMinutes
        self.yearlyChapters = yearlyChapters
        self.japanesePages = japanesePages
        self.restDays = restDays
    }

    /// Whether no goal is set.
    public var isEmpty: Bool { dailyMinutes == nil && yearlyChapters == nil && japanesePages == nil }

    private enum CodingKeys: String, CodingKey { case dailyMinutes, yearlyChapters, japanesePages, restDays }

    // A value this build can't read, or one out of range, means off.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dailyMinutes = (c.tolerant(.dailyMinutes) as Int?).flatMap { $0 > 0 ? $0 : nil }
        yearlyChapters = (c.tolerant(.yearlyChapters) as Int?).flatMap { $0 > 0 ? $0 : nil }
        japanesePages = (c.tolerant(.japanesePages) as Int?).flatMap { $0 > 0 ? $0 : nil }
        restDays = (c.tolerant(.restDays) as Int?).flatMap { Self.restChoices.contains($0) ? $0 : nil }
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
    /// Whether a week needs at most three times what an even pace asks.
    public var isWithinReach: Bool { (perWeekToReach ?? 0) * 52 <= max(goal, 52) * 3 }
}

public extension AppState {
    func goals(profile: UUID) -> ReadingGoals {
        profileData[profile.uuidString]?.goals ?? ReadingGoals()
    }

    mutating func setGoals(_ goals: ReadingGoals, profile: UUID) {
        mutateData(profile) { $0.goals = goals == ReadingGoals() ? nil : goals }
    }

    /// Today's minutes against the daily goal; nil without one.
    func dailyGoalProgress(profile: UUID, now: Date = Date(), calendar: Calendar = .current) -> DailyGoalProgress? {
        guard let goal = goals(profile: profile).dailyMinutes else { return nil }
        let today = statsActivity(profile: profile)?
            .days(from: now, through: now, calendar: calendar).first?.reading.seconds ?? 0
        return DailyGoalProgress(minutes: Int(today / 60), goal: goal)
    }

    /// This calendar year's chapters against the yearly goal; nil without one.
    func yearlyGoalPace(profile: UUID, now: Date = Date(), calendar: Calendar = .current) -> YearlyGoalPace? {
        guard let goal = goals(profile: profile).yearlyChapters,
              let year = calendar.dateInterval(of: .year, for: now) else { return nil }
        let today = calendar.startOfDay(for: now)
        let chapters = statsActivity(profile: profile)?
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

/// The yearly goal over the calendar year so far: chapters finished by the
/// end of each day, for the path chart on Stats > More Stats > Goals.
public struct YearlyGoalPath: Hashable, Sendable {
    public struct Point: Hashable, Sendable {
        public var day: Date
        /// Chapters finished from the year's first day through `day`.
        public var chapters: Int
    }

    public var goal: Int
    /// The year's first day and the first day of the next year.
    public var year: DateInterval
    /// One per day from the year's first day through today.
    public var points: [Point]
}

/// How many days of one week met the daily goal.
public struct DailyGoalWeek: Hashable, Sendable {
    /// The week's first day (the calendar's first weekday).
    public var start: Date
    public var daysMet: Int
}

public extension AppState {
    /// This calendar year's chapters, day by day; nil without a yearly goal.
    func yearlyGoalPath(profile: UUID, now: Date = Date(), calendar: Calendar = .current) -> YearlyGoalPath? {
        guard let goal = goals(profile: profile).yearlyChapters,
              let year = calendar.dateInterval(of: .year, for: now) else { return nil }
        let days = statsActivity(profile: profile)?
            .days(from: year.start, through: now, calendar: calendar) ?? []
        var total = 0
        let points = days.map { day -> YearlyGoalPath.Point in
            total += day.reading.chapters
            return YearlyGoalPath.Point(day: day.day, chapters: total)
        }
        return YearlyGoalPath(goal: goal, year: year, points: points)
    }

    /// The last `weeks` calendar weeks, oldest first, this one last (so far),
    /// with how many of their days reached the daily goal; nil without one.
    func dailyGoalWeeks(profile: UUID, weeks: Int = 8, now: Date = Date(),
                        calendar: Calendar = .current) -> [DailyGoalWeek]? {
        guard let goal = goals(profile: profile).dailyMinutes,
              let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let first = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: thisWeek) else { return nil }
        let days = statsActivity(profile: profile)?.days(from: first, through: now, calendar: calendar) ?? []
        return (0..<weeks).compactMap { index in
            guard let week = calendar.date(byAdding: .weekOfYear, value: index, to: first),
                  let next = calendar.date(byAdding: .day, value: 7, to: week) else { return nil }
            // `first` can be at 01:00, where the clock went forward at midnight.
            let start = calendar.startOfDay(for: week), end = calendar.startOfDay(for: next)
            let met = days.filter { $0.day >= start && $0.day < end && $0.reading.seconds >= Double(goal * 60) }.count
            return DailyGoalWeek(start: start, daysMet: met)
        }
    }
}
