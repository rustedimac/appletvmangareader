import Foundation

/// How far back Settings > Clear History & Stats reaches.
public enum ClearRange: String, CaseIterable, Identifiable, Sendable {
    case lastHour, today, lastSevenDays, lastThirtyDays, allTime

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lastHour: "Last Hour"
        case .today: "Today"
        case .lastSevenDays: "Last 7 Days"
        case .lastThirtyDays: "Last 30 Days"
        case .allTime: "All Time"
        }
    }

    /// The first moment the range covers; nil for All Time. The day ranges
    /// start at local midnight and count today, like the Stats range tabs.
    public func start(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .lastHour: return now.addingTimeInterval(-3600)
        case .today: return today
        case .lastSevenDays: return calendar.date(byAdding: .day, value: -6, to: today)
        case .lastThirtyDays: return calendar.date(byAdding: .day, value: -29, to: today)
        case .allTime: return nil
        }
    }
}

/// What Clear History & Stats clears. Opens with only the History list
/// picked, over All Time.
public struct ClearChoices: Hashable, Sendable {
    public var range: ClearRange
    /// The rows of Collection > History read in the range.
    public var history: Bool
    /// The reading log in the range: time, pages, sittings, and with them
    /// the streak, the charts, Most Read and the genre tally.
    public var readingTime: Bool

    public init(range: ClearRange = .allTime, history: Bool = true, readingTime: Bool = false) {
        self.range = range
        self.history = history
        self.readingTime = readingTime
    }

    /// History and the reading log, over All Time.
    public static let everything = ClearChoices(range: .allTime, history: true, readingTime: true)

    /// Nothing is picked, so there is nothing to clear.
    public var isEmpty: Bool { !history && !readingTime }

    /// What the confirmation says is lost: "History list and reading time
    /// from the last 7 days", or just "History list" over All Time. Empty
    /// when nothing is picked.
    public var summary: String {
        let what = [history ? "History list" : nil, readingTime ? "reading time" : nil].compactMap { $0 }
        guard !what.isEmpty else { return "" }
        let when = switch range {
        case .lastHour: "from the last hour"
        case .today: "from today"
        case .lastSevenDays: "from the last 7 days"
        case .lastThirtyDays: "from the last 30 days"
        case .allTime: ""
        }
        return what.joined(separator: " and ") + (when.isEmpty ? "" : " " + when)
    }
}

public extension AppState {
    /// Settings > Clear History & Stats: clears what `choices` picks for
    /// the profile, back to the start of its range. Progress, read state,
    /// favorites and bookmarks stay.
    ///
    /// - History over All Time moves the clear date to now; over a shorter
    ///   range each series read since the range began leaves History until
    ///   it's read again (`hiddenFromHistory`).
    /// - Reading time over All Time empties the log; over a day range it
    ///   drops those days; over Last Hour it drops the sittings that began
    ///   in the hour, trims one under way, and takes their time, pages and chapters off their
    ///   days.
    mutating func clearHistoryAndStats(profile: UUID, choices: ClearChoices = .everything,
                                       now: Date = Date(), calendar: Calendar = .current) {
        guard !choices.isEmpty else { return }
        let start = choices.range.start(now: now, calendar: calendar)
        mutateData(profile) { data in
            var activity = data.activity ?? ReadingActivity()
            if choices.history {
                if let start {
                    for (key, progress) in data.progress where progress.updatedAt >= start && progress.updatedAt <= now {
                        activity.hiddenFromHistory[key] = now
                    }
                } else {
                    activity.hiddenFromHistory = [:]
                    activity.historyClearedAt = now
                }
            }
            if choices.readingTime {
                if let start {
                    activity.removeReading(from: start, through: now, wholeDays: choices.range != .lastHour, calendar: calendar)
                } else {
                    activity.days = [:]
                    activity.sessions = [:]
                    activity.seriesKeys = []
                }
            }
            data.activity = activity
        }
    }
}

extension ReadingActivity {
    /// Takes the reading from `start` through `end` out of the log. With
    /// `wholeDays`, every day from `start`'s on is dropped. Without, only
    /// the reading after `start`: a sitting that began after it goes
    /// whole, and one that was under way keeps its share from before
    /// `start` (time and pages in proportion, since a sitting doesn't say
    /// when inside it each page was read). What goes comes off the
    /// device's day, and a day left with nothing is dropped. Reading that
    /// has no sitting (chapters finished in a book) stays in that case.
    /// A sitting's clock minute (hour × 60 + minute) on `day` as a date.
    static func clock(_ minute: Int, on day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
            ?? day.addingTimeInterval(Double(minute) * 60)
    }

    mutating func removeReading(from start: Date, through end: Date, wholeDays: Bool, calendar: Calendar = .current) {
        if wholeDays {
            let first = Self.dayKey(for: start, calendar: calendar)
            days = days.filter { $0.key < first }
            sessions = sessions.filter { $0.key < first }
            return
        }
        for key in Set([Self.dayKey(for: start, calendar: calendar), Self.dayKey(for: end, calendar: calendar)]) {
            guard let day = Self.date(fromDayKey: key, calendar: calendar), let devices = sessions[key] else { continue }
            for (device, list) in devices {
                var kept: [ReadingSession] = []
                var gone = ReadingDay.zero
                for session in list {
                    // A sitting's end is the minute of its last page turn,
                    // so it counts as lasting through that minute.
                    // Clock minutes, so through the calendar: on a daylight
                    // saving day they aren't minutes since midnight.
                    let began = Self.clock(session.start, on: day, calendar: calendar)
                    let ended = Self.clock(session.end, on: day, calendar: calendar).addingTimeInterval(60)
                    if ended <= start {
                        kept.append(session)
                    } else if began >= start {
                        gone.seconds += session.seconds
                        gone.pages += session.pages
                        gone.chapters += session.chapters
                    } else {
                        let share = start.timeIntervalSince(began) / ended.timeIntervalSince(began)
                        var before = session
                        let clock = calendar.dateComponents([.hour, .minute], from: start)
                        before.end = max(session.start, (clock.hour ?? 0) * 60 + (clock.minute ?? 0) - 1)
                        before.seconds = session.seconds * share
                        before.pages = Int(Double(session.pages) * share)
                        before.chapters = Int(Double(session.chapters) * share)
                        before.metres = session.metres * share
                        before.text = BookText(words: Int(Double(session.text.words) * share),
                                               characters: Int(Double(session.text.characters) * share))
                        gone.seconds += session.seconds - before.seconds
                        gone.pages += session.pages - before.pages
                        gone.chapters += session.chapters - before.chapters
                        kept.append(before)
                    }
                }
                guard kept != list else { continue }
                sessions[key]?[device] = kept.isEmpty ? nil : kept
                var left = days[key]?[device] ?? .zero
                left.seconds = max(left.seconds - gone.seconds, 0)
                left.pages = max(left.pages - gone.pages, 0)
                left.chapters = max(left.chapters - gone.chapters, 0)
                days[key]?[device] = left.isEmpty ? nil : left
            }
            if sessions[key]?.isEmpty == true { sessions[key] = nil }
            if days[key]?.isEmpty == true { days[key] = nil }
        }
    }
}
