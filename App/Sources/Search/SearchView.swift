import SwiftUI
import MangaCore

/// Searches every server at once for a title, an author or a genre
/// (`SearchMatch`), in steps (John, 2026-12-05):
/// - the search field selected and empty: the profile's recent searches
///   (`SearchPreferences`), each removable (swipe left or Clear All on
///   iPhone and iPad; hold Select > Remove, or Clear All, on Apple TV).
///   On iPad the list stays once the field is let go (`recentsStay`);
/// - while typing: suggestions, titles first, then authors and artists,
///   then genres and tags (`SearchSuggestions`); Return searches the text
///   (Apple TV, whose keyboard has no Return: a first "Search “…”" row);
/// - after Search: results grouped by server, best match first, or one
///   merged list (Settings > Search > Results, saved per profile).
/// A series page's Search in App doesn't come here: its results open on
/// top of the series page (`SeriesQuery.search`), so Back returns to it.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    #if targetEnvironment(macCatalyst)
    /// The page's own field, over which this shows (`MacSearchHost`).
    @Environment(\.macSearch) private var field
    @Environment(\.macSeriesPage) private var macSeriesPage
    private var query: String {
        get { field?.text ?? "" }
        nonmutating set { field?.text = newValue }
    }
    #else
    @State private var query = ""
    #endif
    /// Clear All waits for OK: the list can't be put back.
    @State private var confirmsClearRecents = false
    @State private var path = NavigationPath()
    /// The text Search was pressed for; results show while the field still
    /// holds it.
    @State private var submitted: String?
    /// It was typed in quotes, which `submitted` hasn't: the words as one piece.
    @State private var isQuoted = false
    @State private var results: [ServerSearchResults] = []
    @State private var resultsQuery: String?
    /// Results for the text being typed, behind the suggestions; reused
    /// when Search is pressed for the same text.
    @State private var typed: (query: String, text: String, results: [ServerSearchResults])?
    @State private var tagNames: [String]?
    /// Loaded once `collection:` is typed.
    @State private var collectionNames: [String]?
    @State private var loadedContentKey: String?
    /// Whether the search field is selected (`isSearching`, read below it).
    @State private var fieldSelected = false
    /// iPad only: the Recent list stays on the page after the field is let
    /// go. iPadOS 26 and later end the search on any touch outside a
    /// selected, empty field and only then hand that touch to what is
    /// under it, so a list that left with the search would never get the
    /// tap, swipe or Clear All meant for it. It stays until a search
    /// runs, the list is cleared or Search is left.
    @State private var recentsStay = false
    #if os(iOS)
    @Environment(\.featureAccess) private var featureAccess
    @State private var listDraft: SmartListDraft?
    @State private var listNote: String?
    @State private var isDraftingList = false
    @State private var voice = VoiceSearch()
    #if !targetEnvironment(macCatalyst)
    @State private var fieldMargins = SearchFieldMargins()
    #endif
    #endif

    #if targetEnvironment(macCatalyst)
    var body: some View {
        page
            .environment(\.pageWidth, .infinity)
            .modifier(SaveSmartListPrompt(draft: $listDraft, note: $listNote))
            .onChange(of: field?.asksResults, initial: true) { _, asks in
                guard asks == true else { return }
                field?.asksResults = false
                submit(query)
            }
            .task(id: "\(model.contentKey)|\(query)|\(submitted ?? "")|\(isQuoted)") { await load() }
            .onChange(of: step == .results && resultsQuery == submitted ? results.filter { !$0.series.isEmpty }.count : nil, initial: true) { macSeriesPage?.servers = $1 }
    }

    /// Over a page, the page's own stack opens it.
    private func open<Page: Hashable>(page: Page) { MacSeriesRequest.shared.open(page, profile: model.activeProfile.id) }
    #else
    private func open<Page: Hashable>(page: Page) { path.append(page) }

    var body: some View {
        NavigationStack(path: $path) {
            searchPage
                .characterLimit(.search, text: $query)
                #if os(iOS)
                .browseBar("Search") { microphone }
                .environment(\.titleOnReadingColumn, true)
                .voiceSearchAlert(voice)
                .modifier(SaveSmartListPrompt(draft: $listDraft, note: $listNote))
                #else
                .browseBar("Search")
                #endif
                .seriesNavigation(path: $path)
        }
        #if os(iOS)
        .onDisappear {
            voice.stop()
            recentsStay = false
        }
        // Words said into the microphone are searched once it stops.
        .onChange(of: voice.isListening) { _, listening in
            if !listening { submit(query) }
        }
        #endif
        .resetsNavigationWhenLeft(path: $path)
        .task(id: "\(model.contentKey)|\(query)|\(submitted ?? "")|\(isQuoted)") { await load() }
    }
    #endif

    #if !targetEnvironment(macCatalyst)
    /// The page under the search field.
    @ViewBuilder
    private var searchPage: some View {
        #if os(tvOS)
        // UIKit's search field, not `.searchable`, which broke Korean
        // syllables as they were typed (`TVSearchField`, John 2026-12-09).
        TVSearchField(text: $query, prompt: Self.prompt, onSubmit: { submit(query) }) {
            page.environment(\.openSeriesFromPoster, { path.append($0) })
        }
        .ignoresSafeArea()
        #else
        page
            .background { SearchFieldReader(changed: fieldSelectionChanged) }
            .background { SearchFieldOnColumn(isOn: Layout.usesIPadShell(sizeClass: sizeClass),
                                              margins: fieldMargins) }
            // Always shown under the title: the default drawer stays hidden
            // until the content is pulled down, and an empty Search page
            // has nothing to pull (John, 2026-11-28).
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Self.prompt)
            .searchPresentationToolbarBehavior(Self.toolbarBehavior)
            .onSubmit(of: .search) { submit(query) }
        #endif
    }
    #endif

    // MARK: Steps

    private enum Step {
        case noServers, idle, recents, suggestions, results
    }

    private var step: Step {
        if model.servers.isEmpty { return .noServers }
        guard let q = CrossServerSearch.normalize(query) else {
            // Apple TV's keyboard is always up: its recents are part of
            // Discover (`tvRecents`).
            #if targetEnvironment(macCatalyst)
            return .idle // the recent searches stand over Browse
            #else
            return (fieldSelected || recentsStay) && !Platform.isTV && !model.recentSearches.isEmpty ? .recents : .idle
            #endif
        }
        return q == submitted ? .results : .suggestions
    }

    /// The search field was selected or let go. On iPad, letting go of it
    /// over the Recent list keeps the list (`recentsStay`), decided in the
    /// same update that records the field as let go, so the list is never
    /// taken away in between.
    private func fieldSelectionChanged(_ selected: Bool) {
        if selected {
            recentsStay = false
        } else if Platform.isPadOrMac, fieldSelected, step == .recents {
            recentsStay = true
        }
        fieldSelected = selected
    }

    #if os(iOS)
    /// iPad keeps the title and the microphone in place while the field is
    /// selected: the bar would otherwise hide them, then bring them back
    /// when the search ends and move the page under the finger that ended
    /// it. iPhone keeps the system's behaviour.
    private static var toolbarBehavior: SearchPresentationToolbarBehavior {
        Platform.isPadOrMac ? .avoidHidingContent : .automatic
    }
    #endif

    @ViewBuilder
    private var page: some View {
        switch step {
        case .noServers:
            scrolling {
                BrowseMessage(title: "No servers yet", message: "Add a server to search it.",
                              systemImage: "server.rack", offersAddServer: true)
            }
        case .idle:
            scrolling {
                // Not kept as recent searches: nothing was searched.
                DiscoverSections(recents: { shownRecents }, openTag: { open(page: SeriesQuery.tag($0)) },
                                 openSeries: { open(page: $0) }, openBrowse: { open(page: $0) })
                if showsHint { hint }
            }
            .confirmDestructive("Clear recent searches?", isPresented: $confirmsClearRecents,
                                action: "Clear All", actionID: "search.confirmClearRecents") {
                model.clearRecentSearches()
            }
        case .recents:
            SearchRecentsList(recents: model.recentSearches, open: open,
                              remove: { model.removeRecentSearch($0) },
                              clearAll: { confirmsClearRecents = true })
                .confirmDestructive("Clear recent searches?", isPresented: $confirmsClearRecents,
                                    action: "Clear All", actionID: "search.confirmClearRecents") {
                    model.clearRecentSearches()
                    recentsStay = false
                }
        case .suggestions:
            SearchSuggestionsList(query: CrossServerSearch.normalize(query) ?? query, suggestions: suggestions,
                                  isLoading: typed?.query != CrossServerSearch.normalize(query),
                                  operators: operatorSuggestions,
                                  search: { submit(query) }, open: open, pickTag: pick, complete: { query = $0 })
        case .results:
            scrolling { resultsContent }
        }
    }

    private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.vertical) {
            ShelfStack(spacing: platformValue(tv: 40, touch: Space.xl)) {
                content()
            }
            // Mac: results start as far under the field as Browse does.
            .padding(.top, Platform.isMac && step == .results ? Space.s : 0)
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            // Apple TV: Back scrolls the results up before it goes
            // back to the search field.
            .backScrollsToTop()
            .readableButtons()
        }
        .iPadReadingScrollColumn()
    }

    /// Apple TV and the Mac: the recent searches at the top of Discover.
    /// Apple TV: hold Select for Remove or Clear All.
    @ViewBuilder
    private var shownRecents: some View {
        #if targetEnvironment(macCatalyst)
        if !model.recentSearches.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline) {
                    SearchHeader(title: "Recent")
                    Spacer(minLength: Space.m)
                    Button("Clear All") { confirmsClearRecents = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                        .accessibilityIdentifier("search.clearRecents")
                }
                VStack(spacing: 0) {
                    ForEach(model.recentSearches) { entry in
                        Button { open(entry) } label: { SearchRow(entry: entry, remove: { model.removeRecentSearch(entry.id) }).frame(minHeight: MacWindowMetrics.sidebarRow).hoverFill(past: Space.s) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("search.recent.\(entry.text)")
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("search.recents")
        }
        #elseif os(tvOS)
        if !model.recentSearches.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                SettingsHeader("Recent")
                ForEach(model.recentSearches) { entry in
                    Button { open(entry) } label: { SearchRow(entry: entry) }
                        .accessibilityIdentifier("search.recent.\(entry.text)")
                        .playOpensReader(entry.kind == .series ? entry.series : nil)
                        .contextMenu {
                            Button(role: .destructive) { model.removeRecentSearch(entry.id) } label: { Label("Remove", panelImage: "trash") }
                            Button(role: .destructive) { confirmsClearRecents = true } label: { Label("Clear All", panelImage: "trash") }
                        }
                }
                Button("Clear All", role: .destructive) { confirmsClearRecents = true }
                    .accessibilityIdentifier("search.clearRecents")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("search.recents")
            .tvFocusSection()
        }
        #endif
    }

    /// iPhone landscape has no room for the hint under Browse (it ended
    /// under the tab bar); the field's prompt says the same.
    private var showsHint: Bool {
        #if os(iOS)
        // The Mac's page has its field at the top and nothing to tap.
        verticalSizeClass != .compact && !Platform.isMac
        #else
        true
        #endif
    }

    private var hint: some View {
        BrowseMessage(title: isListening ? "Listening…" : "Search your servers",
                      message: Platform.isTV ? "Type a title, author or genre, or hold the microphone button on the Siri Remote and say it."
                              : isListening ? "Say a title, author or genre."
                              : DeviceName.words("Type a title, author or genre, or tap the microphone at the top and say it."),
                      systemImage: "mic")
            .accessibilityIdentifier("search.hint")
    }

    @ViewBuilder
    private var resultsContent: some View {
        if resultsQuery != submitted {
            ProgressView().frame(maxWidth: .infinity).padding(80)
        } else if results.allSatisfy({ $0.series.isEmpty && $0.errorMessage == nil }) {
            BrowseMessage(title: "No results",
                          message: "Nothing matched “\(submitted ?? "")” on your servers. Check the spelling, or try fewer words.",
                          systemImage: "magnifyingglass")
            #if os(iOS)
            withoutFilters
            #endif
            ForEach(results) { notes($0) }
        } else {
            #if os(iOS)
            saveAsSmartList
            #endif
            if model.searchPreferences.mergesServers {
                let merged = CrossServerSearch.merged(results, query: submitted ?? "")
                SeriesGrid(series: merged, showsServer: true)
                    .accessibilityIdentifier("search.merged")
                ForEach(results) { notes($0) }
                errors
            } else {
                ForEach(results) { group in
                    if let error = group.errorMessage {
                        serverError(group.server.name, error)
                    } else {
                        #if targetEnvironment(macCatalyst)
                        if !group.series.isEmpty { MacServerResults(server: group.server.name, series: group.series).id("\(group.server.id)|\(submitted ?? "")") }
                        #else
                        SeriesShelf(title: "\(group.server.name) (\(group.series.count))", series: group.series,
                                    identifier: "search.\(group.server.name)")
                        #endif
                        notes(group)
                    }
                }
            }
        }
    }

    /// What a server's results leave out.
    @ViewBuilder
    private func notes(_ group: ServerSearchResults) -> some View {
        if group.skippedFilters > 0 {
            Text(group.skippedFilters == 1
                 ? "\(group.server.name) can't use one of the filters, so it was skipped."
                 : "\(group.server.name) can't use \(group.skippedFilters) of the filters, so they were skipped.")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("search.skipped.\(group.server.name)")
        }
        if group.narrowedPartly {
            Text("Only the first \(OperatorSearch.countLimit) series on \(group.server.name) were counted. Add a word or a genre to narrow the search.")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("search.uncounted.\(group.server.name)")
        }
    }

    #if os(iOS)
    /// A search with filters that can be rules: keeps it as a smart list.
    @ViewBuilder
    private var saveAsSmartList: some View {
        if let submitted, featureAccess.isUnlocked(.smartLists), SearchQuery(submitted).smartListRules() != nil {
            Button {
                Task { await draftSmartList(submitted) }
            } label: {
                Label("Save as Smart List", panelImage: "line.3.horizontal.decrease.circle")
            }
            .borderedButtonStyle()
            .disabled(isDraftingList)
            .accessibilityIdentifier("search.saveSmartList")
            SmartListSavedNote(note: listNote)
        }
    }

    private func draftSmartList(_ text: String) async {
        let query = SearchQuery(text)
        // `author:` takes part of a name: the rule needs whole ones.
        let asksAuthor = query.smartListRules()?.rules.rules.contains { $0.field == .author } == true
        listNote = nil
        isDraftingList = true
        defer { isDraftingList = false }
        let people = asksAuthor ? await model.browsePeople().map(\.name) : []
        guard submitted == text else { return }
        if asksAuthor, people.isEmpty {
            listNote = "Couldn't load the authors on your servers. Try again."
            return
        }
        guard let (rules, isPartial) = query.smartListRules(people: people, servers: model.servers.map(\.name)) else {
            listNote = "Type more of the author's name to save this search."
            return
        }
        listDraft = SmartListDraft(name: text, rules: rules, isPartial: isPartial)
    }

    /// Nothing matched: the same search without each of its filters.
    private var withoutFilters: some View {
        VStack(spacing: Space.m) {
            ForEach(SearchQuery(submitted ?? "").withoutEachFilter, id: \.query) { option in
                Button(option.filter.lowercased().hasPrefix("server:") ? "Search All Servers"
                       : "Search Without \(option.filter)") { submit(option.query) }
                    .borderedButtonStyle()
                    .accessibilityIdentifier("search.without.\(option.filter)")
            }
        }
        .frame(maxWidth: .infinity)
    }
    #endif

    @ViewBuilder
    private var errors: some View {
        ForEach(results.filter { $0.errorMessage != nil }) { group in
            serverError(group.server.name, group.errorMessage ?? "")
        }
    }

    private func serverError(_ name: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(AppFont.ui(.headline)).foregroundStyle(.secondary)
            Text(message).font(AppFont.ui(.callout)).foregroundStyle(.secondary)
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
        var built = SearchSuggestions.build(query: typed.text, results: shown, tagNames: tagNames ?? [])
        #if os(iOS)
        // Mid-query, genres and tags match the last word, and picking one
        // writes it into the query (`facetCompletion`).
        if let word = OperatorSuggestions.facetWord(of: query) {
            built.tags = SearchSuggestions.build(query: word, results: [], tagNames: tagNames ?? []).tags
        }
        #endif
        return built
    }

    /// A genre or tag suggestion picked: mid-query on iPhone and iPad it
    /// joins the query as `genre:` or `tag:` (John, 2026-12-15); otherwise
    /// its page opens across servers.
    private func pick(_ tag: SearchSuggestions.Tag) {
        #if os(iOS)
        if let completion = OperatorSuggestions.facetCompletion(text: query, name: tag.name, kind: tag.kind) {
            query = completion
            return
        }
        #endif
        open(RecentSearch(kind: .tag, text: tag.name))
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
                                  people: suggestions.people.map(\.name), listNames: model.readingLists.map(\.name),
                                  collectionNames: collectionNames ?? [])
        #else
        ([], false)
        #endif
    }

    // MARK: Actions

    /// Search pressed (or the suggestions' first row): shows the results
    /// and keeps the text in the recent list.
    private func submit(_ text: String) {
        guard let q = CrossServerSearch.normalize(text) else { return }
        let quoted = CrossServerSearch.isQuoted(text)
        // The field and the recent list keep the quotes.
        let shown = quoted ? text.trimmingCharacters(in: .whitespaces) : q
        if query != shown { query = shown }
        submitted = q
        if isQuoted != quoted {
            isQuoted = quoted
            (typed, resultsQuery) = (nil, nil) // another search, by the same words
        }
        #if os(iOS)
        listNote = nil
        #endif
        recentsStay = false
        model.recordRecentSearch(RecentSearch(kind: .query, text: shown))
        // The results behind the suggestions are the same search.
        if let typed, typed.query == q, typed.text == q, loadedContentKey == model.contentKey {
            results = typed.results
            resultsQuery = q
        }
    }

    /// A suggestion or a recent entry picked.
    private func open(_ entry: RecentSearch) {
        switch entry.kind {
        case .query:
            submit(entry.text)
            return
        case .series:
            guard let series = entry.series else { return }
            open(page: series)
        case .person:
            open(page: SeriesQuery.search(entry.text))
        case .tag:
            open(page: SeriesQuery.tag(entry.text))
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
            collectionNames = nil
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
                found = await CrossServerSearch.run(q, on: servers, splitsWords: !isQuoted)
            }
            #else
            found = await CrossServerSearch.run(q, on: servers, splitsWords: !isQuoted)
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
        if !text.isEmpty { found = await CrossServerSearch.run(operators == nil ? query : text, on: servers, splitsWords: operators == nil) }
        let loadedNames = await names
        guard !Task.isCancelled else { return }
        if let loadedNames { tagNames = loadedNames }
        // With its quotes, so Return without them asks again.
        typed = (q, operators == nil && CrossServerSearch.isQuoted(query) ? query : text, found)
        #if os(iOS)
        if collectionNames == nil, q.lowercased().contains("collection:") {
            let loaded = await model.searchCollectionNames()
            guard !Task.isCancelled else { return }
            collectionNames = loaded
        }
        #endif
    }
}

#if os(iOS)
/// Reports whether the search field above is selected: `isSearching` can
/// only be read below `.searchable`. Apple TV's keyboard is always on
/// screen, so its field counts as selected (`step`).
private struct SearchFieldReader: View {
    @Environment(\.isSearching) private var isSearching
    let changed: (Bool) -> Void

    var body: some View {
        Color.clear
            .onChange(of: isSearching, initial: true) { _, value in changed(value) }
    }
}
#endif

#if os(iOS) && !targetEnvironment(macCatalyst)
/// iPad: puts the search field on the reading column. The system draws it in
/// the navigation bar, as wide as the window, and SwiftUI has no setting for
/// that. It follows the bar's own margins, and not the search bar's; the
/// title and the buttons stay where they are.
private struct SearchFieldOnColumn: UIViewRepresentable {
    let isOn: Bool
    let margins: SearchFieldMargins

    func makeUIView(context: Context) -> Probe { Probe(shared: margins) }

    func updateUIView(_ view: Probe, context: Context) {
        view.isOn = isOn
        view.setNeedsLayout()
    }

    final class Probe: UIView {
        var isOn = false
        private let shared: SearchFieldMargins

        init(shared: SearchFieldMargins) {
            self.shared = shared
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window == nil else {
                shared.probes.insert(ObjectIdentifier(self))
                return setNeedsLayout()
            }
            shared.probes.remove(ObjectIdentifier(self))
            // A page pushed over Search has the same bar.
            if shared.probes.isEmpty { shared.restore() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            var next: UIResponder? = self
            while let responder = next, (responder as? UIViewController)?.navigationController == nil {
                next = responder.next
            }
            guard isOn, let page = next as? UIViewController, let bar = page.navigationController?.navigationBar,
                  let line = Layout.contentLine(in: page.view, onReadingColumn: true) else { return shared.restore() }
            let margins = shared.changed?.margins ?? bar.directionalLayoutMargins
            shared.changed = (bar, margins)
            let side = line - page.view.convert(CGPoint.zero, to: nil).x
            bar.directionalLayoutMargins = NSDirectionalEdgeInsets(top: margins.top, leading: side,
                                                                   bottom: margins.bottom, trailing: side)
        }
    }
}

/// The bar whose margins `SearchFieldOnColumn` changed. Each step of Search
/// (Browse, Recent, results) has its own probe and the old one leaves last,
/// after its fade, so only the last probe gone restores the bar.
@MainActor
private final class SearchFieldMargins {
    var probes: Set<ObjectIdentifier> = []
    var changed: (bar: UINavigationBar, margins: NSDirectionalEdgeInsets)?

    func restore() {
        if let changed { changed.bar.directionalLayoutMargins = changed.margins }
        changed = nil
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
                        .font(AppFont.ui(.callout))
                        .textCase(nil)
                        .accessibilityIdentifier("search.clearRecents")
                    #endif
                }
            }
        }
        .searchListStyle()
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
    /// A genre or tag picked: opens its page or joins the query.
    let pickTag: (SearchSuggestions.Tag) -> Void
    /// Rewrites the query with a picked operator.
    let complete: (String) -> Void
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSearch) private var field

    /// As the rows are, for the arrows (`MacSearch.step`).
    private var inOrder: [(id: String, open: () -> Void)] {
        let filters = operators.items.map { item in (id: "operator.\(item.completion)", open: { complete(item.completion) }) }
        return (operators.isValue ? filters : [])
            + suggestions.titles.map { series in ("title.\(series.id)", { open(RecentSearch(kind: .series, text: series.title, series: series)) }) }
            + suggestions.people.map { person in ("person.\(person.name)", { open(RecentSearch(kind: .person, text: person.name)) }) }
            + suggestions.tags.map { tag in ("tag.\(tag.name)", { pickTag(tag) }) }
            + (operators.isValue ? [] : filters)
    }
    #endif

    var body: some View {
        #if targetEnvironment(macCatalyst)
        ScrollViewReader { rows in
            List { sections.listRowInsets(.vertical, 0) }
                .searchListStyle()
                .onChange(of: field?.picked) { if let id = $1 { rows.scrollTo(id) } }
        }
        .onChange(of: inOrder.map(\.id), initial: true) { field?.suggested = inOrder }
        .onDisappear { field?.suggested = [] }
        .accessibilityIdentifier("search.suggestions")
        #else
        List { sections }
            .searchListStyle()
            .accessibilityIdentifier("search.suggestions")
        #endif
    }

    @ViewBuilder private var sections: some View {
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
            #if targetEnvironment(macCatalyst)
            if !isLoading, suggestions.isEmpty, operators.items.isEmpty {
                Text("No suggestions. Press Return to search all servers.").foregroundStyle(.secondary)
            }
            #endif
        }
        if !suggestions.titles.isEmpty {
            Section(searchHeader: "Titles") {
                ForEach(suggestions.titles) { series in
                    let entry = RecentSearch(kind: .series, text: series.title, series: series)
                    Button { open(entry) } label: { SearchRow(entry: entry) }
                        .macSuggestion("title.\(series.id)")
                        .accessibilityIdentifier("search.suggestion.title.\(series.title)")
                        .playOpensReader(series)
                }
            }
        }
        if !suggestions.people.isEmpty {
            Section(searchHeader: Platform.isMac ? "Authors" : "Authors and Artists") {
                ForEach(suggestions.people, id: \.name) { person in
                    Button { open(RecentSearch(kind: .person, text: person.name)) } label: {
                        SearchRow(entry: RecentSearch(kind: .person, text: person.name),
                                  detail: MetaLine.join([person.roles.isEmpty ? "" : BrowseListView.roleLine(person.roles),
                                                         LibraryStats.seriesLabel(person.seriesCount)]))
                    }
                    .macSuggestion("person.\(person.name)")
                    .accessibilityIdentifier("search.suggestion.person.\(person.name)")
                }
            }
        }
        if !suggestions.tags.isEmpty {
            Section(searchHeader: "Genres and Tags") {
                ForEach(suggestions.tags, id: \.name) { tag in
                    Button { pickTag(tag) } label: {
                        SearchRow(entry: RecentSearch(kind: .tag, text: tag.name), detail: tag.kind.rowTitle)
                    }
                    .macSuggestion("tag.\(tag.name)")
                    .accessibilityIdentifier("search.suggestion.tag.\(tag.name)")
                }
            }
        }
        if !operators.isValue { operatorSection }
    }

    /// Picking one writes it into the box and keeps the keyboard up.
    @ViewBuilder
    private var operatorSection: some View {
        if !operators.items.isEmpty {
            Section(searchHeader: "Filters") {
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
                    .macSuggestion("operator.\(item.completion)")
                    .accessibilityIdentifier("search.operator.\(item.label)")
                }
            }
        }
    }
}

#if targetEnvironment(macCatalyst)
private struct MacSuggestion: ViewModifier {
    let id: String
    @Environment(\.macSearch) private var field

    func body(content: Content) -> some View {
        content
            .buttonStyle(Row(isPicked: field?.picked == id))
            .listRowInsets(.horizontal, 0)
            .accessibilityAddTraits(field?.picked == id ? .isSelected : [])
            .id(id)
    }

    /// Around the button, or in the list's margins, it would light up without answering.
    private struct Row: ButtonStyle {
        let isPicked: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.75 : 1)
                .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.sidebarRow)
                .padding(.horizontal, Space.s)
                .background {
                    if isPicked { RoundedRectangle(cornerRadius: Radius.small).fill(AppColor.tintSoft) }
                }
                .hoverFill()
        }
    }
}

/// A series has its own menu, the rest their whole text.
private struct MacSearchRowMenu: ViewModifier {
    let entry: RecentSearch
    let detail: String?
    let remove: (() -> Void)?

    func body(content: Content) -> some View {
        if entry.kind == .series, let series = entry.series {
            content.seriesMenu(series, title: [entry.text, detail]) {
                MacGoToSeries(series: series)
                removeItem
            }
        } else {
            content.contextMenu {
                FullTextSection(entry.text, detail)
                removeItem
            }
        }
    }

    @ViewBuilder private var removeItem: some View {
        if let remove { Button(role: .destructive, action: remove) { Label("Remove from Recent", panelImage: "trash") } }
    }
}
#endif

/// One recent entry or suggestion: an icon for its kind, the text, and a
/// detail on the right (a series' server, a person's series count).
private struct SearchRow: View {
    @Environment(AppModel.self) private var model
    let entry: RecentSearch
    var detail: String? = nil
    /// The Mac: a recent one's Remove, in its menu.
    var remove: (() -> Void)? = nil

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
        #if targetEnvironment(macCatalyst)
        .modifier(MacSearchRowMenu(entry: entry, detail: detail ?? serverName, remove: remove))
        #else
        .fullTextMenu(entry.text, detail ?? serverName)
        #endif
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
/// iPhone and the Mac keep a plain list's own margins.
private struct ListOnIPadColumn: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if Layout.usesIPadShell(sizeClass: sizeClass) {
            // A plain list's rows start 20 pt in: they, not the list, sit on
            // the column's edges, under the field's.
            content.padding(.horizontal, -20).iPadReadingFormColumn() // margin-ok: undoes the row inset
        } else {
            content
        }
    }
}
#endif

private extension Section where Parent == SearchHeader, Content: View, Footer == EmptyView {
    init(searchHeader title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { SearchHeader(title: title) })
    }
}

private extension View {
    /// The Mac: a row of the suggestions, for the pointer and the arrows.
    @ViewBuilder
    func macSuggestion(_ id: String) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacSuggestion(id: id))
        #else
        self
        #endif
    }

    /// The recent and suggestion lists'.
    func searchListStyle() -> some View {
        #if targetEnvironment(macCatalyst)
        // A plain list boxes its headers there, across the whole window.
        // Inset lists start 4 pt outside the page's margins.
        listStyle(.inset).safeAreaPadding(.horizontal, Space.xs)
            .environment(\.defaultMinListRowHeight, MacWindowMetrics.sidebarRow)
        #elseif os(iOS)
        listStyle(.plain).modifier(ListOnIPadColumn())
        #else
        listStyle(.grouped)
        #endif
    }
}
