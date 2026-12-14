import SwiftUI
import MangaCore

extension AppModel {
    /// Discover's genre chips: names every server's filter leaves Visible
    /// (D4: Discover shows only Visible content), those listed by the most
    /// servers first, the app's genres before tags, at most `limit`.
    func discoverChips(limit: Int = 12) async -> [BrowseFacet] {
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
            .prefix(limit).map { $0 }
    }

    /// A random series the profile may see on Home (Visible only): a random
    /// page of a random library on a random server; the next server when
    /// one has nothing to offer.
    func surpriseSeries() async -> SeriesSummary? {
        let pageSize = 30
        for server in servers.shuffled() {
            let c = client(for: server)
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

/// Search's Discover page, under the search field until something is typed
/// and searched (John 2026-12-05, D3): Browse tiles, genres in the
/// profile's libraries and Surprise Me. Apple TV, whose keyboard is always
/// up, shows the recent searches at the top of it.
struct DiscoverSections<Recents: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let recents: () -> Recents
    let openTag: (String) -> Void
    let openSeries: (SeriesSummary) -> Void

    @State private var chips: [BrowseFacet] = []
    @State private var picking = false
    @State private var nothingToPick = false

    var body: some View {
        Group {
            recents()
            BrowseTiles()
            if !chips.isEmpty { genreChips }
            surprise
        }
        .task(id: model.contentKey) {
            let found = await model.discoverChips()
            guard !Task.isCancelled else { return }
            chips = found
        }
    }

    private var genreChips: some View {
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.s)) {
            SettingsHeader("In Your Libraries")
            FlowLayout(spacing: platformValue(tv: Space.l, touch: Space.s),
                       lineSpacing: platformValue(tv: Space.m, touch: Space.s)) {
                ForEach(chips) { facet in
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
            .buttonStyle(.bordered)
            .disabled(picking)
            .accessibilityIdentifier("discover.surprise")
            if nothingToPick {
                Text("Nothing to pick from yet.")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func pick() async {
        picking = true
        defer { picking = false }
        if let series = await model.surpriseSeries() {
            nothingToPick = false
            openSeries(series)
        } else {
            nothingToPick = true
        }
    }
}
