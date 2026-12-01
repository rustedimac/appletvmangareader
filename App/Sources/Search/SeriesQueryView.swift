import SwiftUI
import MangaCore

/// What a tapped genre or tag on a series page opens (John, 2026-11-29).
/// A tapped title or author searches in the Search tab instead
/// (`SearchHandoff`, John 2026-11-30).
enum SeriesQuery: Hashable, Identifiable {
    /// Every series with this genre or tag on one server.
    case genre(String, serverID: UUID)

    var id: Self { self }

    var title: String {
        switch self {
        case .genre(let text, _): return text
        }
    }
}

/// Every series with a genre or tag on one server, as a grid in the
/// profile's layout.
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
                    .lineLimit(2)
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
            BrowseMessage(title: "No series", message: "Nothing on this server has “\(query.title)”.",
                          systemImage: "magnifyingglass")
        } else {
            ForEach(results) { group in
                if let error = group.errorMessage {
                    BrowseMessage(title: "Couldn't load \(group.server.name)", message: error,
                                  systemImage: "exclamationmark.triangle")
                } else {
                    SeriesGrid(series: group.series)
                }
            }
        }
    }

    #if os(tvOS)
    /// "Tag · Server".
    private var heading: String {
        switch query {
        case .genre(let name, let serverID):
            let server = model.servers.first(where: { $0.id == serverID })?.name
            return server.map { "\(name) · \($0)" } ?? name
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
        }
        loaded = true
    }
}
