import Foundation

/// Settings > Notifications (docs/COLLECTION.md, "Notifications"): new
/// chapters of favorites as one notification per series, or one grouped
/// notification at set times. Kept on this device, like iOS's own
/// permission to notify.
public struct ChapterNotificationSettings: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case arrive, times, hours

        public var title: String {
            switch self {
            case .arrive: "As They Arrive"
            case .times: "At Set Times"
            case .hours: "Every Few Hours"
            }
        }
    }

    public static let maxTimes = 4
    public static let hourChoices = [2, 3, 4, 6]
    public static let everyDay = Set(1...7)
    public static let weekdays = Set(2...6)
    public static let weekends: Set<Int> = [1, 7]

    public var isOn = false
    public var mode = Mode.times
    /// `Calendar` weekdays, 1 is Sunday; never empty.
    public var days = everyDay
    /// Minutes after midnight; never empty.
    public var times = [20 * 60]
    public var everyHours = 4
    public var from = 8 * 60
    /// Earlier than `from`: runs past midnight.
    public var until = 20 * 60

    public init() {}

    private enum CodingKeys: String, CodingKey { case isOn, mode, days, times, everyHours, from, until }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let standard = ChapterNotificationSettings()
        isOn = c.tolerant(.isOn, default: false)
        mode = c.tolerant(.mode, default: standard.mode)
        days = Set(c.tolerantArray(.days)).intersection(Self.everyDay)
        if days.isEmpty { days = standard.days }
        times = Array(c.tolerantArray(.times).filter(Self.isTime).prefix(Self.maxTimes))
        if times.isEmpty { times = standard.times }
        everyHours = c.tolerant(.everyHours, default: standard.everyHours)
        if !Self.hourChoices.contains(everyHours) { everyHours = standard.everyHours }
        from = c.tolerant(.from, default: standard.from)
        until = c.tolerant(.until, default: standard.until)
        if !Self.isTime(from) || !Self.isTime(until) { (from, until) = (standard.from, standard.until) }
    }

    private static func isTime(_ minutes: Int) -> Bool { (0..<1440).contains(minutes) }

    /// The minutes of a day it sends at. Past midnight they belong to the
    /// day they fall on.
    var slots: [Int] {
        guard mode == .hours else { return Array(Set(times)).sorted() }
        let end = until < from ? until + 1440 : until
        return Set(stride(from: from, through: end, by: everyHours * 60).map { $0 % 1440 }).sorted()
    }

    /// The next time a grouped notification is sent, nil when none is.
    public func nextSend(after now: Date, calendar: Calendar = .current) -> Date? {
        guard isOn, mode != .arrive else { return nil }
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  days.contains(calendar.component(.weekday, from: day)) else { continue }
            for slot in slots {
                if let at = calendar.date(bySettingHour: slot / 60, minute: slot % 60, second: 0, of: day), at > now {
                    return at
                }
            }
        }
        return nil
    }

    /// "Every Day", "Weekdays", "Sunday" or "Mon, Wed, Fri" (Monday first).
    public var daysTitle: String {
        switch days {
        case Self.everyDay: return "Every Day"
        case Self.weekdays: return "Weekdays"
        case Self.weekends: return "Weekends"
        default:
            if days.count == 1, let day = days.first { return Self.dayName(day) }
            return Self.mondayFirst.filter(days.contains).map { String(Self.dayName($0).prefix(3)) }.joined(separator: ", ")
        }
    }

    public static let mondayFirst = [2, 3, 4, 5, 6, 7, 1]

    public static func dayName(_ weekday: Int) -> String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][weekday - 1]
    }

    /// Adds or takes out a day; the last one stays.
    public mutating func toggle(day: Int) {
        if !days.contains(day) { days.insert(day) } else if days.count > 1 { days.remove(day) }
    }

    /// Another time, at an hour that isn't taken.
    public mutating func addTime() {
        guard times.count < Self.maxTimes,
              let free = [8, 12, 20, 22, 17].map({ $0 * 60 }).first(where: { !times.contains($0) }) else { return }
        times.append(free)
    }
}

/// What a notification says.
public struct ChapterNotification: Equatable, Sendable {
    public var title: String
    public var body: String
    /// "9 new chapters in 6 series", over the list.
    public var headline: String
    /// The series in it, newest arrival first.
    public var rows: [FavoriteUpdate]

    /// Nil when nothing is new. Without `names` (the profile waits for its
    /// PIN) it only counts.
    init?(_ rows: [FavoriteUpdate], names: Bool) {
        guard let first = rows.first else { return nil }
        self.rows = rows
        let count = rows.reduce(0) { $0 + $1.chapters.count }
        let chapters = count == 1 ? "1 new chapter" : "\(count.formatted()) new chapters"
        if rows.count == 1 {
            headline = chapters
            title = names ? first.series.title : chapters
            body = names ? first.summaryLine : "In one of your favorites"
            return
        }
        headline = "\(chapters) in \(rows.count.formatted()) series"
        title = headline
        let titles = rows.map(\.series.title)
        body = if !names { "In your favorites" }
            else if titles.count > 3 { titles.prefix(2).joined(separator: ", ") + " and \(titles.count - 2) more" }
            else { titles.dropLast().joined(separator: ", ") + " and " + titles[titles.count - 1] }
    }
}

/// What this device has seen and announced, per profile. It stays on the
/// device: favorites sync, and another device's check must not use up this
/// one's notification.
public struct ChapterNotificationLedger: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        /// When this device first saw each new chapter, by series and
        /// chapter id. A chapter found after a notification went out is in
        /// the next one, whatever its date on the server.
        var seen: [String: Date] = [:]
        /// Chapters seen up to here have been announced.
        var announced: Date
        /// When the waiting notification goes out.
        var next: Date?
    }

    /// By profile id.
    var profiles: [String: Entry] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey { case profiles }

    public init(from decoder: Decoder) throws {
        profiles = try decoder.container(keyedBy: CodingKeys.self).tolerantDictionary(.profiles)
    }

    public struct Plan: Equatable, Sendable {
        /// To send at once: one per series.
        public var now: [ChapterNotification] = []
        /// The grouped one that replaces the one waiting, and its time.
        /// Nil: nothing should wait.
        public var next: ChapterNotification?
        public var nextAt: Date?
        /// What it holds was found after this.
        public var since: Date?
    }

    public mutating func removeProfile(_ profile: UUID) { profiles[profile.uuidString] = nil }

    /// A server was removed: its chapters go. Returns the profiles that had
    /// some: the notification waiting for them may name its series, so it has
    /// to go too, and what else was in it is found again at their next check.
    public mutating func removeServer(_ id: UUID, now: Date = Date()) -> [UUID] {
        var named: [UUID] = []
        for (key, var entry) in profiles {
            let seen = entry.seen.filter { !$0.key.hasPrefix(id.uuidString + "|") }
            guard seen.count < entry.seen.count else { continue }
            entry.seen = seen
            if let sent = entry.next, sent <= now { entry.announced = sent }
            entry.next = nil
            profiles[key] = entry
            if let profile = UUID(uuidString: key) { named.append(profile) }
        }
        return named
    }

    /// After a check: what to send now and what should wait. `updates` are
    /// the profile's new unread chapters. The first call for a profile only
    /// records them, so turning notifications on announces nothing old.
    /// `unknown` are from a server that hasn't said which series it hides:
    /// left out, and found again at a later check.
    public mutating func plan(_ updates: [FavoriteUpdate], unknown: [FavoriteUpdate] = [],
                              settings: ChapterNotificationSettings, profile: UUID, names: Bool = true,
                              now: Date = Date(), calendar: Calendar = .current) -> Plan {
        guard settings.isOn else {
            profiles = [:]
            return Plan()
        }
        func key(_ row: FavoriteUpdate, _ item: FavoriteUpdates.Item) -> String { row.series.ref.storageKey + "|" + item.id }
        let isFirst = profiles[profile.uuidString] == nil
        var entry = profiles[profile.uuidString] ?? Entry(announced: now)
        if let sent = entry.next, sent <= now { entry.announced = sent }

        func keys(_ rows: [FavoriteUpdate]) -> Set<String> { Set(rows.flatMap { row in row.chapters.map { key(row, $0) } }) }
        var current = keys(updates)
        for id in keys(unknown) {
            if isFirst || (entry.seen[id] ?? .distantFuture) <= entry.announced {
                current.insert(id)
            } else {
                entry.seen[id] = nil
            }
        }
        for id in current where entry.seen[id] == nil { entry.seen[id] = now }
        // A chapter that is gone from the list may come back unread.
        entry.seen = entry.seen.filter { current.contains($0.key) || now.timeIntervalSince($0.value) < FavoriteUpdates.window }

        let waiting: [FavoriteUpdate] = updates.compactMap { row in
            var row = row
            row.chapters = row.chapters.filter { (entry.seen[key(row, $0)] ?? now) > entry.announced }
            return row.chapters.isEmpty ? nil : row
        }
        var plan = Plan()
        if settings.mode == .arrive {
            plan.now = waiting.compactMap { ChapterNotification([$0], names: names) }
            entry.announced = now
        } else {
            plan.next = ChapterNotification(waiting, names: names)
            if plan.next != nil {
                plan.nextAt = settings.nextSend(after: now, calendar: calendar)
                plan.since = entry.announced
            }
        }
        entry.next = settings.nextSend(after: now, calendar: calendar)
        profiles[profile.uuidString] = entry
        return plan
    }
}
