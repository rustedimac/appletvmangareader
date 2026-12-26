import Foundation

/// One series in Collection > History.
public struct HistoryEntry: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    /// When this profile last read (or moved its place in) the series.
    public var readAt: Date
    /// Chapters this profile has read in the series.
    public var chaptersRead: Int
    public var id: SeriesRef { series.ref }

    /// Whether the History search finds it: by title, author or the name
    /// of its server.
    public func matches(_ query: String, serverName: String?) -> Bool {
        ListSearch.matches(query, in: [series.title, serverName ?? ""] + (series.authors ?? []))
    }
}

/// The numbers on Collection > Stats.
public struct ReadingStats: Hashable, Sendable {
    public var today: ReadingDay
    public var lastSevenDays: ReadingDay
    /// Everything in the reading log (since this build, or the last clear).
    public var logged: ReadingDay
    public var streak: Int
    /// The last 30 days, oldest first.
    public var recentDays: [ReadingDay]
    /// From read state, all time: every chapter this profile has read.
    public var chaptersRead: Int
    /// Series with any reading.
    public var seriesStarted: Int
    /// Finished series, as `seriesStates` counts them.
    public var seriesCaughtUp: Int
    public var favorites: Int
    public var bookmarks: Int
    /// This calendar week from its first day (the calendar's
    /// `firstWeekday`): what was read each day, nil for days still to come.
    public var thisWeek: [ReadingDay?] = []

    public static let recentDayCount = 30
}

/// What a profile read of one series over some days (Collection > Stats).
public struct SeriesReading: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    public var reading: ReadingDay
    public var id: SeriesRef { series.ref }
}

/// The per-series reading log over some days, as the profile may see it.
public struct ReadingBreakdown: Hashable, Sendable {
    /// Series the profile can be shown by name, most time first.
    public var series: [SeriesReading]
    /// Reading that can't be named: series its servers, library choices or
    /// content levels hide or blur, a removed server's, and ones the app no
    /// longer has a title for. Counted, never listed.
    public var unnamed: ReadingDay

    public var total: ReadingDay { series.reduce(unnamed) { $0 + $1.reading } }

    /// The series with reading time, most first.
    public var timedSeries: [SeriesReading] { series.filter { $0.reading.seconds > 0 } }

    /// The part (0...1) of the listed series' time that went to the `count`
    /// read longest; nil unless more than `count` were read.
    public func share(ofTop count: Int) -> Double? {
        let seconds = timedSeries.map(\.reading.seconds)
        guard seconds.count > count else { return nil }
        return seconds.prefix(count).reduce(0, +) / seconds.reduce(0, +)
    }
}

/// One sitting on a day, for the day's detail.
public struct DaySession: Hashable, Sendable {
    /// Nil when the series can't be named (see `ReadingBreakdown.unnamed`).
    public var series: SeriesSummary?
    public var session: ReadingSession
}

public extension AppState {
    /// The profile's History: series it has read, newest first, without
    /// the ones removed from History (until read again), those read before
    /// the last clear, series with Hide Activity on, anything in a Not
    /// Tracked library or category, and anything its servers, library
    /// choices or content filter hides or blurs (a Home-style list, like
    /// Continue Reading and Bookmarks). Marking a series unread without
    /// ever reading it doesn't count as reading.
    func history(profile: UUID, gates: [UUID: SeriesGate], calendar: Calendar = .current) -> [HistoryEntry] {
        let activity = profileData[profile.uuidString]?.activity
        let hidden = statsPreferences(profile: profile).activityHiddenSeries
        let entries: [HistoryEntry] = (profileData[profile.uuidString]?.progress ?? [:]).compactMap { key, p in
            guard let series = p.series, series.ref.storageKey == key, !hidden.contains(key), p.updatedAt != .distantPast,
                  !p.chapterID.isEmpty || !p.readChapterIDs.isEmpty else { return nil }
            if let cleared = activity?.historyClearedAt, p.updatedAt <= cleared { return nil }
            if let hidden = activity?.hiddenFromHistory[key], p.updatedAt <= hidden { return nil }
            return HistoryEntry(series: series, readAt: p.updatedAt, chaptersRead: p.readChapterIDs.count)
        }
        // Worked out once for each server: a history can hold thousands.
        var untracked: [UUID: Set<String>] = [:]
        func isUntracked(_ series: SeriesSummary) -> Bool {
            let server = series.ref.serverID, ids = untracked[server] ?? untrackedCategoryIDs(server: server)
            untracked[server] = ids
            return ContentRules.isUntracked(memberOf: series.memberCategoryIDs, in: ids)
        }
        let listed = entries.filter {
            !hidesServer($0.series.ref.serverID, from: profile)
                && imports($0.series, profile: profile)
                // Not Tracked libraries and categories keep no History.
                && !isUntracked($0.series)
        }
        let allowed = Set(ContentVisibility.visible(listed.map(\.series),
                                                    filter: { contentFilter(profile: profile, server: $0) },
                                                    gates: gates, upTo: .strictestOpen).map(\.ref))
        return listed.filter { allowed.contains($0.series.ref) }
            .sorted { ($0.readAt, $0.series.title) > ($1.readAt, $1.series.title) }
    }

    /// Removes a series from History until it's read again. Progress and
    /// read state stay.
    mutating func hideFromHistory(_ ref: SeriesRef, profile: UUID, now: Date = Date()) {
        setHiddenFromHistory(ref, at: now, profile: profile)
    }

    /// When the series was last taken out of History, if ever.
    func hiddenFromHistory(_ ref: SeriesRef, profile: UUID) -> Date? {
        profileData[profile.uuidString]?.activity?.hiddenFromHistory[ref.storageKey]
    }

    /// Sets or clears (nil) when the series was taken out of History; Undo
    /// puts the earlier value back.
    mutating func setHiddenFromHistory(_ ref: SeriesRef, at date: Date?, profile: UUID) {
        mutateData(profile) { data in
            var activity = data.activity ?? ReadingActivity()
            activity.hiddenFromHistory[ref.storageKey] = date
            data.activity = activity
        }
    }

    /// Every series the profile has read and can see: `history` without
    /// History's own hides and clear.
    func readSeries(profile: UUID, gates: [UUID: SeriesGate], calendar: Calendar = .current) -> [HistoryEntry] {
        var visible = self
        visible.mutateData(profile) { data in
            data.activity?.hiddenFromHistory = [:]
            data.activity?.historyClearedAt = nil
        }
        return visible.history(profile: profile, gates: gates, calendar: calendar)
    }

    /// Collection > Stats for the profile. Read-state counts cover what the
    /// profile can see (`history`'s rules, without History's own hides and
    /// clear); favorites and bookmarks are the visible ones the caller passes.
    func readingStats(profile: UUID, gates: [UUID: SeriesGate], favorites: Int, bookmarks: Int,
                      today: Date = Date(), calendar: Calendar = .current) -> ReadingStats {
        let activity = statsActivity(profile: profile) ?? ReadingActivity(deviceID: "")
        let entries = readSeries(profile: profile, gates: gates, calendar: calendar)
        let recent = activity.recentDays(ReadingStats.recentDayCount, today: today, calendar: calendar).map { $0.reading }
        return ReadingStats(
            today: recent.last ?? .zero,
            lastSevenDays: recent.suffix(7).reduce(.zero, +),
            logged: activity.total,
            streak: activity.streak(today: today, restDays: goals(profile: profile).restDays ?? 0, calendar: calendar),
            recentDays: recent,
            chaptersRead: entries.reduce(0) { $0 + $1.chaptersRead },
            seriesStarted: entries.count,
            seriesCaughtUp: seriesStates(profile: profile, gates: gates, now: today, calendar: calendar).finished,
            favorites: favorites,
            bookmarks: bookmarks,
            thisWeek: Self.week(of: today, in: activity, calendar: calendar))
    }

    static func week(of today: Date, in activity: ReadingActivity, calendar: Calendar) -> [ReadingDay?] {
        let now = calendar.startOfDay(for: today)
        let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? now
        return (0..<7).map { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                  calendar.startOfDay(for: day) <= now else { return nil }
            return activity.day(ReadingActivity.dayKey(for: day, calendar: calendar))
        }
    }

    // MARK: Per-series log

    /// The series in the profile's log that it can be shown by name, by
    /// storage key: the rules of `history` (servers it hides, library
    /// choices, content levels), without History's own hides and clear.
    /// Anything else in the log is counted but never named, so a
    /// Hidden or a Blurred and Locked series can't show through Stats.
    func nameableSeries(profile: UUID, gates: [UUID: SeriesGate]) -> [String: SeriesSummary] {
        let known: [SeriesSummary] = (profileData[profile.uuidString]?.progress ?? [:]).compactMap { key, p in
            guard let series = p.series, series.ref.storageKey == key else { return nil }
            return series
        }
        return Dictionary(nameable(known, profile: profile, gates: gates).map { ($0.ref.storageKey, $0) },
                          uniquingKeysWith: { a, _ in a })
    }

    /// Those of `series` the profile can be shown by name.
    internal func nameable(_ series: [SeriesSummary], profile: UUID, gates: [UUID: SeriesGate]) -> [SeriesSummary] {
        let listed = series.filter {
            !hidesServer($0.ref.serverID, from: profile)
                && imports($0, profile: profile)
        }
        // The same series History names: locked ones stay unnamed.
        return ContentVisibility.visible(listed, filter: { contentFilter(profile: profile, server: $0) },
                                         gates: gates, upTo: .strictestOpen)
    }

    /// What the profile read per series from `first` through `last` (local
    /// days; nil = no bound), most time first.
    func readingBreakdown(profile: UUID, gates: [UUID: SeriesGate], from first: Date? = nil,
                          through last: Date? = nil, calendar: Calendar = .current) -> ReadingBreakdown {
        guard let activity = statsActivity(profile: profile) else {
            return ReadingBreakdown(series: [], unnamed: .zero)
        }
        let names = nameableSeries(profile: profile, gates: gates)
        let totals = activity.readingBySeries(
            from: first.map { ReadingActivity.dayKey(for: $0, calendar: calendar) },
            through: last.map { ReadingActivity.dayKey(for: $0, calendar: calendar) })
        var named: [SeriesReading] = []
        var unnamed = ReadingDay.zero
        for (key, reading) in totals {
            if let series = names[key] {
                named.append(SeriesReading(series: series, reading: reading))
            } else {
                unnamed = unnamed + reading
            }
        }
        named.sort { ($0.reading.seconds, $1.series.title) > ($1.reading.seconds, $0.series.title) }
        return ReadingBreakdown(series: named, unnamed: unnamed)
    }

    /// The profile's sittings on one local day, oldest first, each with
    /// its series when that may be shown.
    func daySessions(profile: UUID, gates: [UUID: SeriesGate], on day: Date,
                     calendar: Calendar = .current) -> [DaySession] {
        guard let activity = statsActivity(profile: profile) else { return [] }
        let names = nameableSeries(profile: profile, gates: gates)
        return activity.sessions(on: ReadingActivity.dayKey(for: day, calendar: calendar)).map { session in
            DaySession(series: activity.seriesKey(of: session).flatMap { names[$0] }, session: session)
        }
    }
}
