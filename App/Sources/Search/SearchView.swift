import SwiftUI
import MangaCore

/// Searches every server at once for a title, an author or a genre
/// (`SearchMatch`). Results are grouped by server, best match first.
/// Search in App on an iPhone or iPad series page lands here
/// (`SearchHandoff`) with its text in the field; Apple TV opens the
/// results on top of the series page instead (`SeriesQuery.search`).
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(SearchHandoff.self) private var handoff: SearchHandoff?
    @State private var query = ""
    @State private var path = NavigationPath()
    @State private var results: [ServerSearchResults] = []
    @State private var searchedQuery: String?
    @State private var isSearching = false
    @State private var searchedContentKey: String?
    #if os(iOS)
    @State private var voice = VoiceSearch()
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 40) {
                    content
                }
                .padding(.bottom, 60)
                // Apple TV: Back scrolls the results up before it goes
                // back to the search field.
                .backScrollsToTop()
            }
            #if os(iOS)
            // Always shown under the title: the default drawer stays hidden
            // until the content is pulled down, and an empty Search page
            // has nothing to pull (John, 2026-11-28).
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Self.prompt)
            #else
            .searchable(text: $query, prompt: Self.prompt)
            #endif
            .characterLimit(.search, text: $query)
            .screenMargins()
            #if os(iOS)
            .browseBar("Search") { microphone }
            .voiceSearchAlert(voice)
            #else
            .browseBar("Search")
            #endif
            .seriesNavigation(path: $path)
        }
        #if os(iOS)
        .onDisappear { voice.stop() }
        #endif
        .resetsNavigationWhenLeft(path: $path)
        .onChange(of: handoff?.request, initial: true) { _, request in
            guard request != nil, let text = handoff?.take() else { return }
            // Back to the results, with the new search in the field.
            path = NavigationPath()
            query = text
        }
        .task(id: "\(model.contentKey)|\(query)") {
            // Results from before a server or library change are dropped.
            if searchedContentKey != model.contentKey { results = [] }
            // Wait for typing to pause before hitting every server.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await run(query)
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.servers.isEmpty {
            BrowseMessage(title: "No servers yet", message: "Add a server in Settings to search it.",
                          systemImage: "server.rack")
        } else if CrossServerSearch.normalize(query) == nil {
            BrowseMessage(title: isListening ? "Listening…" : "Search your servers",
                          message: Platform.isTV ? "Type a title, author or genre, or hold the microphone button on the Siri Remote and say it."
                                  : isListening ? "Say a title, author or genre."
                                  : "Type a title, author or genre, or tap the microphone at the top and say it.",
                          systemImage: "mic")
                .accessibilityIdentifier("search.hint")
        } else if isSearching && results.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(80)
        } else if results.isEmpty && searchedQuery != nil {
            BrowseMessage(title: "No results", message: "Nothing matched “\(searchedQuery ?? "")” on your servers.",
                          systemImage: "magnifyingglass")
        } else {
            ForEach(results) { group in
                if let error = group.errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.server.name).font(.headline).foregroundStyle(.secondary)
                        Text(error).font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    SeriesShelf(title: "\(group.server.name) (\(group.series.count))", series: group.series,
                                identifier: "search.\(group.server.name)")
                }
            }
        }
    }

    private var isListening: Bool {
        #if os(iOS)
        voice.isListening
        #else
        false
        #endif
    }

    #if os(iOS)
    /// One tap to search by voice: the words fill the field as they're
    /// heard (`VoiceSearch`).
    private var microphone: some View {
        Button {
            voice.toggle { query = $0 }
        } label: {
            Label(voice.isListening ? "Stop Listening" : "Search by Voice",
                  systemImage: voice.isListening ? "waveform" : "mic")
                .symbolEffect(.variableColor.iterative, isActive: voice.isListening)
        }
        .help("Search by Voice")
        .accessibilityIdentifier("search.voice")
        .accessibilityValue(voice.isListening ? "listening" : "")
    }
    #endif

    /// The search field's placeholder.
    static let prompt = "Title, author or genre"

    private func run(_ text: String) async {
        guard let q = CrossServerSearch.normalize(text) else {
            results = []
            searchedQuery = nil
            return
        }
        isSearching = true
        let key = model.contentKey
        let servers = model.servers.map { model.client(for: $0) }
        let found = await CrossServerSearch.run(q, on: servers)
        guard !Task.isCancelled else { return }
        results = found
        searchedQuery = q
        searchedContentKey = key
        isSearching = false
    }
}
