import SwiftUI
import MangaCore

/// Searches every server at once for a title, an author or a genre
/// (`SearchMatch`), in steps (John, 2026-12-05):
/// - the search field selected and empty: the profile's recent searches
///   (`SearchPreferences`), each removable (swipe left or Clear All on
///   iPhone and iPad; hold Select > Remove, or Clear All, on Apple TV);
/// - while typing: suggestions, titles first, then authors and artists,
///   then genres and tags (`SearchSuggestions`); Return searches the text
///   (Apple TV, whose keyboard has no Return: a first "Search “…”" row);
/// - after Search: results grouped by server, best match first, or one
///   merged list (Settings > Search > Results, saved per profile).
/// A series page's Search in App doesn't come here: its results open on
/// top of the series page (`SeriesQuery.search`), so Back returns to it.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    /// Clear All waits for OK: the list can't be put back.
    @State private var confirmsClearRecents = false
    @State private var path = NavigationPath()
    /// The text Search was pressed for; results show while the field still
    /// holds it.
    @State private var submitted: String?
    @State private var results: [ServerSearchResults] = []
    @State private var resultsQuery: String?
    /// Results for the text being typed, behind the suggestions; reused
    /// when Search is pressed for the same text.
    @State private var typed: (query: String, text: String, results: [ServerSearchResults])?
    @State private var tagNames: [String]?
    @State private var loadedContentKey: String?
    /// Whether the search field is selected (`isSearching`, read below it).
    @State private var fieldSelected = false
    /// TEMPORARY (SearchProbe `hold`): the Recent list stays 0.6 s after
    /// the search ends.
    @State private var holdsRecents = false
    #if os(iOS)
    @State private var voice = VoiceSearch()
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            page
                // TEMPORARY (SearchProbe): on the page, so the question
                // can come up whichever way the recents are listed.
                .confirmDestructive("Clear recent searches?", isPresented: $confirmsClearRecents,
                                    action: "Clear All", actionID: "search.confirmClearRecents") {
                    model.clearRecentSearches()
                }
                .background { SearchFieldReader(selected: $fieldSelected) }
                #if os(iOS)
                // Always shown under the title: the default drawer stays hidden
                // until the content is pulled down, and an empty Search page
                // has nothing to pull (John, 2026-11-28).
                // TEMPORARY (SearchProbe): the placement, the recents as
                // the field's suggestions and the bar's behaviour vary.
                .searchable(text: $query, placement: SearchProbe.placement, prompt: Self.prompt)
                .modifier(SearchProbeSuggestions(rows: probeRecents))
                .searchPresentationToolbarBehavior(SearchProbe.toolbarBehavior)
                #else
                .searchable(text: $query, prompt: Self.prompt)
                #endif
                .onSubmit(of: .search) { submit(query) }
                .characterLimit(.search, text: $query)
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
        // Words said into the microphone are searched once it stops.
        .onChange(of: voice.isListening) { _, listening in
            if !listening { submit(query) }
        }
        #endif
        #if os(iOS)
        // TEMPORARY (SearchProbe `hold`).
        .onChange(of: fieldSelected) { _, selected in
            guard SearchProbe.holdsRecents, !selected else { return }
            holdsRecents = true
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                holdsRecents = false
            }
        }
        #endif
        .resetsNavigationWhenLeft(path: $path)
        .task(id: "\(model.contentKey)|\(query)|\(submitted ?? "")") { await load() }
    }

    /// TEMPORARY (SearchProbe): a line in the probe's log.
    private func probe(_ text: String) {
        #if os(iOS)
        if SearchProbe.isOn { SearchProbeLog.shared.add(text) }
        #endif
    }

    #if os(iOS)
    /// TEMPORARY (SearchProbe `suggestions`): the recent searches as the
    /// field's suggestions.
    @ViewBuilder
    private var probeRecents: some View {
        if query.isEmpty && !model.recentSearches.isEmpty {
            Section {
                ForEach(model.recentSearches) { entry in
                    Button { open(entry) } label: { SearchRow(entry: entry) }
                        .accessibilityIdentifier("search.recent.\(entry.text)")
                        .contextMenu {
                            Button(role: .destructive) {
                                probe("ROW ACTION remove \(entry.text)")
                                model.removeRecentSearch(entry.id)
                            } label: { Label("Remove", panelImage: "trash") }
                        }
                }
                Button("Clear All", role: .destructive) {
                    probe("ROW ACTION clear all")
                    confirmsClearRecents = true
                }
                .accessibilityIdentifier("search.clearRecents")
            } header: {
                SettingsHeader("Recent")
            }
        }
    }
    #endif

    // MARK: Steps

    private enum Step {
        case noServers, idle, recents, suggestions, results
    }

    private var step: Step {
        if model.servers.isEmpty { return .noServers }
        guard let q = CrossServerSearch.normalize(query) else {
            // Apple TV's search keyboard is always on screen above the page.
            var selected = fieldSelected || holdsRecents || Platform.isTV
            #if os(iOS)
            // TEMPORARY (SearchProbe).
            if SearchProbe.usesSuggestions { selected = false }
            if SearchProbe.alwaysShowsRecents { selected = true }
            #endif
            return selected && !model.recentSearches.isEmpty ? .recents : .idle
        }
        return q == submitted ? .results : .suggestions
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .noServers:
            scrolling {
                BrowseMessage(title: "No servers yet", message: "Add a server in Settings to search it.",
                              systemImage: "server.rack")
            }
        case .idle:
            scrolling { hint }
        case .recents:
            SearchRecentsList(recents: model.recentSearches, open: open,
                              remove: { id in
                                  probe("ROW ACTION remove")
                                  model.removeRecentSearch(id)
                              },
                              clearAll: {
                                  probe("ROW ACTION clear all")
                                  confirmsClearRecents = true
                              })
        case .suggestions:
            SearchSuggestionsList(query: CrossServerSearch.normalize(query) ?? query, suggestions: suggestions,
                                  isLoading: typed?.query != CrossServerSearch.normalize(query),
                                  operators: operatorSuggestions,
                                  search: { submit(query) }, open: open,
                                  complete: { text in
                                      probe("ROW ACTION complete \(text)")
                                      query = text
                                  })
        case .results:
            scrolling { resultsContent }
        }
    }

    private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                content()
            }
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            // Apple TV: Back scrolls the results up before it goes
            // back to the search field.
            .backScrollsToTop()
        }
        .screenMargins()
    }

    private var hint: some View {
        BrowseMessage(title: isListening ? "Listening…" : "Search your servers",
                      message: Platform.isTV ? "Type a title, author or genre, or hold the microphone button on the Siri Remote and say it."
                              : isListening ? "Say a title, author or genre."
                              : "Type a title, author or genre, or tap the microphone at the top and say it.",
                      systemImage: "mic")
            .accessibilityIdentifier("search.hint")
    }

    @ViewBuilder
    private var resultsContent: some View {
        if resultsQuery != submitted {
            ProgressView().frame(maxWidth: .infinity).padding(80)
        } else if results.isEmpty {
            BrowseMessage(title: "No results", message: "Nothing matched “\(submitted ?? "")” on your servers.",
                          systemImage: "magnifyingglass")
        } else {
            if model.searchPreferences.mergesServers {
                let merged = CrossServerSearch.merged(results, query: submitted ?? "")
                SeriesGrid(series: merged, showsServer: true)
                    .accessibilityIdentifier("search.merged")
                errors
            } else {
                ForEach(results) { group in
                    if let error = group.errorMessage {
                        serverError(group.server.name, error)
                    } else {
                        SeriesShelf(title: "\(group.server.name) (\(group.series.count))", series: group.series,
                                    identifier: "search.\(group.server.name)")
                        if group.skippedFilters > 0 {
                            Text(group.skippedFilters == 1
                                 ? "\(group.server.name) can't filter by genre, tag or status, so one filter was skipped."
                                 : "\(group.server.name) can't filter by genre, tag or status, so \(group.skippedFilters) filters were skipped.")
                                .font(TextStyle.detail)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("search.skipped.\(group.server.name)")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var errors: some View {
        ForEach(results.filter { $0.errorMessage != nil }) { group in
            serverError(group.server.name, group.errorMessage ?? "")
        }
    }

    private func serverError(_ name: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.headline).foregroundStyle(.secondary)
            Text(message).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var suggestions: SearchSuggestions {
        guard let typed else { return SearchSuggestions() }
        // Series opened only with the PIN aren't suggested; they still
        // show, blurred, in the results.
        let shown = typed.results.map { group in
            var group = group
            group.series = group.series.filter { !$0.isBlurred }
            return group
        }
        return SearchSuggestions.build(query: typed.text, results: shown, tagNames: tagNames ?? [])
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
                  panelImage: voice.isListening ? "waveform" : "mic")
                .symbolEffect(.variableColor.iterative, isActive: voice.isListening)
        }
        .help("Search by Voice")
        .accessibilityIdentifier("search.voice")
        .accessibilityValue(voice.isListening ? "listening" : "")
    }
    #endif

    /// The search field's placeholder.
    static let prompt = "Title, author or genre"

    /// The query with operators, or nil when it is plain words. Operators
    /// are for iPhone and iPad (John, 2026-12-07): Apple TV searches the
    /// text as typed.
    private static func operatorQuery(_ text: String) -> SearchQuery? {
        #if os(iOS)
        let query = SearchQuery(text)
        return query.usesOperators ? query : nil
        #else
        return nil
        #endif
    }

    /// Operator autocomplete for the last word typed (iPhone and iPad).
    private var operatorSuggestions: (items: [OperatorSuggestion], isValue: Bool) {
        #if os(iOS)
        OperatorSuggestions.build(text: query, tagNames: tagNames ?? [], serverNames: model.servers.map(\.name),
                                  people: suggestions.people.map(\.name))
        #else
        ([], false)
        #endif
    }

    // MARK: Actions

    /// Search pressed (or the suggestions' first row): shows the results
    /// and keeps the text in the recent list.
    private func submit(_ text: String) {
        guard let q = CrossServerSearch.normalize(text) else { return }
        if query != q { query = q }
        submitted = q
        model.recordRecentSearch(RecentSearch(kind: .query, text: q))
        // The results behind the suggestions are the same search.
        if let typed, typed.query == q, typed.text == q, loadedContentKey == model.contentKey {
            results = typed.results
            resultsQuery = q
        }
    }

    /// A suggestion or a recent entry picked.
    private func open(_ entry: RecentSearch) {
        probe("ROW ACTION open \(entry.text)")
        switch entry.kind {
        case .query:
            submit(entry.text)
            return
        case .series:
            guard let series = entry.series else { return }
            path.append(series)
        case .person:
            path.append(SeriesQuery.search(entry.text))
        case .tag:
            path.append(SeriesQuery.tag(entry.text))
        }
        model.recordRecentSearch(RecentSearch(kind: entry.kind, text: entry.text, series: entry.series))
    }

    private func load() async {
        // Anything from before a server or library change is dropped.
        if loadedContentKey != model.contentKey {
            results = []
            resultsQuery = nil
            typed = nil
            tagNames = nil
            loadedContentKey = model.contentKey
        }
        guard let q = CrossServerSearch.normalize(query) else { return }
        let servers = model.servers.map { model.client(for: $0) }
        let operators = Self.operatorQuery(q)
        if q == submitted {
            guard resultsQuery != q else { return }
            let found: [ServerSearchResults]
            #if os(iOS)
            if let operators {
                found = await OperatorSearch.run(operators, on: servers, local: model.operatorSearchLocal())
            } else {
                found = await CrossServerSearch.run(q, on: servers)
            }
            #else
            found = await CrossServerSearch.run(q, on: servers)
            #endif
            guard !Task.isCancelled else { return }
            results = found
            resultsQuery = q
            return
        }
        // Wait for typing to pause before hitting every server.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let needsNames = tagNames == nil
        async let names: [String]? = needsNames ? model.searchTagNames() : nil
        // With operators, the suggestions come from the query's own text
        // (`author:lan` suggests from "lan").
        let text = operators.map { $0.textSearches.first ?? "" } ?? q
        var found: [ServerSearchResults] = []
        if !text.isEmpty { found = await CrossServerSearch.run(text, on: servers) }
        let loadedNames = await names
        guard !Task.isCancelled else { return }
        if let loadedNames { tagNames = loadedNames }
        typed = (q, text, found)
    }
}

/// Reports whether the search field above is selected: `isSearching` can
/// only be read below `.searchable`.
private struct SearchFieldReader: View {
    @Environment(\.isSearching) private var isSearching
    @Binding var selected: Bool

    var body: some View {
        Color.clear
            .onChange(of: isSearching, initial: true) { _, value in
                selected = value
                #if os(iOS)
                // TEMPORARY (SearchProbe).
                if SearchProbe.isOn { SearchProbeLog.shared.searching(value) }
                #endif
            }
    }
}

#if os(iOS)
/// TEMPORARY (SearchProbe `suggestions`): `rows` as the field's search
/// suggestions; nothing otherwise.
private struct SearchProbeSuggestions<Rows: View>: ViewModifier {
    let rows: Rows

    func body(content: Content) -> some View {
        if SearchProbe.usesSuggestions {
            content.searchSuggestions { rows }
        } else {
            content
        }
    }
}
#endif

/// The recent list, shown while the search field is selected and empty.
private struct SearchRecentsList: View {
    let recents: [RecentSearch]
    let open: (RecentSearch) -> Void
    let remove: (RecentSearch.ID) -> Void
    let clearAll: () -> Void

    var body: some View {
        List {
            Section {
                ForEach(recents) { entry in
                    Button { open(entry) } label: { SearchRow(entry: entry) }
                        .accessibilityIdentifier("search.recent.\(entry.text)")
                        // A series: Play/Pause opens the reader (Apple TV).
                        .playOpensReader(entry.kind == .series ? entry.series : nil)
                        #if os(iOS)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { remove(entry.id) } label: { Label("Remove", panelImage: "trash") }
                        }
                        #else
                        .contextMenu {
                            Button(role: .destructive) { remove(entry.id) } label: { Label("Remove", panelImage: "trash") }
                            Button(role: .destructive, action: clearAll) { Label("Clear All", panelImage: "clear") }
                        }
                        #endif
                }
                #if os(tvOS)
                Button("Clear All", role: .destructive, action: clearAll)
                    .accessibilityIdentifier("search.clearRecents")
                #endif
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    SettingsHeader("Recent")
                    #if os(iOS)
                    Spacer()
                    Button("Clear All", action: clearAll)
                        .font(.callout)
                        .textCase(nil)
                        .accessibilityIdentifier("search.clearRecents")
                    #endif
                }
            }
        }
        .listStyle(searchListStyle)
        .accessibilityIdentifier("search.recents")
    }
}

/// Suggestions while typing: on Apple TV a row that searches the text as
/// typed, then titles, authors and artists, genres and tags. Scrolls.
private struct SearchSuggestionsList: View {
    let query: String
    let suggestions: SearchSuggestions
    let isLoading: Bool
    /// Operator autocomplete; values of a field being typed come first.
    let operators: (items: [OperatorSuggestion], isValue: Bool)
    let search: () -> Void
    let open: (RecentSearch) -> Void
    /// Rewrites the query with a picked operator.
    let complete: (String) -> Void

    var body: some View {
        List {
            if operators.isValue { operatorSection }
            Section {
                // Apple TV's keyboard has no Return, so this row runs the
                // search there; iPhone and iPad use Return (John, 2026-12-07).
                #if os(tvOS)
                Button(action: search) {
                    Label {
                        Text("Search “\(query)”").fullTextOnFocus(1)
                    } icon: {
                        Image(panelName: "magnifyingglass")
                    }
                }
                .accessibilityIdentifier("search.submitRow")
                #endif
                if isLoading && suggestions.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            if !suggestions.titles.isEmpty {
                Section(settingsHeader: "Titles") {
                    ForEach(suggestions.titles) { series in
                        let entry = RecentSearch(kind: .series, text: series.title, series: series)
                        Button { open(entry) } label: { SearchRow(entry: entry) }
                            .accessibilityIdentifier("search.suggestion.title.\(series.title)")
                            .playOpensReader(series)
                    }
                }
            }
            if !suggestions.people.isEmpty {
                Section(settingsHeader: "Authors and Artists") {
                    ForEach(suggestions.people, id: \.name) { person in
                        Button { open(RecentSearch(kind: .person, text: person.name)) } label: {
                            SearchRow(entry: RecentSearch(kind: .person, text: person.name),
                                      detail: person.seriesCount == 1 ? "1 series" : "\(person.seriesCount) series")
                        }
                        .accessibilityIdentifier("search.suggestion.person.\(person.name)")
                    }
                }
            }
            if !suggestions.tags.isEmpty {
                Section(settingsHeader: "Genres and Tags") {
                    ForEach(suggestions.tags, id: \.name) { tag in
                        Button { open(RecentSearch(kind: .tag, text: tag.name)) } label: {
                            SearchRow(entry: RecentSearch(kind: .tag, text: tag.name), detail: tag.kind.rowTitle)
                        }
                        .accessibilityIdentifier("search.suggestion.tag.\(tag.name)")
                    }
                }
            }
            if !operators.isValue { operatorSection }
        }
        .listStyle(searchListStyle)
        .accessibilityIdentifier("search.suggestions")
    }

    /// Picking one writes it into the box and keeps the keyboard up.
    @ViewBuilder
    private var operatorSection: some View {
        if !operators.items.isEmpty {
            Section(settingsHeader: "Filters") {
                ForEach(operators.items, id: \.completion) { item in
                    Button { complete(item.completion) } label: {
                        HStack(spacing: Space.m) {
                            Label {
                                Text(item.label).lineLimit(1) // full-text: fixed label (the app's own filter names)
                            } icon: {
                                Image(panelName: "line.3.horizontal.decrease.circle").foregroundStyle(.secondary)
                            }
                            Spacer(minLength: Space.m)
                            Text(item.detail)
                                .font(TextStyle.detail)
                                .foregroundStyle(.secondary)
                                .lineLimit(1) // full-text: fixed label
                        }
                        #if os(iOS)
                        .foregroundStyle(Color(uiColor: .label))
                        #endif
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("search.operator.\(item.label)")
                }
            }
        }
    }
}

/// One recent entry or suggestion: an icon for its kind, the text, and a
/// detail on the right (a series' server, a person's series count).
private struct SearchRow: View {
    @Environment(AppModel.self) private var model
    let entry: RecentSearch
    var detail: String? = nil

    var body: some View {
        HStack(spacing: Space.m) {
            Label {
                Text(entry.text).fullTextOnFocus(1)
            } icon: {
                Image(panelName: icon).foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.m)
            if let trailing = detail ?? serverName {
                Text(trailing)
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .fullTextOnFocus(1)
            }
        }
        .fullTextMenu(entry.text, detail ?? serverName)
        #if os(iOS)
        .foregroundStyle(Color(uiColor: .label))
        #endif
        .contentShape(Rectangle())
    }

    private var icon: String {
        switch entry.kind {
        case .query: return "clock.arrow.circlepath"
        case .series: return "book"
        case .person: return "person"
        case .tag: return "tag"
        }
    }

    /// A series' server, when there is more than one.
    private var serverName: String? {
        guard let id = entry.series?.ref.serverID, model.servers.count > 1 else { return nil }
        return model.servers.first(where: { $0.id == id })?.name
    }
}

private extension GenreVocabulary.Kind {
    var rowTitle: String {
        switch self {
        case .genre: return "Genre"
        case .demographic: return "Demographic"
        case .tag: return "Tag"
        }
    }
}

#if os(iOS)
private let searchListStyle = PlainListStyle()
#else
private let searchListStyle = GroupedListStyle()
#endif
