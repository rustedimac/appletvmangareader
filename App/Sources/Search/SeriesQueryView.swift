import SwiftUI
import MangaCore

/// What a tapped title, author or genre on a series page looks up
/// (John, 2026-11-29).
enum SeriesQuery: Hashable, Identifiable {
    /// A text search on every server, like the Search tab.
    case text(String)
    /// Every series with this genre or tag on one server.
    case genre(String, serverID: UUID)

    var id: Self { self }

    var title: String {
        switch self {
        case .text(let text), .genre(let text, _): return text
        }
    }
}

/// Results for a `SeriesQuery`: shelves per server for a text search (as
/// in the Search tab), a grid for a genre.
struct SeriesQueryView: View {
    @Environment(AppModel.self) private var model
    let query: SeriesQuery

    @State private var results: [ServerSearchResults] = []
    @State private var loaded = false

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                #if os(tvOS)
                // tvOS pushed pages have no navigation title.
                Text(heading)
                    .font(.title3.bold())
                    .lineLimit(1)
                    .accessibilityIdentifier("seriesQuery.title")
                #endif
                content
            }
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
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
        } else if results.allSatisfy({ $0.series.isEmpty && $0.errorMessage == nil }) {
            BrowseMessage(title: "No results", message: "Nothing matched “\(query.title)” on your servers.",
                          systemImage: "magnifyingglass")
        } else {
            switch query {
            case .genre:
                ForEach(results) { group in
                    if let error = group.errorMessage {
                        BrowseMessage(title: "Couldn't load \(group.server.name)", message: error,
                                      systemImage: "exclamationmark.triangle")
                    } else {
                        SeriesGrid(series: group.series)
                    }
                }
            case .text:
                ForEach(results) { group in
                    if let error = group.errorMessage {
                        BrowseMessage(title: "Couldn't search \(group.server.name)", message: error,
                                      systemImage: "exclamationmark.triangle")
                    } else {
                        SeriesShelf(title: "\(group.server.name) (\(group.series.count))", series: group.series,
                                    identifier: "seriesQuery.\(group.server.name)")
                    }
                }
            }
        }
    }

    #if os(tvOS)
    /// "Search · Name" or "Tag · Server".
    private var heading: String {
        switch query {
        case .text(let text):
            return "Search · \(text)"
        case .genre(let name, let serverID):
            let server = model.servers.first(where: { $0.id == serverID })?.name
            return server.map { "\(name) · \($0)" } ?? name
        }
    }
    #endif

    private func run() async {
        switch query {
        case .text(let text):
            let servers = model.servers.map { model.client(for: $0) }
            let found = await CrossServerSearch.run(text, on: servers)
            guard !Task.isCancelled else { return }
            results = found
        case .genre(let name, let serverID):
            guard let server = model.servers.first(where: { $0.id == serverID }) else {
                results = []
                loaded = true
                return
            }
            let found = await GenreSearch.run(name, on: model.client(for: server))
            guard !Task.isCancelled else { return }
            results = [found]
        }
        loaded = true
    }
}
