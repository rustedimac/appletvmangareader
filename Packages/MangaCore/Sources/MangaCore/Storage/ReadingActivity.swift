import Foundation

/// How much one device read on one day: time with a page on screen,
/// pages turned past and chapters finished.
public struct ReadingDay: Codable, Hashable, Sendable {
    /// Seconds reading. Gaps longer than `ReadingClock.idleLimit` between
    /// page turns count as that limit, so a reader left open doesn't pile
    /// up hours.
    public var seconds: Double
    public var pages: Int
    public var chapters: Int

    public static let zero = ReadingDay()

    public init(seconds: Double = 0, pages: Int = 0, chapters: Int = 0) {
        self.seconds = seconds
        self.pages = pages
        self.chapters = chapters
    }

    public var isEmpty: Bool { seconds <= 0 && pages == 0 && chapters == 0 }

    public static func + (a: ReadingDay, b: ReadingDay) -> ReadingDay {
        ReadingDay(seconds: a.seconds + b.seconds, pages: a.pages + b.pages, chapters: a.chapters + b.chapters)
    }

    private enum CodingKeys: String, CodingKey { case seconds, pages, chapters }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seconds = c.tolerant(.seconds, default: 0)
        pages = c.tolerant(.pages, default: 0)
        chapters = c.tolerant(.chapters, default: 0)
    }
}

/// A profile's reading log and History choices, for the Collection tab's
/// History and Stats (docs/COLLECTION.md). App-only: never sent to a server.
///
/// Days are split by device so iCloud sync and backups merge without
/// conflicts: each device only ever writes its own entries, and a day's
/// total is the sum over devices.
public struct ReadingActivity: Codable, Hashable, Sendable {
    /// This device's key in `days`. Made once per profile on this device;
    /// never synced.
    public var deviceID: String
    /// Day (`ReadingActivity.dayKey`, the local calendar day) → device id →
    /// what that device read that day.
    public var days: [String: [String: ReadingDay]]
    /// Series removed from History (`SeriesRef.storageKey` → when). Reading
    /// the series again afterwards brings it back. Progress is never touched.
    public var hiddenFromHistory: [String: Date]
    /// When History & Stats were last cleared: History leaves out series
    /// last read before it.
    public var historyClearedAt: Date?

    public init(deviceID: String = UUID().uuidString, days: [String: [String: ReadingDay]] = [:],
                hiddenFromHistory: [String: Date] = [:], historyClearedAt: Date? = nil) {
        self.deviceID = deviceID
        self.days = days
        self.hiddenFromHistory = hiddenFromHistory
        self.historyClearedAt = historyClearedAt
    }

    private enum CodingKeys: String, CodingKey { case deviceID, days, hiddenFromHistory, historyClearedAt }

    /// A damaged piece costs only that piece: a day this build can't read
    /// is dropped, the rest of the log stays.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = c.tolerant(.deviceID, default: UUID().uuidString)
        let raw: [String: [String: ReadingDay]] = c.tolerantDictionary(.days)
        days = raw.filter { Self.date(fromDayKey: $0.key) != nil }
        hiddenFromHistory = c.tolerantDictionary(.hiddenFromHistory)
        historyClearedAt = c.tolerant(.historyClearedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviceID, forKey: .deviceID)
        try c.encode(days, forKey: .days)
        if !hiddenFromHistory.isEmpty { try c.encode(hiddenFromHistory, forKey: .hiddenFromHistory) }
        try c.encodeIfPresent(historyClearedAt, forKey: .historyClearedAt)
    }

    /// Two profiles' logs combined (when sync finds they're the same
    /// profile): `a`'s device id, every day entry (the larger where both
    /// hold the same device's day), the later hide and clear dates.
    public static func merged(_ a: ReadingActivity?, _ b: ReadingActivity?) -> ReadingActivity? {
        guard var out = a else { return b }
        guard let b else { return out }
        for (day, devices) in b.days {
            out.days[day, default: [:]].merge(devices) { $0.seconds >= $1.seconds ? $0 : $1 }
        }
        out.hiddenFromHistory.merge(b.hiddenFromHistory) { max($0, $1) }
        out.historyClearedAt = [out.historyClearedAt, b.historyClearedAt].compactMap { $0 }.max()
        return out
    }

    // MARK: Days

    /// "yyyy-MM-dd" in `calendar`'s time zone.
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", d.year ?? 0, d.month ?? 0, d.day ?? 0)
    }

    /// The start of the day a key names, in `calendar`'s time zone.
    public static func date(fromDayKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Adds to this device's entry for the day `at` falls on.
    public mutating func add(_ reading: ReadingDay, at date: Date, calendar: Calendar = .current) {
        guard !reading.isEmpty else { return }
        let key = Self.dayKey(for: date, calendar: calendar)
        let current = days[key]?[deviceID] ?? .zero
        days[key, default: [:]][deviceID] = current + reading
    }

    /// Every device's reading on one day.
    public func day(_ key: String) -> ReadingDay {
        days[key]?.values.reduce(.zero, +) ?? .zero
    }

    /// Everything recorded.
    public var total: ReadingDay {
        days.values.reduce(.zero) { sum, devices in devices.values.reduce(sum, +) }
    }

    /// Days in a row with any reading, ending today (or yesterday, so a
    /// streak isn't broken until a whole day passes without reading).
    public func streak(today: Date = Date(), calendar: Calendar = .current) -> Int {
        var date = calendar.startOfDay(for: today)
        if day(Self.dayKey(for: date, calendar: calendar)).isEmpty {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: date) else { return 0 }
            date = yesterday
        }
        var count = 0
        while !day(Self.dayKey(for: date, calendar: calendar)).isEmpty {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return count
    }

    /// The last `count` days ending with `today`, oldest first, with what was
    /// read each day (zero for days without reading).
    public func recentDays(_ count: Int, today: Date = Date(),
                           calendar: Calendar = .current) -> [(day: Date, reading: ReadingDay)] {
        let start = calendar.startOfDay(for: today)
        return (0..<max(count, 0)).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: start) else { return nil }
            return (date, day(Self.dayKey(for: date, calendar: calendar)))
        }
    }
}

/// Turns the reader's page changes into reading time and pages read. One
/// per open reader; `AppModel` feeds it every page change and stops it when
/// the reader closes or the app leaves the foreground.
public struct ReadingClock: Sendable {
    /// The most one page counts for. Longer means the reader was left open.
    public static let idleLimit: TimeInterval = 120
    /// How long the last page must stay on screen to count as read when
    /// the reader closes on it.
    public static let lastPageMinimum: TimeInterval = 3

    private var last: (chapterID: String, page: Int, at: Date)?

    public init() {}

    public var isRunning: Bool { last != nil }

    /// A page is on screen. Returns the time since the previous change and
    /// whether the previous page was read past.
    public mutating func pageShown(chapterID: String, page: Int, at now: Date = Date()) -> ReadingDay {
        guard let previous = last else {
            last = (chapterID, page, now)
            return .zero
        }
        // The same page again (a re-save): keep timing from its first show.
        guard previous.chapterID != chapterID || previous.page != page else { return .zero }
        last = (chapterID, page, now)
        return ReadingDay(seconds: Self.span(from: previous.at, to: now), pages: 1)
    }

    /// The reader closed or went to the background: counts the page that
    /// was on screen.
    public mutating func stop(at now: Date = Date()) -> ReadingDay {
        guard let previous = last else { return .zero }
        last = nil
        let seconds = Self.span(from: previous.at, to: now)
        return ReadingDay(seconds: seconds, pages: seconds >= Self.lastPageMinimum ? 1 : 0)
    }

    private static func span(from start: Date, to end: Date) -> Double {
        min(max(end.timeIntervalSince(start), 0), idleLimit)
    }
}

public extension AppState {
    /// Adds reading to the profile's log (see `ReadingActivity`).
    mutating func recordReading(_ reading: ReadingDay, profile: UUID, at date: Date = Date(),
                                calendar: Calendar = .current) {
        guard !reading.isEmpty else { return }
        mutateData(profile) { data in
            var activity = data.activity ?? ReadingActivity()
            activity.add(reading, at: date, calendar: calendar)
            data.activity = activity
        }
    }

    /// Whether the profile already counts this chapter as read, so a
    /// progress save that completes it can be counted once.
    func hasRead(_ ref: SeriesRef, chapterID: String, profile: UUID) -> Bool {
        progress(ref, profile: profile)?.readChapterIDs.contains(chapterID) ?? false
    }
}
