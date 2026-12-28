import Foundation

/// What a smart list with Only Favorites off holds, as the servers last
/// answered. A disposable cache (the app keeps it in Caches), never part of
/// `AppState`, its backups or sync: a list can match thousands of series.
public struct SmartListMatches: Codable, Equatable, Sendable {
    /// What these are matches for: the profile, rules, sort and servers.
    public var key: String
    /// The first series in the list's sort, up to its limit.
    public var series: [SeriesSummary]
    /// How many match before the limit.
    public var total: Int
    /// Some series couldn't be checked, so `total` is "about".
    public var isEstimate: Bool
    /// Servers that aren't in the list, and why ("didn't answer").
    public var leftOut: [UUID: String]
    public var savedAt: Date

    public init(key: String, series: [SeriesSummary] = [], total: Int = 0, isEstimate: Bool = false,
                leftOut: [UUID: String] = [:], savedAt: Date = Date()) {
        self.key = key
        self.series = series
        self.total = total
        self.isEstimate = isEstimate
        self.leftOut = leftOut
        self.savedAt = savedAt
    }

    static let noAnswer = "didn't answer"

    /// A few minutes old at most, with every series checked and every
    /// server heard from: not worth asking again.
    public func isFresh(now: Date = Date()) -> Bool {
        isRecent(now: now) && !isEstimate && !leftOut.values.contains(Self.noAnswer)
    }

    /// A few minutes old at most, also when it's an estimate.
    public func isRecent(now: Date = Date()) -> Bool {
        now.timeIntervalSince(savedAt) < SmartListLibrary.Listings.lifetime
    }

    /// The Rules page's live count: "43 series", "About 43 series", or
    /// "100 of 312 series" when the limit cuts it.
    public static func label(total: Int, limit: Int?, isEstimate: Bool = false) -> String {
        if let limit, total > limit { return "\(limit.formatted()) of \(isEstimate ? "about " : "")\(total.formatted()) series" }
        return "\(isEstimate ? "About " : "")\(total.formatted()) series"
    }

    /// "Not included: Attic (didn't answer)." Nil with every server in.
    public func leftOutLine(servers: [ServerConfig]) -> String? {
        let parts = servers.compactMap { s in leftOut[s.id].map { "\(s.name) (\($0))" } }
        return parts.isEmpty ? nil : "Not included: \(parts.joined(separator: ", "))."
    }
}

/// Runs a smart list over the whole library: every server is asked for the
/// series each rule names (`LibraryFilter`), and the app combines the
/// answers. The Rules page's count is this same run, so what it says is
/// what the list shows.
public enum SmartListLibrary {
    /// A server, and a key for everything that changes what it lists
    /// (login, libraries picked, content filter).
    public struct Source: Sendable {
        public var server: MangaServer
        public var key: String
        public init(server: MangaServer, key: String) {
            self.server = server
            self.key = key
        }
    }

    /// What the app knows itself.
    public struct Local: Sendable {
        public var counts: [SeriesRef: SeriesCount]
        public var lastRead: [SeriesRef: Date]
        /// Keeps the counts a run fetched, so the next one gets further.
        public var saveCounts: @MainActor @Sendable ([SeriesRef: SeriesCount]) -> Void

        public init(counts: [SeriesRef: SeriesCount] = [:], lastRead: [SeriesRef: Date] = [:],
                    saveCounts: @escaping @MainActor @Sendable ([SeriesRef: SeriesCount]) -> Void = { _ in }) {
            self.counts = counts
            self.lastRead = lastRead
            self.saveCounts = saveCounts
        }
    }

    /// The servers' listings, kept a few minutes so changing one rule asks
    /// only about that rule.
    public actor Listings {
        static let lifetime: TimeInterval = 300
        private var lists: [String: WholeCategoryList] = [:]
        public init() {}

        func get(_ key: String) -> WholeCategoryList? {
            lists[key].flatMap { Date().timeIntervalSince($0.loadedAt) < Self.lifetime ? $0 : nil }
        }

        func set(_ key: String, _ list: WholeCategoryList) {
            // shortcut: keeps up to 16 listings, then starts over; evict the oldest if lists get more rules.
            if lists.count >= 16 { lists.removeAll() }
            lists[key] = list
        }

        /// Something was read there: what its listings say about it is old.
        public func forget(server id: UUID) { lists = lists.filter { !$0.key.contains(id.uuidString) } }
    }

    /// `previous` (an earlier run of the same key) stands in for a server
    /// that doesn't answer.
    public static func run(_ rules: SmartListRules, sort: ReadingListSort, on sources: [Source], key: String,
                           previous: SmartListMatches? = nil, local: Local = Local(),
                           listings: Listings = Listings()) async -> SmartListMatches {
        var out = SmartListMatches(key: key)
        guard rules.rules.contains(where: \.isComplete) else { return out }
        var found: [SeriesSummary] = []
        await withTaskGroup(of: (UUID, Result<ServerRun, Error>).self) { group in
            for source in sources {
                group.addTask {
                    var run = ServerRun(source: source, sort: sort, local: local, listings: listings)
                    do {
                        try await run.match(rules)
                        return (source.server.config.id, .success(run))
                    } catch {
                        return (source.server.config.id, .failure(error))
                    }
                }
            }
            for await (id, result) in group {
                switch result {
                case .success(let run):
                    found += run.found
                    if run.isEstimate { out.isEstimate = true }
                case .failure(let error as LeftOut):
                    out.leftOut[id] = error.reason
                case .failure:
                    out.leftOut[id] = SmartListMatches.noAnswer
                    let kept = previous?.key == key ? previous?.series.filter { $0.ref.serverID == id } ?? [] : []
                    found += kept
                    if !kept.isEmpty { out.isEstimate = true }
                }
            }
        }
        out.total = found.count
        out.series = rules.limited(sort.sorted(found.map(ListedSeries.init(library:)), lastRead: { local.lastRead[$0] })).map(\.series)
        return out
    }

    private struct LeftOut: Error { var reason: String }

    /// One server's part of a run.
    private struct ServerRun: Sendable {
        let source: Source
        let sort: ReadingListSort
        var local: Local
        let listings: Listings
        var found: [SeriesSummary] = []
        var isEstimate = false

        private var server: MangaServer { source.server }

        mutating func match(_ rules: SmartListRules) async throws {
            guard server.countsServerTotal else { throw LeftOut(reason: "can't list its whole library") }
            var complete = rules.rules.filter(\.isComplete)
            if rules.match == .all {
                // A server another rule rules out isn't asked, or named.
                guard complete.allSatisfy({ $0.field != .server || passes(anySeries, $0) == true }) else { return }
            }
            for rule in complete where !canAnswer(rule.field) {
                throw LeftOut(reason: "can't filter by \(rule.field.title)")
            }
            var pool: [SeriesSummary]?
            switch rules.match {
            case .all:
                // What the server can say first, then what its listing
                // says, and last what may need asking about each series.
                complete.sort { cost($0.field) < cost($1.field) }
                for rule in complete { pool = try await narrowed(pool, by: rule) }
            case .any:
                var seen = Set<SeriesRef>()
                pool = []
                for rule in complete {
                    pool? += try await narrowed(nil, by: rule).filter { seen.insert($0.ref).inserted }
                }
            }
            found = pool ?? []
            if sort.key == .unread { found = await counted(found) { $0.unreadChapterCount == nil } }
            found = found.map { $0.withCount(local.counts[$0.ref]) }
        }

        private var anySeries: SeriesSummary {
            SeriesSummary(ref: SeriesRef(serverID: server.config.id, seriesID: ""), title: "", coverURL: nil, libraryID: nil)
        }

        private func cost(_ field: SmartListField) -> Int {
            [.unread, .progress, .chapters].contains(field) ? 2 : asksServer(field) ? 0 : 1
        }

        /// Whether the server lists the series for the field itself
        /// (`filters(for:)`), rather than the app reading its listing.
        private func asksServer(_ field: SmartListField) -> Bool {
            let support = server.libraryFilterSupport
            switch field {
            case .genre, .tag, .status, .language: return true
            case .author: return support.contains(.authors)
            case .format: return support.contains(.formats)
            default: return false
            }
        }

        private func canAnswer(_ field: SmartListField) -> Bool {
            let support = server.libraryFilterSupport
            switch field {
            case .genre, .tag: return support.contains(.genres)
            case .status: return support.contains(.status)
            case .language: return support.contains(.languages)
            default: return SmartListField.library.contains(field)
            }
        }

        /// The series of `pool` (nil: the whole library) that pass a rule.
        private mutating func narrowed(_ pool: [SeriesSummary]?, by rule: SmartListRule) async throws -> [SeriesSummary] {
            guard asksServer(rule.field) else { return try await checked(pool, by: rule) }
            var having: [SeriesSummary] = []
            var refs = Set<SeriesRef>()
            for filter in try await filters(for: rule) {
                having += try await listed(filter).filter { refs.insert($0.ref).inserted }
            }
            if rule.comparison == .isNone {
                let base: [SeriesSummary]
                if let pool { base = pool } else { base = try await listed() }
                return base.filter { !refs.contains($0.ref) }
            }
            return pool?.filter { refs.contains($0.ref) } ?? having
        }

        /// A rule the app checks itself on what the listing says about each
        /// series, with the chapter counts it leaves out fetched.
        private mutating func checked(_ pool: [SeriesSummary]?, by rule: SmartListRule) async throws -> [SeriesSummary] {
            var filter = LibraryFilter()
            if rule.field == .unread, rule.comparison == .atLeast { filter.readProgress = .unfinished }
            var series: [SeriesSummary]
            if let pool { series = pool } else { series = try await listed(filter.limited(to: server.libraryFilterSupport)) }
            if cost(rule.field) == 2 {
                let unknown = Set(series.filter { passes($0, rule) == nil }.map(\.ref))
                series = await counted(series) { unknown.contains($0.ref) }
                if series.contains(where: { passes($0, rule) == nil }) { isEstimate = true }
            } else if !series.isEmpty, series.allSatisfy({ passes($0, rule) == nil }) {
                // Not one of these says: neither may the rest.
                guard try await listed().contains(where: { passes($0, rule) != nil }) else {
                    throw LeftOut(reason: "can't filter by \(rule.field.title)")
                }
            }
            return series.filter { passes($0, rule) ?? (rule.comparison == .isNone || rule.comparison == .notInLast) }
        }

        /// Whether a series passes a rule, or nil when the app can't tell.
        private func passes(_ s: SeriesSummary, _ rule: SmartListRule) -> Bool? {
            let context = SmartListContext(s, count: local.counts[s.ref], server: server.config.name, lastRead: local.lastRead[s.ref])
            var unread = s.unreadChapterCount
            switch rule.field {
            case .author: if s.authors == nil { return nil }
            case .format: if context.format == nil { return nil }
            case .dateAdded, .lastUpdated: if SmartListRule.date(of: rule.field, in: context) == nil { return nil }
            case .progress: if context.progress == nil { return nil }
            case .chapters: if context.chapters == nil { return nil }
            case .unread:
                // Pages say whether anything is left, not how many chapters.
                if unread == nil, s.isFinished { unread = 0 }
                if unread == nil, s.needsUnreadChapters, rule.comparison == .atLeast, (rule.number ?? 0) <= 1 { unread = 1 }
                if unread == nil { return nil }
            default: break
            }
            return rule.matches(SeriesFacts(authors: s.authors ?? []), unread: unread, context: context)
        }

        /// What to ask the server for to list every series with one of the
        /// rule's names; none when it knows none of them.
        private func filters(for rule: SmartListRule) async throws -> [LibraryFilter] {
            var filter = LibraryFilter()
            switch rule.field {
            case .genre, .tag:
                // One each: a server may look for a name among its genres or
                // its tags, not a mix in one question.
                return rule.values.map { LibraryFilter(genres: Set(GenreVocabulary.spellings($0))) }
            case .status:
                filter.statuses = Set(rule.values.compactMap(PublicationStatus.init(named:)))
            case .language:
                let wanted = Set(rule.values.map(SmartListText.folded))
                filter.languages = Set(try await server.languages().filter { code in
                    [code, SeriesFacts.languageName(code) ?? code].contains { wanted.contains(SmartListText.folded($0)) }
                })
            case .format:
                filter.formats = Set(ContentFormat.allCases.filter { rule.values.contains($0.browseTitle) })
            default:
                filter.authors = Set(rule.values)
            }
            return filter.isEmpty ? [] : [filter]
        }

        /// `series` with the chapter counts the app knows, and up to
        /// `OperatorSearch.countLimit` more fetched, the first in the list's
        /// sort first.
        private mutating func counted(_ series: [SeriesSummary],
                                      needed: (SeriesSummary) -> Bool) async -> [SeriesSummary] {
            let known = series.map { $0.withCount(local.counts[$0.ref]) }
            let unknown = known.filter { local.counts[$0.ref] == nil && needed($0) }
            guard !unknown.isEmpty else { return known }
            let lastRead = local.lastRead
            let first = sort.sorted(unknown.map(ListedSeries.init(library:)), lastRead: { lastRead[$0] })
                .prefix(OperatorSearch.countLimit).map(\.series.ref)
            let fetched = await OperatorSearch.fetchCounts(first, on: server)
            await local.saveCounts(fetched)
            local.counts.merge(fetched) { $1 }
            return known.map { $0.withCount(local.counts[$0.ref]) }
        }

        /// Every series the profile's libraries on this server list for
        /// `filter`, each once.
        private mutating func listed(_ filter: LibraryFilter = .empty) async throws -> [SeriesSummary] {
            let key = "\(source.key)|\(filter.key)"
            let list: WholeCategoryList
            if let kept = await listings.get(key) {
                list = kept
            } else {
                let server = self.server
                var seen = Set<SeriesRef>()
                var all = WholeCategoryList(series: [], truncated: false)
                for category in try await server.categories() {
                    let part = try await WholeCategory.load(
                        pageSize: 500, parallel: server.loadsPagesInParallel ? WholeCategory.parallelPages : 1,
                        fetch: { try await server.series(in: category, page: $0, pageSize: $1, sort: .titleAscending, filter: filter) })
                    all.series += part.series.filter { seen.insert($0.ref).inserted }
                    if part.truncated { all.truncated = true }
                }
                list = all
                await listings.set(key, list)
            }
            if list.truncated { isEstimate = true }
            return list.series
        }
    }
}
