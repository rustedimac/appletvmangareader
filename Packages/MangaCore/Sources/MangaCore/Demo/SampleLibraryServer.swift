import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An offline server with generated, neutral content. The app uses it for
/// UI tests (`-uiTesting -demoServers`) and SwiftUI previews, so screens
/// can be exercised without a real Kavita or Suwayomi server.
///
/// Series ids are "1"..."seriesCount". Titles cycle through a fixed word
/// list ("Lantern Chronicles 3"), so a search for a word matches every
/// eighth series. Category "all" holds every series; "short" holds the
/// series whose id is a multiple of 3. `categoryScope` limits feeds, search
/// and categories the way the real clients do; `scoped(to:)` makes a copy
/// that shares progress.
public final class SampleLibraryServer: MangaServer, @unchecked Sendable {
    public static let words = ["Ember", "Harbor", "Lantern", "Meadow", "Orbit", "Summit", "Willow", "Zephyr"]

    public let config: ServerConfig
    public let seriesCount: Int
    /// Extra categories ("Shelf 1", "Shelf 2", …) holding every series, for
    /// layouts with more categories than fit on one row.
    public var extraCategories = 0
    /// Added before every response, to exercise loading states.
    public let latency: Duration

    /// Library ids to show; nil shows both.
    public let categoryScope: Set<String>?
    /// Thrown by every call when set, to show a server's error state
    /// (`.missingCredential` for "isn't signed in").
    public let failure: MangaError?
    private let store: ProgressStore

    /// Reading progress, shared by every scoped copy of one demo server.
    final class ProgressStore: @unchecked Sendable {
        let lock = NSLock()
        /// chapterID → (zero-based page, completed)
        var progress: [String: (page: Int, completed: Bool)] = [:]
        var lastReadSeries: [String] = []
        var unreachable = false
        var books = false
        var releases = false
        var longText = false
        var volumes = false
        var newChapters = false
        var weeklyChapters = false
        var pageBase: URL?
    }

    /// Release-group UI tests (`-demoReleases`, docs/RELEASE_GROUPS.md):
    /// series 1 has chapters from two teams, Lantern Scans (1-3, 5, 6) and
    /// Harbor Team (1, 2, 4), so the Release menu shows and a picked team
    /// has a gap to fill. Shared by every scoped copy.
    public var mixesReleases: Bool {
        get { store.lock.withLock { store.releases } }
        set { store.lock.withLock { store.releases = newValue } }
    }

    /// Cut-off text checks (`-demoLongText`, with `mixesReleases`): series
    /// 1's chapter titles and team names are long enough that a row cuts
    /// them, so the way to the whole text can be tested. Shared by every
    /// scoped copy.
    public var usesLongText: Bool {
        get { store.lock.withLock { store.longText } }
        set { store.lock.withLock { store.longText = newValue } }
    }

    /// Group by Volume checks (`-demoVolumes`): every chapter but the last
    /// is in a volume of two ("Vol 1": chapters 1 and 2, "Vol 2": 3 and
    /// 4, …), and the last is in none yet, as a running series' newest
    /// chapter is. Shared by every scoped copy.
    public var groupsVolumes: Bool {
        get { store.lock.withLock { store.volumes } }
        set { store.lock.withLock { store.volumes = newValue } }
    }

    /// New chapters of favorites (`-demoUpdates`): the last chapters of
    /// series 1 to 4 arrived hours before launch (2, 3, 1 and 2 of them,
    /// series 1's most recently). Shared by every scoped copy.
    public var hasNewChapters: Bool {
        get { store.lock.withLock { store.newChapters } }
        set { store.lock.withLock { store.newChapters = newValue } }
    }

    /// A chapter a week (`-demoUpcoming`): each series' newest came out as
    /// many days before launch as its number, its first one years ago.
    /// Shared by every scoped copy.
    public var hasWeeklyChapters: Bool {
        get { store.lock.withLock { store.weeklyChapters } }
        set { store.lock.withLock { store.weeklyChapters = newValue } }
    }
    private static let launch = Date()

    /// Background-download checks (`-downloadsDemoPageHost`): page URLs on
    /// this host instead of the demo address, so a real HTTP server serves
    /// them. Shared by every scoped copy.
    public var pageBase: URL? {
        get { store.lock.withLock { store.pageBase } }
        set { store.lock.withLock { store.pageBase = newValue } }
    }

    /// Book-download UI tests (`-downloadsDemoBooks`): every chapter is an
    /// EPUB, handed out as one file (`bookFile(for:)`). Shared by every
    /// scoped copy.
    public var servesBooks: Bool {
        get { store.lock.withLock { store.books } }
        set { store.lock.withLock { store.books = newValue } }
    }

    /// Offline-download UI tests (`-downloadsDemo`): while true, every
    /// call fails as if the server were switched off. Shared by every
    /// scoped copy.
    public var isUnreachable: Bool {
        get { store.lock.withLock { store.unreachable } }
        set { store.lock.withLock { store.unreachable = newValue } }
    }

    public init(config: ServerConfig, seriesCount: Int = 90, latency: Duration = .milliseconds(150),
                categoryScope: Set<String>? = nil, failure: MangaError? = nil) {
        self.config = config
        self.seriesCount = seriesCount
        self.latency = latency
        self.categoryScope = categoryScope
        self.failure = failure
        self.store = ProgressStore()
    }

    private init(copying other: SampleLibraryServer, categoryScope: Set<String>?) {
        config = other.config
        seriesCount = other.seriesCount
        extraCategories = other.extraCategories
        latency = other.latency
        failure = other.failure
        self.categoryScope = categoryScope
        store = other.store
    }

    /// The same server and progress, showing only `scope`.
    public func scoped(to scope: Set<String>?) -> SampleLibraryServer {
        SampleLibraryServer(copying: self, categoryScope: scope)
    }

    /// Marks every chapter of a series read, as if the user had finished
    /// it (UI tests for the Up to Date row).
    public func markAllRead(seriesID: String) {
        guard let n = Int(seriesID), (1...seriesCount).contains(n) else { return }
        store.lock.withLock {
            for c in 1...Self.chapterCount(for: n) { store.progress["\(n)-\(c)"] = (page: 19, completed: true) }
        }
    }

    /// Made-up Korean and Japanese titles for `mixedScriptTitles`.
    public static let koreanWords = ["가을 바다", "까치 정원", "나무 그늘", "달빛 소년", "바람의 노래", "새벽 기차", "하늘 우체국"]
    public static let japaneseWords = ["あおい空", "かぜの音", "さくら通り", "ソラの手紙", "はなび", "ミライ日記", "夜の港"]

    /// `-demoMixedScripts`: every third series gets a Korean title and
    /// every third a Japanese one, for the multi-script quick index. Set
    /// once at launch.
    public static var mixedScriptTitles = false
    /// Covers at `<coverBase>/<n>.jpg` (`-demoCoverBase`, speed tests that
    /// serve covers from the Mac); nil gives series no cover.
    public static var coverBase: URL?

    /// How long the demo takes to say how a series reads
    /// (`-demoReadingStyleWait`, a server that doesn't answer as a chapter opens).
    public static var readingStyleWait = Duration.zero

    public func readingStyle(for series: SeriesSummary) async -> LibraryReadingStyle? {
        if Self.readingStyleWait > .zero { try? await Task.sleep(for: Self.readingStyleWait) }
        return series.serverReadingStyle
    }

    /// With `mixedScriptTitles`, the demo answers like Suwayomi: the exact
    /// letters its titles start with. Otherwise nil, like Kavita.
    public func titleIndexLetters(in category: MangaCategory, filter: LibraryFilter) async throws -> Set<String>? {
        guard Self.mixedScriptTitles else { return nil }
        let ids = Array(1...seriesCount).filter { category.id != "short" || $0 % 3 == 0 }
        return AlphabetIndex.lettersPresent(in: ids.map(Self.title(for:)))
    }

    public static func title(for n: Int) -> String {
        if n == 7, ProcessInfo.processInfo.arguments.contains("-demoLongTitle") {
            return "The Lighthouse Keeper's Youngest Daughter and the Winter That Forgot to End, Collected Edition"
        }
        if mixedScriptTitles {
            switch n % 3 {
            case 1: return "\(koreanWords[(n / 3) % koreanWords.count]) \(n)"
            case 2: return "\(japaneseWords[(n / 3) % japaneseWords.count]) \(n)"
            default: break
            }
        }
        return "\(words[(n - 1) % words.count]) Chronicles \(n)"
    }

    public static func chapterCount(for n: Int) -> Int {
        longSeriesChapters > 0 ? longSeriesChapters : 3 + n % 12
    }

    /// UI tests of the chapter list's fast navigation (`-demoLongSeries
    /// <count>`): every series has this many chapters. 0 keeps the usual
    /// few.
    public static var longSeriesChapters = 0

    /// Even series are ongoing, odd ones completed, except every fifth
    /// series is on hiatus and every seventh cancelled.
    public static func status(for n: Int) -> PublicationStatus {
        if n % 7 == 0 { return .cancelled }
        if n % 5 == 0 { return .hiatus }
        return n % 2 == 0 ? .ongoing : .completed
    }

    public static let genreNames = ["Adventure", "Comedy", "Mystery"]

    /// "Demo" plus one of `genreNames`, by id. Multiples of 5 are also
    /// "Horror", for content-filter tests.
    public static func genres(for n: Int) -> [String] {
        [genreNames[n % genreNames.count], "Demo"] + (n % 5 == 0 ? ["Horror"] : []) + (manyTags ? extraGenres : [])
    }

    /// A dozen more genres on every series (`-demoManyTags`), so the
    /// series page's tags wrap to more than one row.
    public static var manyTags = false
    static let extraGenres = ["Slice of Life", "Psychological", "Historical", "Supernatural", "Martial Arts",
                              "School Life", "Science Fiction", "Sports", "Drama", "Romance", "Thriller", "Fantasy"]

    /// Every series is in "all"; multiples of 3 are also in "short".
    public static func categoryIDs(for n: Int) -> [String] {
        n % 3 == 0 ? ["all", "short"] : ["all"]
    }

    /// Multiples of 6 are tagged "Cliffhanger".
    public static func tags(for n: Int) -> [String] { n % 6 == 0 ? ["Cliffhanger"] : [] }

    /// Age ratings (demo Kavita only): multiples of 7 are Mature 17+,
    /// multiples of 11 unrated, the rest Everyone.
    public static func ageRating(for n: Int) -> AgeRating {
        if n % 7 == 0 { return .mature17Plus }
        if n % 11 == 0 { return .unknown }
        return .everyone
    }

    func summary(_ n: Int) -> SeriesSummary {
        let read = chapters(n).filter(\.isRead).count
        var s = SeriesSummary(ref: SeriesRef(serverID: config.id, seriesID: String(n)),
                              title: Self.title(for: n), coverURL: Self.coverBase?.appendingPathComponent("\(n).jpg"),
                              unreadCount: Self.chapterCount(for: n) - read, libraryID: "all",
                              categoryIDs: Self.categoryIDs(for: n),
                              pageCount: Self.chapterCount(for: n) * 20,
                              chapterCount: Self.chapterCount(for: n))
        s.authors = Self.authors(for: n)
        (s.writers, s.artists) = credits(n)
        if Self.formatTags { s.format = n.isMultiple(of: 2) ? .pdf : .epub }
        if Self.listsPages {
            s.pagesRead = read * 20
            s.chapterCount = nil
        }
        return s
    }

    /// Listings count pages, not chapters, as Kavita's do
    /// (`-demoPageCounts`): posters ask for their chapter count.
    public static var listsPages = false

    /// Format tags on the covers (`-demoCoverTags`): odd series say
    /// "EPUB", even ones "PDF", for checking the cover's bottom tags. Only
    /// the listing changes; chapters still open as pictures.
    public static var formatTags = false

    /// The series' writers: "Demo Author" for every series, or with
    /// `variedAuthors` made-up names, where every thirteenth series has
    /// none (an empty author line, last in the Author sort).
    public static func authors(for n: Int) -> [String] {
        guard variedAuthors else { return [author] }
        if n % 13 == 0 { return [] }
        return [authorNames[(n * 5) % authorNames.count]]
    }

    /// Different made-up writers per series (`-demoAuthors`), for trying
    /// and testing the Author sort. Off, every series is by `author`.
    public static var variedAuthors = false

    static let authorNames = ["Mira Tolland", "Oskar Venn", "Ada Quillon", "Juno Prask", "Teo Brannick",
                              "Lys Okafor", "Remy Calder", "Ines Varga", "Pax Holloway"]

    func chapters(_ n: Int) -> [Chapter] {
        let ref = SeriesRef(serverID: config.id, seriesID: String(n))
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        if n == 1 && mixesReleases {
            let releases: [(Int, String, String)] = [
                (1, "L", "Lantern Scans"), (1, "H", "Harbor Team"), (2, "L", "Lantern Scans"), (2, "H", "Harbor Team"),
                (3, "L", "Lantern Scans"), (4, "H", "Harbor Team"), (5, "L", "Lantern Scans"), (6, "L", "Lantern Scans"),
            ]
            let long = usesLongText
            return releases.map { c, tag, team in
                let id = "\(n)-\(c)\(tag)"
                let p = store.lock.withLock { store.progress[id] }
                let title = long ? "Chapter \(c) - The Long Walk Home Along the Harbor Wall After the Lantern Festival" : "Chapter \(c)"
                let group = long ? "\(team) and the Night Harbor Translation Collective" : team
                return Chapter(id: id, seriesRef: ref, title: title, number: Double(c), pageCount: 20,
                               lastPageRead: p?.page ?? 0, isRead: p?.completed ?? false,
                               updatedAt: base.addingTimeInterval(Double(n * 1000 + c)), group: group, chapterNumber: Double(c))
            }
        }
        let count = Self.chapterCount(for: n)
        let volumes = groupsVolumes, weekly = hasWeeklyChapters
        let new = hasNewChapters && n <= 4 ? n % 3 + 1 : 0
        return (1...count).map { c in
            let id = "\(n)-\(c)"
            let p = store.lock.withLock { store.progress[id] }
            return Chapter(id: id, seriesRef: ref, title: "Chapter \(c)", number: Double(c), pageCount: 20,
                           lastPageRead: p?.page ?? 0, isRead: p?.completed ?? false,
                           updatedAt: weekly && c > 1 ? Self.launch.addingTimeInterval(Double((c - count) * 7 - n) * 86_400)
                               : base.addingTimeInterval(Double(n * 1000 + c)),
                           format: servesBooks ? .epub : nil,
                           chapterNumber: new > 0 ? Double(c) : nil,
                           volume: volumes && c < count ? Double((c + 1) / 2) : nil,
                           addedAt: c > count - new ? Self.launch.addingTimeInterval(Double(c - count - n * 3) * 3600) : nil)
        }
    }

    func wait() async throws {
        if latency > .zero { try await Task.sleep(for: latency) }
        if let failure { throw failure }
        if isUnreachable { throw URLError(.cannotConnectToHost) }
    }

    private func number(_ seriesID: String) throws -> Int {
        guard let n = Int(seriesID), (1...seriesCount).contains(n) else { throw MangaError.notFound }
        return n
    }

    public func validate() async throws -> String {
        try await wait()
        return "Demo server, \(seriesCount) series"
    }

    public func categories() async throws -> [MangaCategory] {
        try await wait()
        let scope = categoryScope
        let extras = (0..<extraCategories).map { MangaCategory(id: "shelf\($0 + 1)", name: "Shelf \($0 + 1)", order: 2 + $0) }
        return ([MangaCategory(id: "all", name: "All Series", order: 0),
                 MangaCategory(id: "short", name: "Every Third", order: 1)] + extras)
            .filter { scope?.contains($0.id) ?? true }
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: .default)
    }

    /// Title sorts use the titles' natural order (all "Ember" series, then
    /// "Harbor", ...); added and updated are newest id first; read is most
    /// recently read first, then by title.
    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: sort, filter: .empty)
    }

    public var libraryFilterSupport: LibraryFilterSupport {
        LibraryFilterSupport.all.union(config.kind == .suwayomi ? .missingNames : [.missingNames, .years, .languages])
    }

    /// 2010 to 2019, by id.
    public static func year(for n: Int) -> Int { 2010 + n % 10 }

    /// Every fourth series is Japanese, the rest English.
    public static func language(for n: Int) -> String { n % 4 == 0 ? "ja" : "en" }

    public func languages() async throws -> [String] {
        try await wait()
        return ["en", "ja"]
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                       filter: LibraryFilter) async throws -> Paged<SeriesSummary> {
        try await wait()
        let inCategory = Array(1...seriesCount).filter { category.id != "short" || $0 % 3 == 0 }
            .filter { filter.years?.contains(Self.year(for: $0)) ?? true }
            .filter { filter.languages.isEmpty || filter.languages.contains(Self.language(for: $0)) }
            .filter { n in
                let read = chapters(n).filter(\.isRead).count
                let total = Self.chapterCount(for: n)
                return filter.matches(status: Self.status(for: n), unread: total - read, total: total, genres: Self.genres(for: n))
            }
        let byTitle = AlphabetIndex.sortedByTitle(inCategory) { Self.title(for: $0) }
        let ids: [Int]
        switch sort {
        case .titleAscending, .random: ids = byTitle
        case .authorAscending, .authorDescending:
            ids = AuthorOrder.sorted(byTitle.map(summary), ascending: sort.ascending).compactMap { Int($0.ref.seriesID) }
        case .titleDescending: ids = byTitle.reversed()
        case .recentlyAdded, .recentlyUpdated: ids = inCategory.sorted(by: >)
        case .oldestAdded, .oldestUpdated: ids = inCategory
        case .recentlyRead, .oldestRead:
            let read = store.lock.withLock { store.lastReadSeries }.compactMap { Int($0) }.filter { inCategory.contains($0) }
            ids = (sort.ascending ? read.reversed() : read) + byTitle.filter { !read.contains($0) }
        }
        let start = max(0, (page - 1) * pageSize)
        guard start < ids.count else { return Paged(items: [], hasMore: false) }
        let end = min(ids.count, start + pageSize)
        return Paged(items: ids[start..<end].map(summary), hasMore: end < ids.count)
    }

    public func filterGenres(in category: MangaCategory) async throws -> [String] {
        try await wait()
        return LibraryFilter.genreList(Self.genreNames + ["Demo"])
    }

    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        try await wait()
        let ids: [Int]
        switch feed {
        case .continueReading:
            ids = store.lock.withLock { store.lastReadSeries }.compactMap { Int($0) }
        case .recentlyUpdated:
            ids = Array(stride(from: seriesCount, through: 1, by: -1))
        case .newlyAdded:
            ids = Array(stride(from: seriesCount - 5, through: 1, by: -2))
        }
        return Array(ids.map(summary).scoped(to: categoryScope).prefix(limit))
    }

    /// Every demo series is by this author (unless `variedAuthors`).
    static let author = "Demo Author"

    public func search(_ query: String) async throws -> [SeriesSummary] {
        try await wait()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        // Like the real servers: titles, then the author's series, then a
        // genre's (`SearchMatch`).
        let all = Array(1...seriesCount)
        let titles = all.filter { SearchMatch.titleRank(Self.title(for: $0), query: q) != nil }
        let byAuthor = all.filter { n in
            (Self.authors(for: n) + (credits(n).1 ?? [])).contains { SearchMatch.nameMatches($0, query: q) }
        }
        let byGenre = all.filter { Self.genres(for: $0).contains { SearchMatch.genreMatches($0, query: q) } }
        return SearchMatch.merge(titles.map(summary), byAuthor.map(summary), byGenre.map(summary))
            .scoped(to: categoryScope)
    }

    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail {
        try await wait()
        let n = try number(seriesID)
        var detail = SeriesDetail(summary: summary(n),
                            synopsis: "A generated demo series used to try out the app without a server. Number \(n) of \(seriesCount). "
                                + "Each one has a few short chapters of drawn test pages, so the paged and vertical readers, "
                                + "bookmarks, reading progress and the library's sort and filter options can all be tried "
                                + "before a real server is set up.",
                            authors: Self.authors(for: n), genres: Self.genres(for: n),
                            status: Self.status(for: n).title, chapters: chapters(n))
        // With varied authors, some series name an artist: another person,
        // or the writer again (shown with no role).
        (detail.writers, detail.artists) = credits(n)
        return detail
    }

    private func credits(_ n: Int) -> ([String]?, [String]?) {
        let writers = Self.authors(for: n)
        guard variedAuthorsArtist(n), !writers.isEmpty else { return (nil, nil) }
        return (writers, n % 3 == 1 ? [Self.artistNames[n % Self.artistNames.count]] : writers)
    }

    private func variedAuthorsArtist(_ n: Int) -> Bool { Self.variedAuthors && n % 3 != 0 }

    /// Made-up artists, long and CJK ones included, for the series page's
    /// Story / Art line.
    static let artistNames = ["Hoshino Kaede", "한서윤", "小森灯子", "Bartholomew Featherstonehaugh-Quill"]

    /// The first page when a real server serves the pages (`pageBase`);
    /// otherwise none, so tiles show their titles rather than a failed
    /// picture (the demo address answers nothing).
    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        pageBase?.appendingPathComponent("page/\(chapter.id)/0.png")
    }

    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        try await wait()
        return (0..<chapter.pageCount).map { i in
            PageDescriptor(index: i, url: (pageBase ?? config.baseURL).appendingPathComponent("page/\(chapter.id)/\(i).png"),
                           size: PageSize(width: 1000, height: 1500))
        }
    }

    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        // Saves take as long as reads, like a real server, so a reload
        // started while a save is in flight sees the old progress.
        try await wait()
        store.lock.withLock {
            store.progress[chapter.id] = (page, completed)
            store.lastReadSeries.removeAll { $0 == chapter.seriesRef.seriesID }
            store.lastReadSeries.insert(chapter.seriesRef.seriesID, at: 0)
        }
    }

    /// One request for all of them, as on Kavita and Suwayomi.
    public func markRead(chapters: [Chapter], libraryID: String?) async throws {
        guard let first = chapters.first else { return }
        try await wait()
        store.lock.withLock {
            for chapter in chapters { store.progress[chapter.id] = (max(0, chapter.pageCount - 1), true) }
            store.lastReadSeries.removeAll { $0 == first.seriesRef.seriesID }
            store.lastReadSeries.insert(first.seriesRef.seriesID, at: 0)
        }
    }

    /// Puts the first `count` series on Continue Reading, newest first, at
    /// different places: odd series partway through a chapter, even ones
    /// between two chapters (`-demoContinueReading`, for Home's Continue
    /// Reading cards and their screenshots).
    public func seedContinueReading(count: Int = 6) {
        let series = Array(1...max(1, min(count, seriesCount)))
        store.lock.withLock {
            for n in series {
                let current = min(Self.chapterCount(for: n), 2 + n % 3)
                for c in 1..<current { store.progress["\(n)-\(c)"] = (19, true) }
                if n % 2 == 1 { store.progress["\(n)-\(current)"] = (max(1, (n * 5 + 8) % 19), false) }
            }
            store.lastReadSeries = series.map(String.init)
        }
    }

    /// Marks the first `read` chapters of every series read and leaves the
    /// next one open at `page`, so UI tests start with progress to undo.
    public func seedProgress(read: Int, inProgressPage page: Int) {
        store.lock.withLock {
            for n in 1...seriesCount {
                for c in 1...min(read, Self.chapterCount(for: n)) { store.progress["\(n)-\(c)"] = (19, true) }
                if read < Self.chapterCount(for: n) { store.progress["\(n)-\(read + 1)"] = (page, false) }
            }
        }
    }

    public func markUnread(chapters: [Chapter]) async throws {
        try await wait()
        store.lock.withLock { for chapter in chapters { store.progress[chapter.id] = nil } }
    }

    public func markSeriesUnread(_ seriesID: String) async throws {
        try await wait()
        let prefix = "\(try number(seriesID))-"
        store.lock.withLock { store.progress = store.progress.filter { !$0.key.hasPrefix(prefix) } }
    }

    public func authorize(_ request: URLRequest) -> URLRequest { request }

    /// Genres and tags of the series in `categoryScope`, like the real
    /// clients: with only "short" (every third series) there's no Comedy or
    /// Mystery, and with nothing picked there's nothing.
    public func contentFacets() async throws -> ContentFacets {
        try await wait()
        let settings = ProfileServerSettings(selectedCategoryIDs: categoryScope)
        let shown = (1...seriesCount).filter { settings.includes(categories: Self.categoryIDs(for: $0)) }
        let kavita = config.kind == .kavita
        return ContentFacets(genres: Array(Set(shown.flatMap(Self.genres(for:)))).sorted(),
                             tags: kavita ? Array(Set(shown.flatMap(Self.tags(for:)))).sorted() : [],
                             supportsAgeRating: kavita)
    }

    /// The writers of the series in `categoryScope`.
    public func people() async throws -> [Person] {
        try await wait()
        let settings = ProfileServerSettings(selectedCategoryIDs: categoryScope)
        let shown = (1...seriesCount).filter { settings.includes(categories: Self.categoryIDs(for: $0)) }
        return Person.merged([shown.flatMap(Self.authors(for:)).map { Person(name: $0, roles: [.writer]) }])
    }

    /// Like the real clients: Suwayomi matches genres only.
    public func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        guard filter.isActive else { return [] }
        try await wait()
        let kavita = config.kind == .kavita
        return Set((1...seriesCount).filter { n in
            filter.hides(genres: Self.genres(for: n), tags: kavita ? Self.tags(for: n) : [],
                         ageRating: kavita ? Self.ageRating(for: n) : nil, supportsAgeRating: kavita)
        }.map(String.init))
    }
}

extension SampleLibraryServer {
    /// "Every Third" is a subset of "All Series".
    public var categoriesShareSeries: Bool { true }
}

extension SampleLibraryServer: BookFileSource {
    /// `https://demo.invalid/book/<chapter>.epub`: the app's demo transport
    /// answers it with `SampleBookFile.epub`.
    public func bookFile(for chapter: Chapter) async throws -> BookFileRequest {
        try await wait()
        guard servesBooks else { throw DownloadError.bookNotOffered }
        let url = config.baseURL.appendingPathComponent("book/\(chapter.id).epub")
        return BookFileRequest(request: URLRequest(url: url), kind: .epub)
    }
}
