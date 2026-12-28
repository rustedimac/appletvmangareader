import Foundation

/// The new chapters of one favorite, worked out from its chapter list each
/// time that loads and saved on `Favorite`, so they show at once and
/// offline (docs/COLLECTION.md, "New chapters of favorites").
public struct FavoriteUpdates: Codable, Hashable, Sendable {
    /// Enough of a chapter to name it and open it.
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var title: String
        /// The chapter's own number (`Chapter.chapterNumber`), when known.
        public var number: Double?
        /// When it arrived on the server.
        public var arrivedAt: Date?

        init(_ chapter: Chapter) {
            id = chapter.id
            title = chapter.title
            number = chapter.chapterNumber
            arrivedAt = chapter.arrivedAt
        }

        private enum CodingKeys: String, CodingKey { case id, title, number, arrivedAt }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            title = c.tolerant(.title, default: "")
            number = c.tolerant(.number)
            arrivedAt = c.tolerant(.arrivedAt)
        }
    }

    /// Chapters that arrived later than this are new. Nil: later than the
    /// day the series was favorited. Moved when the server gives every
    /// chapter a new date (a rebuilt library).
    public var since: Date?
    /// New and unread, in reading order.
    public var chapters: [Item] = []
    /// The chapter Continue opens. Only kept while there are new chapters.
    public var next: Item?
    /// When each chapter that came after `since` arrived, read or not, over
    /// the last `arrivalWeeks` weeks (Stats, `AppState.newChaptersByWeek`).
    public var arrivals: [Date] = []

    static let arrivalWeeks = 8

    /// How long an unread chapter counts as new.
    public static let window: TimeInterval = 30 * 86_400

    /// Works out what is new in `detail`, whose read marks are the
    /// profile's and whose chapters are the releases it follows. Nil when
    /// there is nothing to keep.
    init?(_ detail: SeriesDetail, favoritedAt: Date, previous: FavoriteUpdates?, now: Date) {
        since = previous?.since
        let arrivals = detail.chapters.compactMap(\.arrivedAt)
        // Not one chapter from before (one without a date may be): the
        // server rebuilt its library, or hadn't loaded the series when it
        // was favorited. Start afresh.
        if arrivals.count == detail.chapters.count, let first = arrivals.min(), let last = arrivals.max(), first > since ?? favoritedAt {
            since = last
        }
        let start = max(since ?? favoritedAt, now.addingTimeInterval(-Self.window))
        chapters = detail.chapters.filter { chapter in
            guard !chapter.isRead, let arrived = chapter.arrivedAt, arrived > start else { return false }
            return !detail.chapters.contains { $0.isEarlierRelease(of: chapter) }
        }.map(Item.init)
        next = chapters.isEmpty ? nil : detail.continueChapter.map(Item.init)
        let recent = max(since ?? favoritedAt, now.addingTimeInterval(-Double(Self.arrivalWeeks) * 7 * 86_400))
        self.arrivals = detail.chapters.filter { chapter in
            guard let arrived = chapter.arrivedAt, arrived > recent else { return false }
            return !detail.chapters.contains { $0.isOtherRelease(of: chapter) && $0.arrived(before: chapter) }
        }.compactMap(\.arrivedAt)
        if since == nil, chapters.isEmpty, self.arrivals.isEmpty { return nil }
    }

    private enum CodingKeys: String, CodingKey { case since, chapters, next, arrivals }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        since = c.tolerant(.since)
        chapters = c.tolerantArray(.chapters)
        next = c.tolerant(.next)
        arrivals = c.tolerantArray(.arrivals)
    }
}

/// One row of Updates: a favorite and its new chapters.
public struct FavoriteUpdate: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    /// New and unread, in reading order; never empty.
    public var chapters: [FavoriteUpdates.Item]
    /// The chapter Continue opens.
    public var next: FavoriteUpdates.Item?

    public var id: SeriesRef { series.ref }
    public var newestArrival: Date { chapters.compactMap(\.arrivedAt).max() ?? .distantPast }
    /// False when the person is further behind: "Next for you: Ch. 12".
    public var nextIsNew: Bool { next.map { n in chapters.contains { $0.id == n.id } } ?? true }

    /// "2 new · Ch. 74–75"; without chapter numbers "2 new", or the
    /// chapter's title when there is one.
    public var summaryLine: String {
        let count = "\(chapters.count.formatted()) new"
        let numbers = chapters.compactMap(\.number)
        guard numbers.count == chapters.count, let low = numbers.min(), let high = numbers.max() else {
            return chapters.count == 1 ? "\(count) · \(chapters[0].title)" : count
        }
        return low == high ? "\(count) · \(label) \(Self.text(low))"
            : "\(count) · \(label) \(Self.text(low))–\(Self.text(high))"
    }

    /// The new chapters by name, the first one apart: "Ch. 41" and ", 42 and 3 more".
    public var names: (first: String, rest: String) {
        func name(_ item: FavoriteUpdates.Item) -> String {
            item.number.map { "\(label) \(Self.text($0))" } ?? (item.title.isEmpty ? "Chapter" : item.title)
        }
        guard let first = chapters.first else { return ("", "") }
        guard chapters.count > 1 else { return (name(first), "") }
        let second = chapters[1].number.map(Self.text) ?? name(chapters[1])
        return (name(first), ", \(second)" + (chapters.count > 2 ? " and \(chapters.count - 2) more" : ""))
    }

    /// "Next for you: Ch. 12" for someone further behind; nil when the
    /// next chapter is one of the new ones.
    public var nextLine: String? {
        guard !nextIsNew, let next else { return nil }
        return "Next for you: " + (next.number.map { "\(label) \(Self.text($0))" } ?? next.title)
    }

    private var label: String { series.countUnit == .volume ? "Vol." : "Ch." }

    private static func text(_ number: Double) -> String { String(format: "%g", number) }
}

extension Chapter {
    /// When the chapter arrived on the server; its file's date where the
    /// server doesn't say.
    var arrivedAt: Date? { addedAt ?? updatedAt }

    /// Another team's release of the same chapter that was read, or was
    /// there first: `other` is then no news.
    func isEarlierRelease(of other: Chapter) -> Bool {
        isOtherRelease(of: other) && (isRead || arrived(before: other))
    }

    func isOtherRelease(of other: Chapter) -> Bool {
        guard id != other.id, let number = ReleaseGroups.key(of: self), number == ReleaseGroups.key(of: other),
              volume == other.volume || volume == nil || other.volume == nil,
              let mine = ReleaseGroups.name(of: self), let theirs = ReleaseGroups.name(of: other), mine != theirs
        else { return false }
        return true
    }

    func arrived(before other: Chapter) -> Bool {
        let (a, b) = (arrivedAt ?? .distantPast, other.arrivedAt ?? .distantPast)
        return a == b ? self.number < other.number : a < b
    }
}

public extension AppState {
    /// The profile's favorites with new chapters, the newest arrival first.
    /// Chapters read on this device since the last refresh are left out.
    /// Content levels are the caller's to apply, as for `visibleFavorites`.
    func favoriteUpdates(profile: UUID, now: Date = Date()) -> [FavoriteUpdate] {
        visibleFavorites(profile: profile).compactMap { update(of: $0, profile: profile, now: now) }
        .sorted { $0.newestArrival == $1.newestArrival ? $0.series.title < $1.series.title : $0.newestArrival > $1.newestArrival }
    }

    /// One series' new chapters; nil when it has none or isn't a favorite.
    func favoriteUpdate(of ref: SeriesRef, profile: UUID, now: Date = Date()) -> FavoriteUpdate? {
        favorites(profile: profile).first { $0.series.ref == ref }.flatMap { update(of: $0, profile: profile, now: now) }
    }

    /// How many chapters of `favorites` arrived in each calendar week, this
    /// one first, back to the first of the last 8 with any (Stats > What You
    /// Read). Counted from the day each series was favorited; empty with none.
    func newChaptersByWeek(_ favorites: [Favorite], now: Date = Date(), calendar: Calendar = .current) -> [PatternBar] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let arrivals = favorites.flatMap { $0.updates?.arrivals ?? [] }
        var bars: [PatternBar] = (0..<FavoriteUpdates.arrivalWeeks).compactMap { back in
            guard let week = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek),
                  let days = calendar.dateInterval(of: .weekOfYear, for: week) else { return nil }
            let name = switch back {
            case 0: "This Week"
            case 1: "Last Week"
            default: days.start.formatted(.dateTime.month().day())
            }
            return PatternBar(id: "newChapters.\(back)", name: name,
                              seconds: Double(arrivals.filter { $0 >= days.start && $0 < days.end }.count))
        }
        while bars.last?.seconds == 0 { bars.removeLast() }
        return bars
    }

    private func update(of favorite: Favorite, profile: UUID, now: Date) -> FavoriteUpdate? {
        guard let updates = favorite.updates else { return nil }
        let start = now.addingTimeInterval(-FavoriteUpdates.window)
        let chapters = updates.chapters.filter {
            ($0.arrivedAt ?? .distantPast) > start && !hasRead(favorite.series.ref, chapterID: $0.id, profile: profile)
        }
        guard !chapters.isEmpty else { return nil }
        return FavoriteUpdate(series: favorite.series, chapters: chapters, next: updates.next)
    }
}
