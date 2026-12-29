import Foundation

/// One row of posters on the Home screen.
public struct HomeRow: Identifiable, Equatable, Sendable {
    public var feed: HomeFeed
    public var series: [SeriesSummary]
    /// The server has more of this feed than `series` holds (it answered
    /// with more than the row's limit), so the row's See All opens a
    /// longer list. False when `series` is the whole feed.
    public var hasMore: Bool
    public var id: HomeFeed { feed }

    public init(feed: HomeFeed, series: [SeriesSummary], hasMore: Bool = false) {
        self.feed = feed
        self.series = series
        self.hasMore = hasMore
    }

    /// The first `limit` of `list` as a row, saying whether there were more.
    static func capped(_ feed: HomeFeed, _ list: [SeriesSummary], limit: Int) -> HomeRow {
        HomeRow(feed: feed, series: Array(list.prefix(limit)), hasMore: list.count > limit)
    }
}

/// A server's block on the Home screen.
public struct HomeServerSection: Identifiable, Equatable, Sendable {
    public var server: ServerConfig
    public var rows: [HomeRow]
    /// Set when every feed failed, e.g. the server is offline. Home
    /// doesn't show it; the Library tab gets a badge and the server's rows
    /// say what's wrong (`ServerIssue`).
    public var issue: ServerIssue?
    public var errorMessage: String? { issue?.message }
    public var id: UUID { server.id }

    public init(server: ServerConfig, rows: [HomeRow], issue: ServerIssue? = nil) {
        self.server = server
        self.rows = rows
        self.issue = issue
    }
}

/// What to load for one server on the Home screen.
public struct HomeSource: Sendable {
    public var server: MangaServer
    /// False when this profile doesn't sync progress to the server. The
    /// server's "Continue Reading" then belongs to someone else (Suwayomi
    /// has one progress per server), so `localContinueReading` is shown
    /// instead.
    public var includeContinueReading: Bool
    /// The profile's own Continue Reading for this server, from local
    /// progress. Used when `includeContinueReading` is false.
    public var localContinueReading: [SeriesSummary]
    /// Libraries and categories set to Not Tracked (`ContentRules`, with
    /// its `wholeServerID` for the whole server): their series stay out of
    /// the server's Continue Reading.
    public var untrackedCategoryIDs: Set<String>
    /// When this profile last read each series here (series id to date), so
    /// Continue Reading orders by the app's own reading too, not only the
    /// server's clock (`AppState.localReadDates`).
    public var localReadDates: [String: Date]

    public init(server: MangaServer, includeContinueReading: Bool = true, localContinueReading: [SeriesSummary] = [],
                untrackedCategoryIDs: Set<String> = [], localReadDates: [String: Date] = [:]) {
        self.server = server
        self.includeContinueReading = includeContinueReading
        self.localContinueReading = localContinueReading
        self.untrackedCategoryIDs = untrackedCategoryIDs
        self.localReadDates = localReadDates
    }

    /// The server's list for `feed`, without Not Tracked series in
    /// Continue Reading (the server keeps its own list from other apps and
    /// its web page, so the app filters what comes back).
    /// Each series dated by the later of the server's date and this
    /// profile's own last read, newest first (`HomeMerge` expects that).
    func tracked(_ series: [SeriesSummary], in feed: HomeFeed) -> [SeriesSummary] {
        guard feed == .continueReading else { return series }
        let kept = series.filter { !ContentRules.isUntracked(memberOf: $0.memberCategoryIDs, in: untrackedCategoryIDs) }
        guard !localReadDates.isEmpty else { return kept }
        return kept.enumerated().map { i, s -> (Int, SeriesSummary) in
            var s = s
            if let mine = localReadDates[s.ref.seriesID] { s.feedDate = max(s.feedDate ?? mine, mine) }
            return (i, s)
        }
        .sorted { a, b in
            let da = a.1.feedDate ?? .distantPast, db = b.1.feedDate ?? .distantPast
            return da != db ? da > db : a.0 < b.0
        }
        .map(\.1)
    }
}

public enum HomeLoader {
    /// Loads every server's feeds in parallel. Sections come back in the
    /// order of `sources`. Empty rows are dropped. A section only reports
    /// an error when none of its feeds loaded.
    public static func load(_ sources: [HomeSource], limit: Int = 20, log: HomeLoadLog? = nil) async -> [HomeServerSection] {
        var sections = [HomeServerSection?](repeating: nil, count: sources.count)
        for await (index, section) in each(sources, limit: limit, log: log) { sections[index] = section }
        return sections.compactMap { $0 }
    }

    /// How long Home waits for one server before leaving it out and
    /// flagging it (John 2026-12-01: "something short like up to 5~10
    /// seconds. even a remote server should load by then").
    public static let serverTimeout: Duration = .seconds(8)

    /// How long a quiet recheck (or Try Again) waits for one server. Home
    /// stops waiting at `serverTimeout` so it can show the others, but a
    /// slow server isn't a down one: a large Suwayomi library can take
    /// longer for its feeds (John 2026-12-01).
    public static let recheckTimeout: Duration = .seconds(30)

    /// Loads one server's section, waiting at most `timeout`. With a `log`,
    /// each feed and the whole check go in it (`HomeLoadLog`).
    public static func check(_ source: HomeSource, limit: Int = 20,
                             timeout: Duration = recheckTimeout, log: HomeLoadLog? = nil) async -> HomeServerSection {
        let start = log?.mark()
        let section = await Deadline.race(timeout) { await load(source, limit: limit, log: log) }
            ?? timedOut(source, after: timeout, limit: limit)
        if let log, let start { logServer(section, step: .recheck, since: start, log: log) }
        return section
    }

    /// Loads every server's feeds in parallel and hands over each server's
    /// section when it's ready, with its index in `sources`. A server that
    /// hasn't answered within `timeout` comes back as a section with a
    /// connection issue (and only its local Continue Reading), so one
    /// unreachable server can't hold Home up. Cancelling the consuming task
    /// cancels the loads.
    public static func each(_ sources: [HomeSource], limit: Int = 20,
                            timeout: Duration = serverTimeout,
                            log: HomeLoadLog? = nil) -> AsyncStream<(Int, HomeServerSection)> {
        AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: (Int, HomeServerSection).self) { group in
                    for (index, source) in sources.enumerated() {
                        group.addTask {
                            let start = log?.mark()
                            let section = await Deadline.race(timeout) { await load(source, limit: limit, log: log) }
                                ?? timedOut(source, after: timeout, limit: limit)
                            if let log, let start { logServer(section, step: .server, since: start, log: log) }
                            return (index, section)
                        }
                    }
                    for await result in group { continuation.yield(result) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// One server's whole load in `log`: the address it used and how many
    /// rows came back, or why none did.
    static func logServer(_ section: HomeServerSection, step: HomeLoadEvent.Step, since start: Date, log: HomeLoadLog) {
        let url = ServerAddressRouter.shared.currentAddress(for: section.server)
        let address = HomeLoadLog.address(url)
        let rows = section.rows.map(\.feed.title).joined(separator: ", ")
        if let issue = section.issue {
            log.record(step, server: section.server.name, since: start,
                       outcome: "\(address): \(issue.message)", failed: true)
        } else {
            log.record(step, server: section.server.name, since: start,
                       outcome: "\(address): \(section.rows.count) rows" + (rows.isEmpty ? "" : " (\(rows))"))
        }
    }

    /// The section for a server that didn't answer in time: no server
    /// rows, the profile's own Continue Reading if it keeps one locally.
    static func timedOut(_ source: HomeSource, after timeout: Duration, limit: Int) -> HomeServerSection {
        var rows: [HomeRow] = []
        if !source.includeContinueReading, !source.localContinueReading.isEmpty {
            rows.append(.capped(.continueReading, source.localContinueReading, limit: limit))
        }
        return HomeServerSection(server: source.server.config, rows: rows,
                                 issue: .timedOut(after: timeout))
    }

    public static func load(_ source: HomeSource, limit: Int = 20, log: HomeLoadLog? = nil) async -> HomeServerSection {
        let feeds = HomeFeed.allCases.filter { $0 != .continueReading || source.includeContinueReading }
        let server = source.server
        let name = server.config.name
        let results = await withTaskGroup(of: (HomeFeed, Result<[SeriesSummary], Error>).self) { group in
            for feed in feeds {
                group.addTask {
                    let start = log?.mark()
                    // One more than the row shows: says whether the server
                    // has more (the row's See All) without a second call.
                    let result: Result<[SeriesSummary], Error>
                    do { result = .success(source.tracked(try await server.feed(feed, limit: limit + 1), in: feed)) }
                    catch { result = .failure(error) }
                    if let log, let start {
                        switch result {
                        case .success(let series):
                            log.record(.feed(feed), server: name, since: start, outcome: "\(series.count) series")
                        case .failure(let error):
                            log.record(.feed(feed), server: name, since: start,
                                       outcome: HomeLoadLog.describe(error), failed: true)
                        }
                    }
                    return (feed, result)
                }
            }
            var out: [HomeFeed: Result<[SeriesSummary], Error>] = [:]
            for await (feed, result) in group { out[feed] = result }
            return out
        }
        var rows: [HomeRow] = []
        if !source.includeContinueReading, !source.localContinueReading.isEmpty {
            rows.append(.capped(.continueReading, source.localContinueReading, limit: limit))
        }
        var firstError: Error?
        for feed in feeds {
            switch results[feed] {
            case .success(let series)?:
                if !series.isEmpty { rows.append(.capped(feed, series, limit: limit)) }
            case .failure(let error)?:
                firstError = firstError ?? error
            case nil:
                break
            }
        }
        let allFailed = !feeds.isEmpty && feeds.allSatisfy { if case .failure? = results[$0] { return true } else { return false } }
        return HomeServerSection(server: server.config, rows: rows,
                                 issue: allFailed ? firstError.map(ServerIssue.init(error:)) : nil)
    }
}

/// How much of a Home row shows, and whether it offers See All (John,
/// 2026-12-08). Apple TV: at most `tvLimit` series, then a poster-shaped
/// See All tile when there are more. iPhone and iPad: the whole row, with
/// See All on its header only when the server has more than the row
/// holds. Either way, no See All on a row that already shows everything.
public enum HomeRowCap {
    /// Series in a Home row on Apple TV before the See All tile.
    public static let tvLimit = 15

    /// `series` cut to `limit` (nil: no cut), and whether the row gets See
    /// All: something is cut, or the server has more (`hasMore`).
    public static func shelf(_ series: [SeriesSummary], hasMore: Bool,
                             limit: Int?) -> (shown: [SeriesSummary], seeAll: Bool) {
        guard let limit, series.count > limit else { return (series, hasMore) }
        return (Array(series.prefix(limit)), true)
    }
}

/// One Home row opened full screen as a grid ("See All" on its header).
public enum HomeRowGrid {
    /// How many series each server is asked for: far more than a Home row
    /// (`HomeLoader.load`'s 20), so the grid is worth scrolling, while one
    /// request per server still answers quickly.
    public static let limit = 120

    /// How long the grid waits for each server before it keeps that
    /// server's Home row instead.
    public static let serverTimeout: Duration = .seconds(15)

    /// Loads `feed` from every source in parallel, up to `limit` series
    /// each. The result has one entry per source, in the order of
    /// `sources`: the series, or nil when the server failed or didn't
    /// answer within `timeout` (the caller keeps what Home already shows
    /// for it). A source that doesn't sync Continue Reading gives its
    /// local list, as on Home.
    public static func load(_ feed: HomeFeed, from sources: [HomeSource], limit: Int = HomeRowGrid.limit,
                            timeout: Duration = HomeRowGrid.serverTimeout) async -> [[SeriesSummary]?] {
        await withTaskGroup(of: (Int, [SeriesSummary]?).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask {
                    if feed == .continueReading, !source.includeContinueReading {
                        return (index, Array(source.localContinueReading.prefix(limit)))
                    }
                    let series = await Deadline.race(timeout) { () -> [SeriesSummary]? in
                        guard let list = try? await source.server.feed(feed, limit: limit) else { return nil }
                        return source.tracked(list, in: feed)
                    }
                    return (index, series ?? nil)
                }
            }
            var out = [[SeriesSummary]?](repeating: nil, count: sources.count)
            for await (index, series) in group { out[index] = series }
            return out
        }
    }

    /// The grid's series for each server: what its Home row shows (`home`),
    /// in the same order, then the rest of the loaded list. So the grid
    /// starts exactly like the row it was opened from (Continue Reading
    /// moves a series to the front before the server knows), never loses
    /// a series that was on Home, and shows each series once. A server
    /// that failed (nil) keeps its Home row.
    public static func combine(loaded: [[SeriesSummary]?], home: [[SeriesSummary]]) -> [[SeriesSummary]] {
        loaded.indices.map { i in
            let row = i < home.count ? home[i] : []
            guard let list = loaded[i] else { return row }
            var seen = Set(row.map(\.ref))
            return row + list.filter { seen.insert($0.ref).inserted }
        }
    }
}

/// Merges one Home feed from several servers into a single row.
public enum HomeMerge {
    /// `lists` holds each server's series for the feed, in server order,
    /// each list in the server's own order (newest first). The result keeps
    /// every server's order and interleaves the lists: when the next series
    /// of two servers both have a `feedDate`, the newer goes first;
    /// otherwise the one ranked higher on its own server goes first (ties
    /// go to the earlier server). The same series appears once.
    public static func merge(_ lists: [[SeriesSummary]], limit: Int? = nil) -> [SeriesSummary] {
        var heads = Array(repeating: 0, count: lists.count)
        var seen = Set<SeriesRef>()
        var result: [SeriesSummary] = []
        let total = lists.reduce(0) { $0 + $1.count }
        result.reserveCapacity(min(total, limit ?? total))
        while limit.map({ result.count < $0 }) ?? true {
            var best: Int?
            for i in lists.indices where heads[i] < lists[i].count {
                guard let b = best else { best = i; continue }
                if comesBefore(lists[i][heads[i]], rank: heads[i], lists[b][heads[b]], rank: heads[b]) { best = i }
            }
            guard let i = best else { break }
            let next = lists[i][heads[i]]
            heads[i] += 1
            if seen.insert(next.ref).inserted { result.append(next) }
        }
        return result
    }

    /// Whether `a` (from a later server than `b`) goes before `b`.
    static func comesBefore(_ a: SeriesSummary, rank ra: Int, _ b: SeriesSummary, rank rb: Int) -> Bool {
        if let da = a.feedDate, let db = b.feedDate, da != db { return da > db }
        return ra < rb
    }
}

/// Search results from one server.
public struct ServerSearchResults: Identifiable, Sendable {
    public var server: ServerConfig
    public var series: [SeriesSummary]
    public var errorMessage: String?
    /// Search operators this server couldn't answer (a genre filter on a
    /// server that can't filter by genre), so its results ignore them.
    public var skippedFilters = 0
    /// An Also Has or Without genre had more series than the app lists
    /// (`GenreSearch.narrowLimit`), so the page was narrowed by its first ones; or a
    /// number operator met more series than it counts (`OperatorSearch.countLimit`).
    public var narrowedPartly = false
    public var id: UUID { server.id }

    public init(server: ServerConfig, series: [SeriesSummary], errorMessage: String? = nil) {
        self.server = server
        self.series = series
        self.errorMessage = errorMessage
    }
}

public enum CrossServerSearch {
    /// The query to send, or nil when there is nothing worth searching.
    /// Siri dictation ends sentences with a period or question mark and
    /// may wrap words in quotes, which would make the servers find nothing,
    /// so those are dropped from the ends.
    public static func normalize(_ query: String) -> String? {
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".。!！?？\"“”'‘’「」"))
        let trimmed = query.trimmingCharacters(in: edges)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Searches every server in parallel (titles, authors and genres, see
    /// `SearchMatch`), each server's series ranked best match first.
    /// Results keep the order of `servers`; servers with no matches and no
    /// error are left out. A server that finds nothing for several words is
    /// asked once more (`words`), unless they're quoted or `splitsWords` is off.
    public static func run(_ query: String, on servers: [MangaServer], splitsWords: Bool = true) async -> [ServerSearchResults] {
        guard let q = normalize(query) else { return [] }
        let splitsWords = splitsWords && !isQuoted(query)
        return await withTaskGroup(of: (Int, ServerSearchResults).self) { group in
            for (index, server) in servers.enumerated() {
                group.addTask {
                    do {
                        var found = try await server.search(q)
                        if found.isEmpty, splitsWords { found = try await words(of: q, on: server) }
                        return (index, ServerSearchResults(server: server.config, series: SearchMatch.rank(found, query: q)))
                    } catch {
                        return (index, ServerSearchResults(server: server.config, series: [], errorMessage: userMessage(error)))
                    }
                }
            }
            var out = [ServerSearchResults?](repeating: nil, count: servers.count)
            for await (index, result) in group { out[index] = result }
            return out.compactMap { $0 }.filter { !$0.series.isEmpty || $0.errorMessage != nil }
        }
    }

    public static func isQuoted(_ query: String) -> Bool { query.contains { "\"\u{201C}\u{201D}".contains($0) } }

    /// Many servers look for the words as one piece: "harbor 12" isn't in
    /// "Harbor Chronicles 12". Asks for the longest word instead and keeps the
    /// series that have them all in the title or an author's name, as a search
    /// in one library does. Empty for a single word.
    static func words(of query: String, on server: MangaServer) async throws -> [SeriesSummary] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard words.count > 1, let longest = words.max(by: { $0.count < $1.count }) else { return [] }
        // Kavita's search stops at 15 series, so the one with every word may not
        // be among them. Its libraries' filter by title has no such limit.
        if server.config.kind == .kavita {
            var filter = LibraryFilter()
            filter.title = query
            var titled: [SeriesSummary] = []
            for library in try await server.categories() {
                titled += try await server.series(in: library, page: 1, pageSize: 60, sort: .titleAscending, filter: filter).items
            }
            if !titled.isEmpty { return SearchMatch.merge([], titled) }
        }
        return try await server.search(String(longest)).filter { ListSearch.matches(query, in: [$0.title] + ($0.authors ?? [])) }
    }

    /// Search's Merged option: every server's results as one list. Title
    /// matches come first, best match first (`SearchMatch.rank`); the rest
    /// (authors, genres) take turns from each server, so one server's long
    /// list doesn't push the others down.
    public static func merged(_ results: [ServerSearchResults], query: String) -> [SeriesSummary] {
        var turns: [SeriesSummary] = []
        let lists = results.map(\.series)
        let longest = lists.map(\.count).max() ?? 0
        for i in 0..<longest {
            for list in lists where i < list.count { turns.append(list[i]) }
        }
        return SearchMatch.rank(SearchMatch.merge(turns), query: query)
    }
}

func userMessage(_ error: Error) -> String {
    ConnectionErrorText.message(for: error)
}
