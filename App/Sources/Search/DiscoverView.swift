import SwiftUI
import MangaCore

extension AppModel {
    /// Discover's genre chips: names every server's filter leaves Visible
    /// (D4: Discover shows only Visible content), those listed by the most
    /// servers first, the app's genres before tags.
    func discoverChips() async -> [BrowseFacet] {
        let shown = servers
        var listed: [String: Int] = [:]
        var facets: [String: BrowseFacet] = [:]
        let filters = shown.map { contentFilter(for: $0.id) }
        for server in shown {
            let found = await contentFacets(of: [server], keeping: .none)
            let visible = (found.genres + found.tags).filter { name in
                filters.allSatisfy { $0.level(ofGenre: name) == .visible && $0.level(ofTag: name) == .visible }
            }
            for facet in BrowseFacet.build(visible) {
                listed[facet.id, default: 0] += 1
                facets[facet.id] = facets[facet.id] ?? facet
            }
        }
        return facets.values
            .sorted { a, b in
                let (x, y) = (listed[a.id] ?? 0, listed[b.id] ?? 0)
                if x != y { return x > y }
                if a.kind != b.kind { return a.kind < b.kind }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    /// A random series the profile may see on Home (Visible only): a random
    /// page of a random library on a random server; the next server when
    /// one has nothing to offer. With a genre, a random one of its series.
    func surpriseSeries(genre: String? = nil) async -> SeriesSummary? {
        let pageSize = 30
        for server in servers.shuffled() {
            let c = client(for: server)
            if let genre {
                guard c.libraryFilterSupport.contains(.genres) else { continue }
                // The lists are capped, so another order each time: a big
                // genre's later titles come up too.
                let order = [LibrarySort.titleAscending, .titleDescending, .recentlyAdded, .oldestAdded].randomElement()!
                let found = await GenreSearch.facet(genre, on: c, sort: order).series
                if let pick = found.filter({ !$0.isBlurred && contentLevel(of: $0) == .visible }).randomElement() { return pick }
                continue
            }
            guard let library = (try? await c.categories())?.randomElement() else { continue }
            let count = (try? await c.seriesCount(in: library)) ?? nil
            let pages = count.map { max(1, ($0 + pageSize - 1) / pageSize) } ?? 1
            guard let batch = try? await c.series(in: library, page: Int.random(in: 1...pages), pageSize: pageSize)
            else { continue }
            if let pick = batch.items.filter({ !$0.isBlurred && contentLevel(of: $0) == .visible }).randomElement() {
                return pick
            }
        }
        return nil
    }
}

/// A group's title on the search page. On the Mac like its rows of covers, not
/// Settings' capitals.
struct SearchHeader: View {
    let title: String

    var body: some View {
        if Platform.isMac {
            // A section's header is dimmed already.
            ShelfHeader(title: title, identifier: title).foregroundStyle(Color.primary)
        } else {
            SettingsHeader(title)
        }
    }
}

/// Search's Discover page, under the search field until something is typed
/// and searched (John 2026-12-05, D3): Browse tiles, genres in the
/// profile's libraries and Surprise Me. Apple TV, whose keyboard is always
/// up, shows the recent searches at the top of it.
struct DiscoverSections<Recents: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let recents: () -> Recents
    let openTag: (String) -> Void
    let openSeries: (SeriesSummary) -> Void
    let openBrowse: (BrowsePage) -> Void

    /// Every Visible genre and tag; the first 12 are chips, and the genres
    /// are Surprise Me's hold menu.
    @State private var chips: [BrowseFacet] = []
    @State private var suggestions = DiscoverSuggestions()
    @State private var picking = false
    @State private var nothingToPick = false
    /// The servers have said which genres there are.
    @State private var asked = false

    var body: some View {
        Group {
            recents()
            BrowseTiles(open: openBrowse)
            if !chips.isEmpty {
                genreChips
            } else if Platform.isMac, !asked {
                // Their room, so Surprise Me doesn't jump down when they come.
                VStack(alignment: .leading, spacing: Space.s) {
                    SearchHeader(title: "Popular Genres and Tags")
                    Color.clear.frame(height: 28)
                }
            }
            surprise
            if !suggestions.authorsRow.isEmpty {
                SeriesShelf(title: Platform.isMac ? "More by Authors You Read" : "More by Writers You Read", series: suggestions.authorsRow,
                            identifier: "discover.byAuthors")
            }
            if let genre = suggestions.genre {
                SeriesShelf(title: "Unread in \(genre)", series: suggestions.genreRow, identifier: "discover.inGenre")
            }
        }
        .task(id: cacheKey) {
            if let cached = DiscoverCache.entry, cached.key == cacheKey {
                (chips, suggestions) = (cached.chips, cached.suggestions)
                return
            }
            let found = await model.discoverChips()
            guard !Task.isCancelled else { return }
            chips = found
            asked = true
            let suggested = await model.discoverSuggestions()
            guard !Task.isCancelled else { return }
            suggestions = suggested
            // A failed load comes back empty: don't keep it, so the next visit asks again.
            if !found.isEmpty { DiscoverCache.entry = (cacheKey, found, suggested) }
        }
    }

    /// What Discover was built from: the servers and libraries, the
    /// profile and how much it has read. Same key, no new server calls.
    private var cacheKey: String {
        let read = model.state.readingBreakdown(profile: model.activeProfile.id, gates: model.contentGates).total.seconds
        return "\(model.contentKey)|\(model.activeProfile.id)|\(model.isGuest)|\(read)"
    }

    private var genreChips: some View {
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.s)) {
            SearchHeader(title: Platform.isMac ? "Popular Genres and Tags" : "In Your Libraries")
            FlowLayout(spacing: platformValue(tv: Space.l, touch: Space.s),
                       lineSpacing: platformValue(tv: Space.m, touch: Space.s)) {
                ForEach(chips.prefix(12)) { facet in
                    Button { openTag(facet.name) } label: { Text(facet.name) }
                        .buttonStyle(TagChipStyle())
                        .accessibilityIdentifier("discover.chip.\(facet.name)")
                }
            }
            #if os(tvOS)
            .tvFocusSection()
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("discover.chips")
    }

    private var surprise: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button {
                Task { await pick() }
            } label: {
                Label(picking ? "Picking…" : "Surprise Me", panelImage: "shuffle")
                    .lineLimit(1) // full-text: fixed label
            }
            .borderedButtonStyle()
            .disabled(picking)
            .accessibilityIdentifier("discover.surprise")
            // Hold: pick a genre first.
            .contextMenu {
                ForEach(chips.filter { $0.kind != .tag }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { facet in
                    Button(facet.name) { Task { await pick(genre: facet.name) } }
                        .accessibilityIdentifier("discover.surprise.\(facet.name)")
                }
            }
            if nothingToPick {
                Text("Nothing to pick from yet.")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func pick(genre: String? = nil) async {
        picking = true
        defer { picking = false }
        if let series = await model.surpriseSeries(genre: genre) {
            nothingToPick = false
            openSeries(series)
        } else {
            nothingToPick = true
        }
    }
}

/// The last Discover built, so coming back to an idle Search page doesn't
/// ask every server again (review of #516).
@MainActor
enum DiscoverCache {
    static var entry: (key: String, chips: [BrowseFacet], suggestions: DiscoverSuggestions)?
}

/// Discover's two suggestion rows (plan step 5), from what the profile
/// reads: more by the writers it reads most, and unread series in the
/// genre it reads most (Stats' `ReadingFacetTally`). Visible series only,
/// none already read; empty until there is reading history.
struct DiscoverSuggestions: Sendable {
    var authorsRow: [SeriesSummary] = []
    var genre: String?
    var genreRow: [SeriesSummary] = []

    static let rowLimit = 20
    static let authorLimit = 3
}

extension AppModel {
    func discoverSuggestions() async -> DiscoverSuggestions {
        guard !isGuest else { return DiscoverSuggestions() }
        let profile = activeProfile.id
        let read = state.readingBreakdown(profile: profile, gates: contentGates).series
        guard !read.isEmpty else { return DiscoverSuggestions() }
        let readRefs = Set(read.map(\.series.ref))
        let clients = servers.map { client(for: $0) }
        var out = DiscoverSuggestions()
        func keep(_ found: [SeriesSummary]) -> [SeriesSummary] {
            var seen = readRefs
            return Array(found.filter { !$0.isBlurred && contentLevel(of: $0) == .visible && seen.insert($0.ref).inserted }
                .prefix(DiscoverSuggestions.rowLimit))
        }

        // Writers of the most-read series, most read first.
        var authors: [String] = []
        for entry in read where authors.count < DiscoverSuggestions.authorLimit {
            for name in entry.series.authors ?? seriesCounts.count(for: entry.series.ref)?.authors ?? []
            where !authors.contains(where: { LibraryFilter.fold($0) == LibraryFilter.fold(name) }) {
                authors.append(name)
            }
        }
        var byAuthors: [SeriesSummary] = []
        for name in authors.prefix(DiscoverSuggestions.authorLimit) {
            let found = await CrossServerSearch.run(name, on: clients)
            // A listing without authors (Kavita) can't be checked: kept.
            byAuthors += found.flatMap(\.series).filter { s in
                s.authors.map { $0.contains { LibraryFilter.fold($0) == LibraryFilter.fold(name) } } ?? true
            }
        }
        out.authorsRow = keep(byAuthors)

        // The most-read genre (else tag) that every server shows.
        let tally = state.readingFacets(profile: profile, gates: contentGates)
        let filters = servers.map { contentFilter(for: $0.id) }
        if let top = (tally.genres + tally.tags).first(where: { row in
            filters.allSatisfy { $0.level(ofGenre: row.name) == .visible && $0.level(ofTag: row.name) == .visible }
        }) {
            let found = await withTaskGroup(of: [SeriesSummary].self) { group in
                for c in clients where c.libraryFilterSupport.contains(.genres) {
                    group.addTask {
                        await GenreSearch.facet(top.name, on: c, filter: LibraryFilter(readProgress: .unread),
                                                sort: .recentlyUpdated, limit: 40).series
                    }
                }
                var all: [SeriesSummary] = []
                for await list in group { all += list }
                return all
            }
            out.genreRow = keep(LibrarySort.recentlyUpdated.ordered(found))
            out.genre = out.genreRow.isEmpty ? nil : top.name
        }
        return out
    }
}
