import Foundation

/// A ladder on Collection > Stats > More Stats > Achievements: steps of one
/// all-time number, each with the day the reading log reached it. Worked
/// out from the log each time; nothing is saved.
public enum Achievement: String, CaseIterable, Identifiable, Sendable {
    /// Hours read, from the day totals.
    case timeRead
    /// Chapters finished, from the day totals.
    case chapters
    /// Pages read, from the day totals.
    case pages
    /// The longest run of days in a row with reading.
    case streak
    /// Series with every chapter read (`SeriesStates.finished`). Read
    /// state has no dates, so its steps have none.
    case seriesFinished

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .timeRead: return "Time Read"
        case .chapters: return "Chapters Finished"
        case .pages: return "Pages Read"
        case .streak: return "Days in a Row"
        case .seriesFinished: return "Series Finished"
        }
    }

    /// The steps, lowest first: seconds for `timeRead`, days for `streak`,
    /// otherwise a count.
    public var steps: [Double] {
        switch self {
        case .timeRead: return [1, 10, 50, 100, 500].map { $0 * 3600 }
        case .chapters: return [10, 100, 500, 1000]
        case .pages: return [1000, 10000, 100_000]
        case .streak: return [7, 30, 100]
        case .seriesFinished: return [1, 10, 50]
        }
    }
}

/// One ladder: where the log stands and when each step was reached.
public struct AchievementProgress: Hashable, Identifiable, Sendable {
    public var achievement: Achievement
    /// Seconds for `timeRead`, days for `streak`, otherwise a count.
    public var value: Double
    /// Step → the day it was reached, for the steps reached on a known day.
    public var reachedOn: [Double: Date]

    public var id: String { achievement.rawValue }
    /// The steps reached so far.
    public var reached: [Double] { achievement.steps.filter { value >= $0 } }
    /// The first step not reached yet; nil once the ladder is done.
    public var next: Double? { achievement.steps.first { value < $0 } }
}

public extension ReadingActivity {
    /// Every ladder, in `Achievement.allCases` order. Time, chapters and
    /// pages are the day totals, so they count all reading, like Stats'
    /// own totals.
    func achievements(seriesFinished: Int, calendar: Calendar = .current) -> [AchievementProgress] {
        var total = ReadingDay.zero
        var run = 0, longest = 0
        var previous: Date?
        var reachedOn: [Achievement: [Double: Date]] = [:]
        // "yyyy-MM-dd" sorts in date order.
        for key in days.keys.sorted() {
            let day = day(key)
            guard !day.isEmpty, let date = Self.date(fromDayKey: key, calendar: calendar) else { continue }
            total = total + day
            let next = previous.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            // By day: the one before may have started at 01:00 (a clock change).
            run = next.map { calendar.isDate($0, inSameDayAs: date) } == true ? run + 1 : 1
            previous = date
            longest = max(longest, run)
            for (achievement, value) in Self.values(total, longest: longest) {
                for step in achievement.steps where value >= step && reachedOn[achievement]?[step] == nil {
                    reachedOn[achievement, default: [:]][step] = date
                }
            }
        }
        var values = Self.values(total, longest: longest)
        values[.seriesFinished] = Double(seriesFinished)
        return Achievement.allCases.map {
            AchievementProgress(achievement: $0, value: values[$0] ?? 0, reachedOn: reachedOn[$0] ?? [:])
        }
    }
}

private extension ReadingActivity {
    static func values(_ total: ReadingDay, longest: Int) -> [Achievement: Double] {
        [.timeRead: total.seconds, .chapters: Double(total.chapters), .pages: Double(total.pages),
         .streak: Double(longest)]
    }
}

public extension AppState {
    /// The profile's achievement ladders. `seriesFinished` comes from
    /// `seriesStates`, which counts only series it can see by name.
    func achievements(profile: UUID, seriesFinished: Int, calendar: Calendar = .current) -> [AchievementProgress] {
        (profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: ""))
            .achievements(seriesFinished: seriesFinished, calendar: calendar)
    }
}
