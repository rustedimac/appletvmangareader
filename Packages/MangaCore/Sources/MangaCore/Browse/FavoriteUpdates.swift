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
        if since == nil, chapters.isEmpty { return nil }
    }

    private enum CodingKeys: String, CodingKey { case since, chapters, next }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        since = c.tolerant(.since)
        chapters = c.tolerantArray(.chapters)
        next = c.tolerant(.next)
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
        let count = "\(chapters.count) new"
        let numbers = chapters.compactMap(\.number)
        guard numbers.count == chapters.count, let low = numbers.min(), let high = numbers.max() else {
            return chapters.count == 1 ? "\(count) · \(chapters[0].title)" : count
        }
        return low == high ? "\(count) · \(label) \(Self.text(low))"
            : "\(count) · \(label) \(Self.text(low))–\(Self.text(high))"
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
        guard id != other.id, let number = ReleaseGroups.key(of: self), number == ReleaseGroups.key(of: other),
              volume == other.volume || volume == nil || other.volume == nil,
              let mine = ReleaseGroups.name(of: self), let theirs = ReleaseGroups.name(of: other), mine != theirs
        else { return false }
        if isRead { return true }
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
