import Foundation

/// One series in Collection > History.
public struct HistoryEntry: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    /// When this profile last read (or moved its place in) the series.
    public var readAt: Date
    /// Chapters this profile has read in the series.
    public var chaptersRead: Int
    public var id: SeriesRef { series.ref }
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
    /// Series read with nothing left unread, as of the server's last count.
    public var seriesCaughtUp: Int
    public var favorites: Int
    public var bookmarks: Int

    public static let recentDayCount = 30
}

public extension AppState {
    /// The profile's History: series it has read, newest first, without
    /// the ones removed from History (until read again), those read before
    /// the last clear, and anything its servers, library choices or content
    /// filter hides or blurs (a Home-style list, like Continue Reading and
    /// Bookmarks). Marking a series unread without ever reading it doesn't
    /// count as reading.
    func history(profile: UUID, gates: [UUID: SeriesGate], calendar: Calendar = .current) -> [HistoryEntry] {
        let activity = profileData[profile.uuidString]?.activity
        let entries: [HistoryEntry] = (profileData[profile.uuidString]?.progress ?? [:]).compactMap { key, p in
            guard let series = p.series, series.ref.storageKey == key, p.updatedAt != .distantPast,
                  !p.chapterID.isEmpty || !p.readChapterIDs.isEmpty else { return nil }
            if let cleared = activity?.historyClearedAt, p.updatedAt <= cleared { return nil }
            if let hidden = activity?.hiddenFromHistory[key], p.updatedAt <= hidden { return nil }
            return HistoryEntry(series: series, readAt: p.updatedAt, chaptersRead: p.readChapterIDs.count)
        }
        let listed = entries.filter {
            !hidesServer($0.series.ref.serverID, from: profile)
                && serverSettings(profile: profile, server: $0.series.ref.serverID).includes($0.series)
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
        mutateData(profile) { data in
            var activity = data.activity ?? ReadingActivity()
            activity.hiddenFromHistory[ref.storageKey] = now
            data.activity = activity
        }
    }

    /// Settings > Clear History & Stats: empties the reading log and
    /// History. Progress, read state, favorites and bookmarks stay.
    mutating func clearHistoryAndStats(profile: UUID, now: Date = Date()) {
        mutateData(profile) { data in
            var activity = data.activity ?? ReadingActivity()
            activity.days = [:]
            activity.hiddenFromHistory = [:]
            activity.historyClearedAt = now
            data.activity = activity
        }
    }

    /// Collection > Stats for the profile. Read-state counts cover what the
    /// profile can see (`history`'s rules, without History's own hides and
    /// clear); favorites and bookmarks are the visible ones the caller passes.
    func readingStats(profile: UUID, gates: [UUID: SeriesGate], favorites: Int, bookmarks: Int,
                      today: Date = Date(), calendar: Calendar = .current) -> ReadingStats {
        let activity = profileData[profile.uuidString]?.activity ?? ReadingActivity(deviceID: "")
        var visible = self
        visible.mutateData(profile) { data in
            data.activity?.hiddenFromHistory = [:]
            data.activity?.historyClearedAt = nil
        }
        let entries = visible.history(profile: profile, gates: gates, calendar: calendar)
        let recent = activity.recentDays(ReadingStats.recentDayCount, today: today, calendar: calendar).map { $0.reading }
        return ReadingStats(
            today: recent.last ?? .zero,
            lastSevenDays: recent.suffix(7).reduce(.zero, +),
            logged: activity.total,
            streak: activity.streak(today: today, calendar: calendar),
            recentDays: recent,
            chaptersRead: entries.reduce(0) { $0 + $1.chaptersRead },
            seriesStarted: entries.count,
            seriesCaughtUp: entries.filter { $0.chaptersRead > 0 && $0.series.unreadChapters == 0 }.count,
            favorites: favorites,
            bookmarks: bookmarks)
    }
}
