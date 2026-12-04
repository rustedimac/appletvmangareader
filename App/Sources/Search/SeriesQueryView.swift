import SwiftUI
import MangaCore

/// What a tapped genre or tag on a series page opens (John, 2026-11-29).
/// On iPhone and iPad a tapped title or author searches in the Search tab
/// instead (`SearchHandoff`, John 2026-11-30). On Apple TV Search in App
/// opens `.search` on top of the series page, so Back returns to it
/// (John, 2026-12-01: Back from the Search tab closed the app).
enum SeriesQuery: Hashable, Identifiable {
    /// Every series with this genre or tag on one server.
    case genre(String, serverID: UUID)
    /// Every server's search for a title or an author, best match first.
    case search(String)

    var id: Self { self }

    var title: String {
        switch self {
        case .genre(let text, _), .search(let text): return text
        }
    }
}

/// Every series with a genre or tag on one server, as a grid in the
/// profile's layout; or a search's results, a shelf per server like the
/// Search tab.
struct SeriesQueryView: View {
    @Environment(AppModel.self) private var model
    let query: SeriesQuery

    @State private var results: [ServerSearchResults] = []
    @State private var loaded = false
    /// Apple TV: the poster focus starts on once the results are in.
    @FocusState private var focusedPoster: SeriesRef?

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                #if os(tvOS)
                // tvOS pushed pages have no navigation title.
                Text(heading)
                    .font(.title3.bold())
                    .lineLimit(2)
                    .accessibilityIdentifier("seriesQuery.title")
                #endif
                content
            }
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            .backScrollsToTop()
        }
        .screenMargins()
        .browseBar(query.title, titled: true)
        .accessibilityIdentifier("seriesQuery")
        .task(id: "\(model.contentKey)|\(query.title)") { await run() }
    }

    @ViewBuilder
    private var content: some View {
        if !loaded {
            ProgressView().frame(maxWidth: .infinity).padding(80)
                .emptyStateFocus()
        } else if results.allSatisfy({ $0.series.isEmpty && $0.errorMessage == nil }) {
            Group {
                switch query {
                case .genre:
                    BrowseMessage(title: "No series", message: "Nothing on this server has “\(query.title)”.",
                                  systemImage: "magnifyingglass")
                case .search:
                    BrowseMessage(title: "No results", message: "Nothing matched “\(query.title)” on your servers.",
                                  systemImage: "magnifyingglass")
                }
            }
            .emptyStateFocus()
        } else if case .search = query {
            ForEach(results) { group in
                if let error = group.errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.server.name).font(.headline).foregroundStyle(.secondary)
                        Text(error).font(.callout).foregroundStyle(.secondary)
                    }
                } else if !group.series.isEmpty {
                    SeriesShelf(title: "\(group.server.name) (\(group.series.count))", series: group.series,
                                identifier: "search.\(group.server.name)")
                }
            }
        } else {
            ForEach(results) { group in
                if let error = group.errorMessage {
                    BrowseMessage(title: "Couldn't load \(group.server.name)", message: error,
                                  systemImage: "exclamationmark.triangle")
                } else {
                    SeriesGrid(series: group.series, focus: $focusedPoster)
                }
            }
        }
    }

    #if os(tvOS)
    /// "Tag · Server", or "Results for “…”".
    private var heading: String {
        switch query {
        case .genre(let name, let serverID):
            let server = model.servers.first(where: { $0.id == serverID })?.name
            return server.map { "\(name) · \($0)" } ?? name
        case .search(let text):
            return "Results for “\(text)”"
        }
    }
    #endif

    private func run() async {
        switch query {
        case .genre(let name, let serverID):
            guard let server = model.servers.first(where: { $0.id == serverID }) else {
                results = []
                loaded = true
                return
            }
            let found = await GenreSearch.run(name, on: model.client(for: server))
            guard !Task.isCancelled else { return }
            results = [found]
        case .search(let text):
            guard let q = CrossServerSearch.normalize(text) else {
                results = []
                loaded = true
                return
            }
            let found = await CrossServerSearch.run(q, on: model.servers.map { model.client(for: $0) })
            guard !Task.isCancelled else { return }
            results = found
        }
        loaded = true
        #if os(tvOS)
        // The page opens on a spinner, which can't hold focus, and tvOS
        // doesn't place focus again when the posters arrive: with nothing
        // focused, Menu left the app instead of going back (2026-12-02).
        if let first = results.lazy.flatMap(\.series).first?.ref {
            DispatchQueue.main.async { focusedPoster = first }
        }
        #endif
    }
}
