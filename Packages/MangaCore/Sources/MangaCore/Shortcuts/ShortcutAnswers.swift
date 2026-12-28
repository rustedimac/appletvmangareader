import Foundation

/// Screens a Siri / Shortcuts command can open (docs/SHORTCUTS.md). The
/// Collection sections are their own entries so "Open Stats in Manga
/// Reader" lands on the right section.
public enum ShortcutScreen: String, CaseIterable, Codable, Hashable, Sendable {
    case home
    case library
    case favorites
    case updates
    case bookmarks
    case history
    case stats
    case search
    case settings

    /// The Collection section this screen is, if any (`CollectionSection`
    /// raw values in the app).
    public var collectionSection: String? {
        switch self {
        case .favorites, .updates, .bookmarks, .history, .stats: return rawValue
        default: return nil
        }
    }

    /// The tab value in `RootView` / `IOSMainTabs`.
    public var tab: String { collectionSection == nil ? rawValue : "collection" }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .library: return "Library"
        case .favorites: return "Favorites"
        case .updates: return "Updates"
        case .bookmarks: return "Bookmarks"
        case .history: return "History"
        case .stats: return "Stats"
        case .search: return "Search"
        case .settings: return "Settings"
        }
    }
}

/// Where "Continue reading" goes: the series last read, and the chapter and
/// page to open. `chapterID` is nil when that chapter was finished, so the
/// series' own next chapter opens instead.
public struct ContinueTarget: Hashable, Sendable {
    public var series: SeriesSummary
    public var chapterID: String?
    public var page: Int?

    public init(series: SeriesSummary, chapterID: String?, page: Int?) {
        self.series = series
        self.chapterID = chapterID
        self.page = page
    }
}

/// One favorite whose newest chapter or unread count went up in a check.
public struct NewChaptersFinding: Hashable, Sendable {
    public var title: String
    /// Unread chapters after the check, when the server says.
    public var unread: Int?

    public init(title: String, unread: Int?) {
        self.title = title
        self.unread = unread
    }
}

/// The logic and wording behind the app's Siri and Shortcuts answers, kept
/// here so it's tested without the App Intents framework.
public enum ShortcutAnswers {
    /// The series "Continue reading" opens: the newest History entry (which
    /// already leaves out hidden servers and content the filter hides).
    public static func continueTarget(history: [HistoryEntry], progress: (SeriesRef) -> SeriesProgress?) -> ContinueTarget? {
        history.first.map { target($0, progress: progress($0.series.ref)) }
    }

    /// Where a History entry goes on: its unfinished chapter and page, or
    /// (no chapter) the series' own next one.
    public static func target(_ entry: HistoryEntry, progress p: SeriesProgress?) -> ContinueTarget {
        guard let p, !p.chapterID.isEmpty, !p.readChapterIDs.contains(p.chapterID) else {
            return ContinueTarget(series: entry.series, chapterID: nil, page: nil)
        }
        return ContinueTarget(series: entry.series, chapterID: p.chapterID, page: p.page)
    }

    /// What Siri says as "Continue reading" opens it. A Blurred series isn't named.
    public static func opening(_ target: ContinueTarget, blurred: Bool) -> String {
        blurred ? "Opening where you left off." : "Opening \(target.series.title)."
    }

    /// "How much did I read today?"
    public static func today(_ stats: ReadingStats) -> String {
        let day = stats.today
        var sentence: String
        if day.isEmpty {
            sentence = "You haven't read anything today yet."
        } else {
            var parts: [String] = []
            if day.pages > 0 { parts.append(count(day.pages, "page")) }
            if day.chapters > 0 { parts.append(count(day.chapters, "chapter")) }
            let time = duration(day.seconds)
            if let time, !parts.isEmpty {
                sentence = "Today you read for \(time): \(list(parts))."
            } else if let time {
                sentence = "Today you read for \(time)."
            } else {
                sentence = "Today you read \(list(parts))."
            }
        }
        if stats.streak > 1 {
            sentence += " That's a \(stats.streak) day streak."
        }
        return sentence
    }

    /// "Show unread": favorites with unread chapters, most unread first.
    public static func unread(_ favorites: [Favorite], limit: Int = 3) -> (titles: [String], sentence: String) {
        let withUnread = favorites
            .compactMap { f -> (String, Int)? in
                let n = f.unreadChapters ?? f.series.unreadChapters ?? 0
                return n > 0 ? (f.series.title, n) : nil
            }
            .sorted { ($0.1, $1.0) > ($1.1, $0.0) }
        guard !withUnread.isEmpty else {
            return ([], favorites.isEmpty ? "You don't have any favorites yet." : "You're caught up on all your favorites.")
        }
        let named = withUnread.prefix(limit).map { "\($0.0) (\($0.1))" }
        let rest = withUnread.count - named.count
        var sentence = "\(count(withUnread.count, "favorite")) \(withUnread.count == 1 ? "has" : "have") unread chapters: "
        sentence += rest > 0 ? named.joined(separator: ", ") + ", and \(rest) more." : list(named) + "."
        return (withUnread.map(\.0), sentence)
    }

    /// Favorites whose newest chapter got newer, or whose unread count
    /// went up, between two looks at the profile's favorites.
    public static func newChapters(before: [Favorite], after: [Favorite]) -> [NewChaptersFinding] {
        let old = Dictionary(before.map { ($0.series.ref, $0) }, uniquingKeysWith: { a, _ in a })
        return after.compactMap { f in
            guard let was = old[f.series.ref] else { return nil }
            let newer = (f.latestChapterAt ?? .distantPast) > (was.latestChapterAt ?? .distantPast) && was.latestChapterAt != nil
            let more = (f.unreadChapters ?? 0) > (was.unreadChapters ?? 0) && was.unreadChapters != nil
            return newer || more ? NewChaptersFinding(title: f.series.title, unread: f.unreadChapters) : nil
        }
    }

    /// "Check for new chapters"
    public static func newChaptersSentence(_ found: [NewChaptersFinding], checked: Int, limit: Int = 3) -> String {
        guard checked > 0 else { return "You don't have any favorites to check yet." }
        guard !found.isEmpty else { return "No new chapters in your \(count(checked, "favorite"))." }
        let named = found.prefix(limit).map(\.title)
        let rest = found.count - named.count
        let who = rest > 0 ? named.joined(separator: ", ") + ", and \(rest) more" : list(named)
        return "New chapters in \(who)."
    }

    /// A random series to open, from what the profile can already see,
    /// without repeats.
    public static func randomPick<G: RandomNumberGenerator>(from series: [SeriesSummary], using generator: inout G) -> SeriesSummary? {
        var seen = Set<SeriesRef>()
        let unique = series.filter { seen.insert($0.ref).inserted }
        return unique.randomElement(using: &generator)
    }

    // MARK: Wording

    static func count(_ n: Int, _ noun: String) -> String {
        "\(n) \(noun)\(n == 1 ? "" : "s")"
    }

    /// "1 hour and 5 minutes", "25 minutes", or nil under half a minute.
    static func duration(_ seconds: Double) -> String? {
        let minutes = Int((seconds / 60).rounded())
        guard minutes > 0 else { return nil }
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return count(m, "minute") }
        return m == 0 ? count(h, "hour") : "\(count(h, "hour")) and \(count(m, "minute"))"
    }

    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + ", and " + items.last!
        }
    }
}
