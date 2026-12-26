import Foundation

/// The app's own lists (Collection > Lists): named, ordered sets of series
/// a profile puts together to find and start reading quickly, like a
/// playlist. Favorites is the library; a list is a pick from anywhere, and
/// a series can be in any number of lists without being a favorite.
///
/// App-only: nothing is written to a server. (Kavita's own reading lists
/// are `ServerCollection`s, browsed read-only from the Library.) Stored per
/// profile in `ProfileData.readingLists`, synced one record per list
/// (`SyncKind.readingList`) and included in backups.
///
/// A smart list (`ReadingList.rules` set) holds no series of its own: it
/// shows the profile's Favorites that match its rules (`SmartListRules`),
/// judged on the details saved with each favorite (`Favorite.facts`).

/// What a list can be sorted by.
public enum ReadingListSortKey: String, Codable, CaseIterable, Identifiable, Sendable {
    case title
    /// When the newest chapter was added to the server ("Last Updated").
    case latestChapter
    /// When the series was added to the server ("Date Added").
    case serverAdded
    /// When this profile last read the series.
    case lastRead
    /// The order the person arranged (new series go last).
    case listOrder
    /// When the series was added to this list.
    case dateAdded
    /// Unread chapter count.
    case unread
    /// Shuffled by the sort's seed (`RandomOrder`).
    case random

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .listOrder: return "List Order"
        case .title: return "Title"
        case .dateAdded: return "Added to List"
        case .latestChapter: return "Last Updated"
        case .serverAdded: return "Date Added"
        case .lastRead: return "Last Read"
        case .unread: return "Unread"
        case .random: return "Random"
        }
    }

    /// The direction a key starts in when picked.
    public var defaultAscending: Bool {
        switch self {
        case .listOrder, .title, .random: return true
        case .dateAdded, .latestChapter, .serverAdded, .lastRead, .unread: return false
        }
    }

    /// Random has no direction to flip.
    public var hasDirection: Bool { self != .random }

    /// The keys a list's sort menu offers. A smart list has no order of its
    /// own, so no List Order; one from the whole library (`library`) has no
    /// date favorited either.
    public static func offered(smart: Bool, library: Bool = false) -> [ReadingListSortKey] {
        allCases.filter { !(smart && $0 == .listOrder) && !(library && $0 == .dateAdded) }
    }

    /// The name on a smart list's menu, where the date added is when the
    /// series was favorited.
    public func title(smart: Bool) -> String {
        smart && self == .dateAdded ? "Date Favorited" : title
    }
}

/// Moving one series within a list by hand, from its hold menu: as the
/// list shows it, so Up is toward the top of the page whichever way List
/// Order runs. Only offered while the list is in List Order.
public enum ReadingListMove: String, CaseIterable, Identifiable, Sendable {
    case top, up, down, bottom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .top: return "Move to Top"
        case .up: return "Move Up"
        case .down: return "Move Down"
        case .bottom: return "Move to Bottom"
        }
    }

    /// The same move counted in list order: on a list shown Last to First,
    /// Up on the page is later in the list.
    func inListOrder(ascending: Bool) -> ReadingListMove {
        guard !ascending else { return self }
        switch self {
        case .top: return .bottom
        case .up: return .down
        case .down: return .up
        case .bottom: return .top
        }
    }

    /// Where `ref` goes: before which series, or to the end. `shown` is the
    /// list's series the profile can see, in list order; series it can't
    /// see keep their places around them. Nil when `ref` is already there.
    public func target(of ref: SeriesRef, in shown: [SeriesRef], ascending: Bool) -> ReadingListMoveTarget? {
        guard let i = shown.firstIndex(of: ref) else { return nil }
        switch inListOrder(ascending: ascending) {
        case .top:
            return i > 0 ? .before(shown[0]) : nil
        case .up:
            return i > 0 ? .before(shown[i - 1]) : nil
        case .down:
            guard i < shown.count - 1 else { return nil }
            return i + 2 < shown.count ? .before(shown[i + 2]) : .end
        case .bottom:
            return i < shown.count - 1 ? .end : nil
        }
    }

    /// The moves that change something for `ref`, in menu order.
    public static func available(for ref: SeriesRef, in shown: [SeriesRef], ascending: Bool) -> [ReadingListMove] {
        allCases.filter { $0.target(of: ref, in: shown, ascending: ascending) != nil }
    }
}

/// Where a moved series lands.
public enum ReadingListMoveTarget: Hashable, Sendable {
    case before(SeriesRef)
    case end

    /// A drag on the Reorder page (`onMove`): the row at `from` dropped
    /// before the row at `to` (both counted before the move) in `shown`,
    /// the series the profile sees as the page lists them: in list order,
    /// or the other way round when the list runs Last to First. Nil when it
    /// stays where it is.
    public static func drag(from: Int, to: Int, in shown: [SeriesRef], ascending: Bool) -> ReadingListMoveTarget? {
        guard shown.indices.contains(from), (0...shown.count).contains(to), to != from, to != from + 1 else { return nil }
        var rows = shown
        let moved = rows.remove(at: from)
        let at = to > from ? to - 1 : to
        rows.insert(moved, at: at)
        // The series that comes after it in list order.
        let next = ascending ? (at + 1 < rows.count ? rows[at + 1] : nil) : (at > 0 ? rows[at - 1] : nil)
        return next.map { ReadingListMoveTarget.before($0) } ?? .end
    }

    var neighbour: SeriesRef? {
        if case .before(let ref) = self { return ref }
        return nil
    }
}

/// A list's sort: a key, a direction and, for Random, the shuffle's seed.
public struct ReadingListSort: Codable, Hashable, Sendable {
    public var key: ReadingListSortKey
    public var ascending: Bool
    /// The Random order's seed: the same seed gives the same order, so the
    /// posters stay put until Shuffle picks a new one. Nil for other keys.
    public var seed: UInt64?

    /// Lists start in the order they were filled, newest first.
    public static let `default` = ReadingListSort(key: .dateAdded, ascending: false)

    public init(key: ReadingListSortKey, ascending: Bool, seed: UInt64? = nil) {
        self.key = key
        self.ascending = ascending
        self.seed = key == .random ? seed : nil
    }

    private enum CodingKeys: String, CodingKey { case key, ascending, seed }

    /// A key this build doesn't know falls back to the default; the
    /// direction is kept either way.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.tolerant(.key, default: ReadingListSort.default.key)
        ascending = c.tolerant(.ascending, default: key.defaultAscending)
        // Kept even beside a key this build reads as another: what was saved stays.
        seed = c.tolerant(.seed)
    }

    /// Picking a key switches to it in its natural direction (Random
    /// reshuffles); the current key keeps its direction.
    public func selecting(_ newKey: ReadingListSortKey, newSeed: () -> UInt64 = RandomOrder.newSeed) -> ReadingListSort {
        if newKey == .random { return .shuffled(seed: newSeed()) }
        return newKey == key ? self : ReadingListSort(key: newKey, ascending: newKey.defaultAscending)
    }

    public func reversed() -> ReadingListSort {
        key.hasDirection ? ReadingListSort(key: key, ascending: !ascending) : self
    }

    /// Random order with a seed.
    public static func shuffled(seed: UInt64 = RandomOrder.newSeed()) -> ReadingListSort {
        ReadingListSort(key: .random, ascending: true, seed: seed)
    }

    /// Nil for Random, which has no direction.
    public var directionLabel: String? {
        switch key {
        case .listOrder: return ascending ? "First to Last" : "Last to First"
        case .title: return ascending ? "A to Z" : "Z to A"
        case .unread: return ascending ? "Fewest First" : "Most First"
        case .dateAdded, .latestChapter, .serverAdded, .lastRead: return ascending ? "Oldest First" : "Newest First"
        case .random: return nil
        }
    }

    /// Sorts a list's entries, given in list order. Series missing the
    /// value being sorted on go last in either direction; ties fall back to
    /// title A to Z.
    public func sorted(_ entries: [ListedSeries], lastRead: (SeriesRef) -> Date?) -> [ListedSeries] {
        switch key {
        case .listOrder:
            return ascending ? entries : entries.reversed()
        case .random:
            return RandomOrder.shuffled(entries, seed: seed ?? 0) { $0.series.ref.storageKey }
        case .title, .dateAdded, .latestChapter, .serverAdded, .lastRead, .unread:
            break
        }
        func byTitle(_ a: ListedSeries, _ b: ListedSeries) -> Bool {
            let r = a.series.title.localizedStandardCompare(b.series.title)
            if r != .orderedSame { return r == .orderedAscending }
            return a.series.ref.storageKey < b.series.ref.storageKey
        }
        func compare<T: Comparable>(_ x: T?, _ y: T?) -> Bool? {
            switch (x, y) {
            case let (x?, y?): return x == y ? nil : (ascending ? x < y : x > y)
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return nil
            }
        }
        let reads = key == .lastRead
            ? Dictionary(entries.map { ($0.series.ref, lastRead($0.series.ref)) }, uniquingKeysWith: { a, _ in a })
            : [:]
        return entries.sorted { a, b in
            let decided: Bool?
            switch key {
            case .title:
                let r = a.series.title.localizedStandardCompare(b.series.title)
                decided = r == .orderedSame ? nil : ((r == .orderedAscending) == ascending)
            case .dateAdded:
                decided = compare(a.addedAt, b.addedAt)
            case .latestChapter:
                decided = compare(a.latestChapterAt, b.latestChapterAt)
            case .serverAdded:
                decided = compare(a.serverAddedAt, b.serverAddedAt)
            case .lastRead:
                decided = compare(reads[a.series.ref] ?? nil, reads[b.series.ref] ?? nil)
            case .unread:
                decided = compare(a.unreadChapters, b.unreadChapters)
            case .listOrder, .random:
                decided = nil
            }
            return decided ?? byTitle(a, b)
        }
    }
}

/// One series in a list. The title and cover live once per profile in
/// `ReadingLists.series`, so a series in five lists is stored once (the
/// Apple TV keeps all of this in about 1 MB).
public struct ReadingListItem: Codable, Hashable, Sendable {
    public var ref: SeriesRef
    public var addedAt: Date

    public init(ref: SeriesRef, addedAt: Date = Date()) {
        self.ref = ref
        self.addedAt = addedAt
    }

    private enum CodingKeys: String, CodingKey { case ref, addedAt }

    /// An item saved without a date is kept and sorts as the oldest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ref = try c.decode(SeriesRef.self, forKey: .ref)
        addedAt = c.tolerant(.addedAt, default: .distantPast)
    }
}

/// A named list of series, in the order the person arranged.
public struct ReadingList: Codable, Hashable, Identifiable, Sendable {
    public static let untitledName = "Untitled List"
    /// Longest name kept; the rest is cut.
    public static let maxNameLength = 60

    public var id: UUID
    public var name: String
    /// In list order. A series appears once.
    public var items: [ReadingListItem]
    /// This list's own sort; nil follows the profile's default.
    public var sort: ReadingListSort?
    /// Place among the profile's lists (0 first). Saved so the order
    /// survives sync, which carries one record per list.
    public var order: Int
    /// A list saved without a place goes last. Leaves room to add to it.
    static let lastOrder = 1_000_000
    public var createdAt: Date
    /// When the list last changed (name, series, order, sort or rules).
    public var modifiedAt: Date?
    /// Set for a smart list: its series are the profile's Favorites that
    /// match, and `items` stays empty.
    public var rules: SmartListRules?
    /// Whether Start Reading passes over finished series; nil follows the
    /// profile's default (`ReadingLists.skipsFinished`).
    public var skipsFinished: Bool?
    /// When reading moves on to the next series: 0 after the series' last
    /// chapter, a number after that many chapters; nil follows the
    /// profile's default (`ReadingLists.moveOnAfter`).
    public var moveOnAfter: Int?

    public init(id: UUID = UUID(), name: String, items: [ReadingListItem] = [], sort: ReadingListSort? = nil,
                order: Int = 0, createdAt: Date = Date(), modifiedAt: Date? = nil, rules: SmartListRules? = nil,
                skipsFinished: Bool? = nil, moveOnAfter: Int? = nil) {
        self.id = id
        self.name = name
        self.items = rules == nil ? items : []
        self.sort = sort
        self.order = order
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.rules = rules
        self.skipsFinished = skipsFinished
        self.moveOnAfter = moveOnAfter.map(ListMoveOn.clamped)
    }

    /// Whether the list draws its series from Favorites by rules.
    public var isSmart: Bool { rules != nil }

    private enum CodingKeys: String, CodingKey { case id, name, items, sort, order, createdAt, modifiedAt, rules, skipsFinished,
                                           moveOnAfter }

    /// Only the id is needed: anything else missing or unreadable costs
    /// that field, and an unreadable item costs that item.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = c.tolerant(.name, default: ReadingList.untitledName)
        items = c.tolerantArray(.items)
        sort = c.tolerant(.sort)
        order = min(c.tolerant(.order, default: Self.lastOrder), Self.lastOrder)
        createdAt = c.tolerant(.createdAt, default: .distantPast)
        modifiedAt = c.tolerant(.modifiedAt)
        rules = c.tolerant(.rules)
        skipsFinished = c.tolerant(.skipsFinished)
        moveOnAfter = (c.tolerant(.moveOnAfter) as Int?).map(ListMoveOn.clamped)
    }

    /// Whether the series was put in this list by hand (always false for a
    /// smart list, whose series come from its rules).
    public func contains(_ ref: SeriesRef) -> Bool {
        items.contains { $0.ref == ref }
    }

    /// A name as it is stored: trimmed, one line, at most `maxNameLength`
    /// characters. Nil when nothing is left.
    public static func cleanName(_ raw: String) -> String? {
        let oneLine = raw.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oneLine.isEmpty else { return nil }
        return String(oneLine.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
    }
}

extension ReadingList {
    /// The list to open when `id`, one of `old`, was deleted: the one after it
    /// that's still there, else the last one.
    public static func next(after id: UUID, of old: [UUID], left: [UUID]) -> UUID? {
        old.drop { $0 != id }.first(where: left.contains) ?? left.last
    }
}

/// A profile's lists, the titles and covers of the series in them, and the
/// default sort for lists that don't set their own.
public struct ReadingLists: Codable, Hashable, Sendable {
    /// Sorted by `ReadingList.order`.
    public var lists: [ReadingList]
    /// Title and cover of every listed series, keyed by
    /// `SeriesRef.storageKey`, so a list draws without asking the server.
    public var series: [String: SeriesSummary]
    /// The sort of lists without their own; nil is `ReadingListSort.default`.
    public var defaultSort: ReadingListSort?
    /// Whether Start Reading passes over finished series in lists that
    /// don't say; nil is on.
    public var skipsFinished: Bool?
    /// When reading moves on to the next series in lists that don't say
    /// (`ReadingList.moveOnAfter`); nil is after the last chapter.
    public var moveOnAfter: Int?
    /// Whether adding a series that isn't a favorite asks "Also Add to
    /// Favorites?"; nil is on. Don't Ask Again sets false.
    public var offersFavorites: Bool?

    public init(lists: [ReadingList] = [], series: [String: SeriesSummary] = [:], defaultSort: ReadingListSort? = nil,
                skipsFinished: Bool? = nil, moveOnAfter: Int? = nil, offersFavorites: Bool? = nil) {
        self.lists = lists
        self.series = series
        self.defaultSort = defaultSort
        self.skipsFinished = skipsFinished
        self.moveOnAfter = moveOnAfter.map(ListMoveOn.clamped)
        self.offersFavorites = offersFavorites
        normalize()
    }

    /// Start Reading passes over finished series unless the profile says.
    public static let skipsFinishedByDefault = true

    public var isEmpty: Bool { lists.isEmpty && series.isEmpty && defaultSort == nil && skipsFinished == nil
        && moveOnAfter == nil && offersFavorites == nil }

    private enum CodingKeys: String, CodingKey { case lists, series, defaultSort, skipsFinished, moveOnAfter, offersFavorites }

    /// A list or series this build can't read costs that one, never the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lists = c.tolerantArray(.lists)
        series = c.tolerantDictionary(.series)
        defaultSort = c.tolerant(.defaultSort)
        skipsFinished = c.tolerant(.skipsFinished)
        moveOnAfter = (c.tolerant(.moveOnAfter) as Int?).map(ListMoveOn.clamped)
        offersFavorites = c.tolerant(.offersFavorites)
        lists.sort(by: ReadingLists.inOrder)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(lists, forKey: .lists)
        if !series.isEmpty { try c.encode(series, forKey: .series) }
        try c.encodeIfPresent(defaultSort, forKey: .defaultSort)
        try c.encodeIfPresent(skipsFinished, forKey: .skipsFinished)
        try c.encodeIfPresent(moveOnAfter, forKey: .moveOnAfter)
        try c.encodeIfPresent(offersFavorites, forKey: .offersFavorites)
    }

    public func list(_ id: UUID) -> ReadingList? {
        lists.first { $0.id == id }
    }

    /// Whether another list already has this name (case and accents ignored).
    public func isNameTaken(_ name: String, except id: UUID? = nil) -> Bool {
        lists.contains {
            $0.id != id && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }

    /// `base`, or `base 2`, `base 3`… when taken.
    public func freeName(_ base: String) -> String {
        guard isNameTaken(base) else { return base }
        var n = 2
        while isNameTaken("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }

    /// By `order`; two lists with the same place (made on two devices
    /// before they synced) go oldest first, the same way on every device.
    static func inOrder(_ a: ReadingList, _ b: ReadingList) -> Bool {
        if a.order != b.order { return a.order < b.order }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }

    /// Puts the lists in `order` and drops saved titles no list uses. With
    /// `renumber` (every change made on this device) the lists are numbered
    /// 0, 1, 2… and those whose place changed are stamped `now`. Applying
    /// synced lists doesn't renumber: each arrives with its own place, one
    /// at a time, and renumbering halfway would lose it.
    mutating func normalize(renumber: Bool = true, now: Date? = nil) {
        lists.sort(by: ReadingLists.inOrder)
        if renumber {
            for i in lists.indices where lists[i].order != i {
                lists[i].order = i
                if let now { lists[i].modifiedAt = now }
            }
        }
        let used = Set(lists.flatMap { $0.items.map(\.ref.storageKey) })
        if series.count != used.count || !used.isSuperset(of: series.keys) {
            series = series.filter { used.contains($0.key) }
        }
    }

    /// Everything from one server goes with it.
    mutating func removeServer(_ id: UUID) {
        for i in lists.indices { lists[i].items.removeAll { $0.ref.serverID == id } }
        normalize(renumber: false)
    }
}

/// A series in a list, ready to draw and sort.
public struct ListedSeries: Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    public var addedAt: Date
    /// From the favorite when the series is one, else from the saved series.
    public var latestChapterAt: Date?
    public var unreadChapters: Int?

    public var id: SeriesRef { series.ref }
    /// When the series was added to its server.
    public var serverAddedAt: Date? { series.serverAddedAt }
    /// Every chapter read, as far as the saved counts say: what the listing
    /// said (`SeriesSummary.isFinished`), or no unread chapters left (not
    /// for Komga, whose unread count leaves out books in progress, nor when
    /// the series is known to have no chapters, which may not have loaded).
    public var isFinished: Bool {
        series.isFinished
            || (unreadChapters == 0 && series.countUnit != .book && (series.chapterCount ?? 1) > 0)
    }

    public init(series: SeriesSummary, addedAt: Date, latestChapterAt: Date? = nil, unreadChapters: Int? = nil) {
        self.series = series
        self.addedAt = addedAt
        self.latestChapterAt = latestChapterAt ?? series.latestChapterAt
        self.unreadChapters = unreadChapters
    }

    /// A series from a server's listing.
    init(library series: SeriesSummary) {
        self.init(series: series, addedAt: series.serverAddedAt ?? .distantPast, unreadChapters: series.unreadChapterCount)
    }
}

public extension AppState {
    // MARK: Reading

    /// The profile's lists, in their order.
    func readingLists(profile: UUID) -> [ReadingList] {
        profileData[profile.uuidString]?.readingLists?.lists ?? []
    }

    func readingList(_ id: UUID, profile: UUID) -> ReadingList? {
        profileData[profile.uuidString]?.readingLists?.list(id)
    }

    /// The lists a series is in.
    func readingListIDs(containing ref: SeriesRef, profile: UUID) -> Set<UUID> {
        Set(readingLists(profile: profile).filter { $0.contains(ref) }.map(\.id))
    }

    func isReadingListNameTaken(_ name: String, except id: UUID? = nil, profile: UUID) -> Bool {
        profileData[profile.uuidString]?.readingLists?.isNameTaken(name, except: id) ?? false
    }

    /// The sort of lists that don't set their own.
    func readingListDefaultSort(profile: UUID) -> ReadingListSort {
        profileData[profile.uuidString]?.readingLists?.defaultSort ?? .default
    }

    /// Whether Start Reading passes over finished series in lists that
    /// don't say.
    func readingListDefaultSkipsFinished(profile: UUID) -> Bool {
        profileData[profile.uuidString]?.readingLists?.skipsFinished ?? ReadingLists.skipsFinishedByDefault
    }

    /// Whether adding a series that isn't a favorite to a list asks to
    /// favorite it too (Settings > Lists; on until Don't Ask Again).
    func readingListOffersFavorites(profile: UUID) -> Bool {
        profileData[profile.uuidString]?.readingLists?.offersFavorites ?? true
    }

    /// Whether Start Reading on this list passes over finished series: the
    /// list's own choice, else the profile's default.
    func readingListSkipsFinished(_ id: UUID, profile: UUID) -> Bool {
        readingList(id, profile: profile)?.skipsFinished ?? readingListDefaultSkipsFinished(profile: profile)
    }

    /// When reading moves on to the next series in lists that don't say:
    /// 0 after the last chapter (the built-in default), else after that
    /// many chapters.
    func readingListDefaultMoveOnAfter(profile: UUID) -> Int {
        profileData[profile.uuidString]?.readingLists?.moveOnAfter ?? ListMoveOn.afterLastChapter
    }

    /// When reading this list moves on to its next series: the list's own
    /// choice, else the profile's default (`ListMoveOn`).
    func readingListMoveOnAfter(_ id: UUID, profile: UUID) -> Int {
        readingList(id, profile: profile)?.moveOnAfter ?? readingListDefaultMoveOnAfter(profile: profile)
    }

    /// The series Start Reading opens from `sorted` (the list's series in
    /// its sort): the first one, passing over finished series when the list
    /// skips them, unless every one is finished.
    /// `isFinished` defaults to what the list saved; the app passes one
    /// that also knows the reading done since (the posters' check).
    func readingListStart(_ sorted: [ListedSeries], list id: UUID, profile: UUID,
                          isFinished: (ListedSeries) -> Bool = { $0.isFinished }) -> ListedSeries? {
        guard readingListSkipsFinished(id, profile: profile) else { return sorted.first }
        return sorted.first { !isFinished($0) } ?? sorted.first
    }

    /// The series reading moves on to after the last chapter of `ref`, in a
    /// list Start Reading opened: the next one in `queue` (the list's series
    /// in the order Start Reading saw), passing over finished series when
    /// the list skips them. Nil after the last one; it never goes round
    /// again to the start.
    static func readingListNext(_ queue: [ListedSeries], after ref: SeriesRef, skipsFinished: Bool,
                                isFinished: (ListedSeries) -> Bool = { $0.isFinished }) -> ListedSeries? {
        guard let i = queue.firstIndex(where: { $0.series.ref == ref }) else { return nil }
        let rest = queue[(i + 1)...].filter { $0.series.ref != ref }
        return skipsFinished ? rest.first { !isFinished($0) } : rest.first
    }

    /// The sort a list uses: its own, else the profile's default. A smart
    /// list has no List Order, and uses the built-in default instead.
    func readingListSort(_ id: UUID, profile: UUID) -> ReadingListSort {
        let list = readingList(id, profile: profile)
        let sort = list?.sort ?? readingListDefaultSort(profile: profile)
        if list?.rules?.onlyFavorites == false, [.listOrder, .dateAdded].contains(sort.key) {
            return ReadingListSort(key: .serverAdded, ascending: false)
        }
        return list?.isSmart == true && sort.key == .listOrder ? .default : sort
    }

    /// Every series of a list in list order, hidden or not. Favorites give
    /// the freshest title, cover and counts. A smart list from the whole
    /// library shows `library`, what its servers last answered
    /// (`SmartListMatches`): that is never saved here.
    func readingListEntries(_ id: UUID, profile: UUID, library: [SeriesSummary] = []) -> [ListedSeries] {
        guard let data = profileData[profile.uuidString], let lists = data.readingLists,
              let list = lists.list(id) else { return [] }
        if let rules = list.rules {
            return rules.onlyFavorites ? smartListEntries(rules, favorites: data.favorites, profile: profile) : library.map(ListedSeries.init(library:))
        }
        let favorites = Dictionary(data.favorites.map { ($0.series.ref, $0) }, uniquingKeysWith: { a, _ in a })
        return list.items.compactMap { item in
            if var f = favorites[item.ref] {
                // A favorite refreshed before it knew its server date can
                // borrow the one saved with the list.
                f.series.serverAddedAt = f.series.serverAddedAt ?? lists.series[item.ref.storageKey]?.serverAddedAt
                return ListedSeries(series: f.series, addedAt: item.addedAt, latestChapterAt: f.latestChapterAt,
                                        unreadChapters: f.unreadChapters ?? f.series.unreadChapterCount)
            }
            guard let series = lists.series[item.ref.storageKey] else { return nil }
            return ListedSeries(series: series, addedAt: item.addedAt,
                                    unreadChapters: series.unreadChapterCount)
        }
    }

    /// A list's series from servers and libraries the profile uses, in
    /// list order. The content filter isn't applied here.
    func visibleReadingListEntries(_ id: UUID, profile: UUID, library: [SeriesSummary] = []) -> [ListedSeries] {
        readingListEntries(id, profile: profile, library: library).filter {
            !hidesServer($0.series.ref.serverID, from: profile)
                && imports($0.series, profile: profile)
        }
    }

    /// A list's series the profile may see, in list order. Like Favorites,
    /// a list is a Library-style list: with `maxLevel` `.blurred` (the list
    /// page) Blurred series are included, to be drawn blurred; pass
    /// `.visible` for covers, counts shown outside the list and anything on
    /// Home. Hidden series are never included but stay saved, so they come
    /// back if the level changes. `gates` maps server ids to
    /// `MangaServer.seriesGate(for:)`; with an active filter, servers
    /// missing from it show none of their series.
    func visibleReadingListEntries(_ id: UUID, profile: UUID, gates: [UUID: SeriesGate],
                                   upTo maxLevel: ContentLevel = .blurred, library: [SeriesSummary] = []) -> [ListedSeries] {
        let entries = visibleReadingListEntries(id, profile: profile, library: library)
        let allowed = Set(ContentVisibility.visible(entries.map(\.series),
                                                    filter: { contentFilter(profile: profile, server: $0) },
                                                    gates: gates, upTo: maxLevel).map(\.ref))
        return entries.filter { allowed.contains($0.series.ref) }
    }

    /// The Favorites that match a smart list's rules, in the order they
    /// were favorited (a smart list's "List Order"); "Added" is when each
    /// was favorited. A favorite whose series page hasn't loaded yet has
    /// only its authors and unread count to go on, so it is left out of a
    /// list whose rules ask about anything else (otherwise it would pass
    /// every "is not" rule).
    private func smartListEntries(_ rules: SmartListRules, favorites: [Favorite], profile: UUID) -> [ListedSeries] {
        favorites.compactMap { f in
            let unread = f.unreadChapters ?? f.series.unreadChapters ?? f.series.unreadCount
            guard f.facts != nil || !rules.needsDetails else { return nil }
            let facts = f.facts ?? SeriesFacts(authors: f.series.authors ?? [])
            guard rules.matches(facts, unread: unread, context: smartListContext(f, profile: profile)) else { return nil }
            return ListedSeries(series: f.series, addedAt: f.addedAt, latestChapterAt: f.latestChapterAt,
                                unreadChapters: unread)
        }
    }

    private func smartListContext(_ f: Favorite, profile: UUID) -> SmartListContext {
        let read = progress(f.series.ref, profile: profile)?.updatedAt
        var context = SmartListContext(f.series, server: server(f.series.ref.serverID)?.name,
                                       lastRead: read == .distantPast ? nil : read)
        context.updated = f.latestChapterAt ?? context.updated
        context.chapters = context.chapters ?? f.facts?.chapterCount
        return context
    }

    /// The names the rule editor's value picker offers for a field: what
    /// the profile's favorites have (their saved details), most used first.
    /// Favorites on servers or libraries the profile doesn't use are left
    /// out, and so is every favorite with a genre or tag Hidden for the
    /// profile, so a picker never shows what the profile may not see.
    func smartListSuggestions(for field: SmartListField, profile: UUID) -> [SmartListSuggestion] {
        guard let data = profileData[profile.uuidString] else { return [] }
        let names: [[String]] = data.favorites.compactMap { f in
            let server = f.series.ref.serverID
            guard !hidesServer(server, from: profile),
                  imports(f.series, profile: profile) else { return nil }
            let facts = f.facts ?? SeriesFacts(authors: f.series.authors ?? [])
            let filter = contentFilter(profile: profile, server: server)
            guard filter.level(genres: facts.genres, tags: facts.tags) < .hidden else { return nil }
            return SmartListRule.names(of: field, in: facts, context: smartListContext(f, profile: profile))
        }
        return SmartListSuggestions.values(names)
    }

    /// `entries` (in list order) in the list's sort; a smart list's limit
    /// keeps the first ones in that sort.
    func sorted(_ entries: [ListedSeries], list id: UUID, profile: UUID) -> [ListedSeries] {
        let sorted = readingListSort(id, profile: profile).sorted(entries, lastRead: { progress($0, profile: profile)?.updatedAt })
        return readingList(id, profile: profile)?.rules?.limited(sorted) ?? sorted
    }

    // MARK: Lists

    /// Makes a list at the end. Nil when the name is empty or taken.
    @discardableResult
    mutating func createReadingList(named raw: String, profile: UUID, id: UUID = UUID(), now: Date = Date()) -> ReadingList? {
        guard let name = ReadingList.cleanName(raw),
              !isReadingListNameTaken(name, profile: profile) else { return nil }
        let list = ReadingList(id: id, name: name, order: readingLists(profile: profile).count,
                               createdAt: now, modifiedAt: now)
        mutateReadingLists(profile, now: now) { $0.lists.append(list) }
        return list
    }

    /// Makes a smart list at the end: the profile's Favorites that match
    /// `rules`. Nil when the name is empty or taken.
    @discardableResult
    mutating func createSmartList(named raw: String, rules: SmartListRules, sort: ReadingListSort? = nil,
                                  profile: UUID, id: UUID = UUID(), now: Date = Date()) -> ReadingList? {
        guard let name = ReadingList.cleanName(raw),
              !isReadingListNameTaken(name, profile: profile) else { return nil }
        let list = ReadingList(id: id, name: name, sort: sort, order: readingLists(profile: profile).count,
                               createdAt: now, modifiedAt: now, rules: rules)
        mutateReadingLists(profile, now: now) { $0.lists.append(list) }
        return list
    }

    /// Replaces a smart list's rules. Does nothing to a list of picked
    /// series.
    mutating func setSmartListRules(_ rules: SmartListRules, list id: UUID, profile: UUID, now: Date = Date()) {
        guard let list = readingList(id, profile: profile), list.isSmart, list.rules != rules else { return }
        mutateList(id, profile, now: now) { $0.rules = rules }
    }

    /// False when the name is empty or another list has it.
    @discardableResult
    mutating func renameReadingList(_ id: UUID, to raw: String, profile: UUID, now: Date = Date()) -> Bool {
        guard let name = ReadingList.cleanName(raw), readingList(id, profile: profile) != nil,
              !isReadingListNameTaken(name, except: id, profile: profile) else { return false }
        mutateList(id, profile, now: now) { $0.name = name }
        return true
    }

    mutating func deleteReadingList(_ id: UUID, profile: UUID, now: Date = Date()) {
        mutateReadingLists(profile, now: now) { $0.lists.removeAll { $0.id == id } }
    }

    /// A copy right after the original, named "<name> 2" (or 3…), with the
    /// same series, order and sort.
    @discardableResult
    mutating func duplicateReadingList(_ id: UUID, profile: UUID, newID: UUID = UUID(), now: Date = Date()) -> ReadingList? {
        guard let lists = profileData[profile.uuidString]?.readingLists, let original = lists.list(id) else { return nil }
        var copy = original
        copy.id = newID
        copy.name = lists.freeName(String(original.name.prefix(ReadingList.maxNameLength - 4)))
        copy.createdAt = now
        copy.modifiedAt = now
        moveAside(after: original.order, profile, now: now)
        copy.order = original.order + 1
        mutateReadingLists(profile, now: now) { $0.lists.append(copy) }
        return readingList(newID, profile: profile)
    }

    /// Moves a list to `index` among the profile's lists.
    mutating func moveReadingList(_ id: UUID, to index: Int, profile: UUID, now: Date = Date()) {
        mutateReadingLists(profile, now: now) { lists in
            guard let from = lists.lists.firstIndex(where: { $0.id == id }) else { return }
            let list = lists.lists.remove(at: from)
            lists.lists.insert(list, at: min(max(0, index), lists.lists.count))
            // `normalize` sorts by `order`: renumber by the new places and
            // stamp only the lists that moved.
            for i in lists.lists.indices where lists.lists[i].order != i {
                lists.lists[i].order = i
                lists.lists[i].modifiedAt = now
            }
        }
    }

    // MARK: Series

    /// Adds a series to the end of a list, or takes it out. Being in a
    /// list doesn't make a series a favorite, and removing it from a list
    /// never touches Favorites.
    mutating func setSeries(_ series: SeriesSummary, inReadingList id: UUID, _ member: Bool, profile: UUID, now: Date = Date()) {
        guard let list = readingList(id, profile: profile), !list.isSmart,
              list.contains(series.ref) != member else { return }
        mutateReadingLists(profile, now: now) { lists in
            guard let i = lists.lists.firstIndex(where: { $0.id == id }) else { return }
            if member {
                lists.lists[i].items.append(ReadingListItem(ref: series.ref, addedAt: now))
                var saved = series
                // A Home feed's date isn't part of the series.
                saved.feedDate = nil
                lists.series[series.ref.storageKey] = saved
            } else {
                lists.lists[i].items.removeAll { $0.ref == series.ref }
            }
            lists.lists[i].modifiedAt = now
        }
    }

    /// Undo for Remove from List: puts the series back in its old place
    /// (`before` is the list as it was), with its date added. Other changes
    /// made to the list since stay.
    mutating func restoreSeries(_ series: SeriesSummary, inReadingList before: ReadingList, profile: UUID, now: Date = Date()) {
        guard let index = before.items.firstIndex(where: { $0.ref == series.ref }) else { return }
        let item = before.items[index]
        mutateReadingLists(profile, now: nil) { lists in
            guard let i = lists.lists.firstIndex(where: { $0.id == before.id }),
                  !lists.lists[i].contains(series.ref) else { return }
            var saved = series
            saved.feedDate = nil
            lists.series[series.ref.storageKey] = saved
            lists.lists[i].items.insert(item, at: min(index, lists.lists[i].items.count))
            lists.lists[i].modifiedAt = now
        }
    }

    /// Moves a series within its list to just before `other`; nil moves it
    /// to the end. Callers pass the neighbour as shown, so series hidden
    /// from the profile keep their places.
    mutating func moveSeries(_ ref: SeriesRef, before other: SeriesRef?, inReadingList id: UUID, profile: UUID, now: Date = Date()) {
        guard ref != other else { return }
        mutateList(id, profile, now: now) { list in
            guard let from = list.items.firstIndex(where: { $0.ref == ref }) else { return }
            let before = list.items.map(\.ref)
            let item = list.items.remove(at: from)
            let to = other.flatMap { o in list.items.firstIndex { $0.ref == o } } ?? list.items.count
            list.items.insert(item, at: to)
            if list.items.map(\.ref) == before { list.modifiedAt = nil }
        }
    }

    /// Moves a series by hand (its hold menu or the Reorder page) and puts
    /// the list in List Order, the order the move is made in, keeping its
    /// direction when it already was (`ReadingListMove` and
    /// `ReadingListMoveTarget.drag` work out `target`).
    mutating func moveSeries(_ ref: SeriesRef, to target: ReadingListMoveTarget, inReadingList id: UUID,
                             profile: UUID, now: Date = Date()) {
        let sort = readingListSort(id, profile: profile)
        if sort.key != .listOrder {
            setReadingListSort(ReadingListSort(key: .listOrder, ascending: true), list: id, profile: profile, now: now)
        }
        moveSeries(ref, before: target.neighbour, inReadingList: id, profile: profile, now: now)
    }

    /// Keeps the saved title, cover and counts of a listed series fresh
    /// (the series page calls this with what the server just sent).
    mutating func refreshListedSeries(_ series: SeriesSummary, profile: UUID) {
        let key = series.ref.storageKey
        guard var lists = profileData[profile.uuidString]?.readingLists, let old = lists.series[key] else { return }
        var saved = series
        saved.feedDate = nil
        guard saved != old else { return }
        lists.series[key] = saved
        mutateData(profile) { $0.readingLists = lists }
    }

    /// Keeps the server dates of a listed series fresh from its series
    /// detail (with `updateFavorite(from:)`), for Date Added and Last
    /// Updated.
    mutating func refreshListedSeriesDates(from detail: SeriesDetail, profile: UUID) {
        let key = detail.summary.ref.storageKey
        guard var lists = profileData[profile.uuidString]?.readingLists, var saved = lists.series[key] else { return }
        saved.serverAddedAt = detail.serverAddedDate ?? saved.serverAddedAt
        saved.latestChapterAt = detail.latestChapterDate ?? saved.latestChapterAt
        guard saved != lists.series[key] else { return }
        lists.series[key] = saved
        mutateData(profile) { $0.readingLists = lists }
    }

    // MARK: Sort

    /// Sets a list's own sort; nil goes back to the profile's default.
    mutating func setReadingListSort(_ sort: ReadingListSort?, list id: UUID, profile: UUID, now: Date = Date()) {
        guard let list = readingList(id, profile: profile), list.sort != sort else { return }
        mutateList(id, profile, now: now) { $0.sort = sort }
    }

    /// Shuffle: the list goes to Random with a new seed.
    mutating func shuffleReadingList(_ id: UUID, profile: UUID, seed: UInt64 = RandomOrder.newSeed(), now: Date = Date()) {
        setReadingListSort(.shuffled(seed: seed), list: id, profile: profile, now: now)
    }

    /// Sets the sort of lists without their own; nil (or the built-in
    /// default) clears it.
    mutating func setReadingListDefaultSort(_ sort: ReadingListSort?, profile: UUID) {
        mutateReadingLists(profile, now: nil) { $0.defaultSort = sort == .default ? nil : sort }
    }

    // MARK: Start Reading

    /// Sets whether Start Reading on this list passes over finished
    /// series; nil goes back to the profile's default.
    mutating func setReadingListSkipsFinished(_ skips: Bool?, list id: UUID, profile: UUID, now: Date = Date()) {
        guard let list = readingList(id, profile: profile), list.skipsFinished != skips else { return }
        mutateList(id, profile, now: now) { $0.skipsFinished = skips }
    }

    /// Sets whether Start Reading passes over finished series in lists that
    /// don't say; the built-in default clears it.
    mutating func setReadingListDefaultSkipsFinished(_ skips: Bool, profile: UUID) {
        mutateReadingLists(profile, now: nil) {
            $0.skipsFinished = skips == ReadingLists.skipsFinishedByDefault ? nil : skips
        }
    }

    /// Sets when reading this list moves on to its next series (0 after
    /// the last chapter, else after that many chapters); nil goes back to
    /// the profile's default.
    mutating func setReadingListMoveOnAfter(_ chapters: Int?, list id: UUID, profile: UUID, now: Date = Date()) {
        let chapters = chapters.map(ListMoveOn.clamped)
        guard let list = readingList(id, profile: profile), list.moveOnAfter != chapters else { return }
        mutateList(id, profile, now: now) { $0.moveOnAfter = chapters }
    }

    /// Sets when reading moves on to the next series in lists that don't
    /// say; after the last chapter (the built-in default) clears it.
    mutating func setReadingListDefaultMoveOnAfter(_ chapters: Int, profile: UUID) {
        let chapters = ListMoveOn.clamped(chapters)
        mutateReadingLists(profile, now: nil) {
            $0.moveOnAfter = chapters == ListMoveOn.afterLastChapter ? nil : chapters
        }
    }

    /// Turns "Also Add to Favorites?" on or off; on clears it.
    mutating func setReadingListOffersFavorites(_ offers: Bool, profile: UUID) {
        mutateReadingLists(profile, now: nil) { $0.offersFavorites = offers ? nil : false }
    }

    // MARK: Helpers

    private mutating func mutateReadingLists(_ profile: UUID, now: Date?, _ change: (inout ReadingLists) -> Void) {
        mutateData(profile) { data in
            var lists = data.readingLists ?? ReadingLists()
            change(&lists)
            lists.normalize(now: now)
            data.readingLists = lists.isEmpty ? nil : lists
        }
    }

    /// Changes one list and stamps it, unless `change` clears the stamp to
    /// say nothing changed.
    private mutating func mutateList(_ id: UUID, _ profile: UUID, now: Date, _ change: (inout ReadingList) -> Void) {
        mutateReadingLists(profile, now: now) { lists in
            guard let i = lists.lists.firstIndex(where: { $0.id == id }) else { return }
            let stamp = lists.lists[i].modifiedAt
            lists.lists[i].modifiedAt = now
            change(&lists.lists[i])
            if lists.lists[i].modifiedAt == nil { lists.lists[i].modifiedAt = stamp }
        }
    }

    /// Makes room after place `order` by moving later lists one down.
    private mutating func moveAside(after order: Int, _ profile: UUID, now: Date) {
        mutateData(profile) { data in
            guard var lists = data.readingLists else { return }
            for i in lists.lists.indices where lists.lists[i].order > order {
                lists.lists[i].order += 1
                lists.lists[i].modifiedAt = now
            }
            data.readingLists = lists
        }
    }
}

/// When reading a list (Start Reading) moves on from a series to the
/// list's next one (John, 2026-12-21): after the series' last chapter, or
/// after a number of chapters, with the chance to keep reading the series.
/// Saved as a number of chapters, 0 meaning after the last one.
public enum ListMoveOn {
    /// Moves on only after the series' last chapter.
    public static let afterLastChapter = 0
    /// The most chapters a list can ask for before moving on.
    public static let maximum = 50
    /// The counts the pickers offer.
    public static let choices = [1, 2, 3, 4, 5, 10, 20]

    /// A saved count within 0...`maximum` (a negative one reads as after
    /// the last chapter).
    public static func clamped(_ chapters: Int) -> Int {
        min(max(chapters, afterLastChapter), maximum)
    }

    /// Whether, reading from the chapter at `start` (the one the list
    /// opened, index in reading order), the chapter at `index` is where the
    /// list moves on: every `chapters`-th one read. Never for 0 (after the
    /// last chapter, which needs no count), nor before `start`.
    public static func movesOn(after index: Int, start: Int, chapters: Int) -> Bool {
        guard chapters > afterLastChapter, index >= start else { return false }
        return (index - start + 1) % chapters == 0
    }

    /// "Last Chapter", "1 Chapter", "3 Chapters", after "Next Series After"
    /// (short, so the Settings row shows both on an iPhone).
    public static func label(_ chapters: Int) -> String {
        switch chapters {
        case afterLastChapter: return "Last Chapter"
        case 1: return "1 Chapter"
        default: return "\(chapters) Chapters"
        }
    }
}
