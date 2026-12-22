import SwiftUI
import MangaCore

/// Search's Browse lists (plan step 3, John 2026-12-05): every genre, tag
/// and writer or artist on the profile's servers, the publication
/// statuses, publishers, formats, years and languages. A genre or tag opens its series
/// (`SeriesQuery.tag`), a person their search (`SeriesQuery.search`), a
/// status, publisher, format, year or language its series (`SeriesQuery.serverFilter`).
enum BrowsePage: String, Hashable, CaseIterable, Identifiable {
    case genres, tags, people, status, publishers, format, year, language

    var id: String { rawValue }

    var title: String {
        switch self {
        case .genres: return "Genres"
        case .tags: return "Tags"
        case .people: return "Authors and Artists"
        case .status: return "Status"
        case .publishers: return "Publishers"
        case .format: return "Format"
        case .year: return "Year"
        case .language: return "Language"
        }
    }

    /// The filter a server needs for this page; nil when every server
    /// can list it. A tile shows only when some server has it.
    var needs: LibraryFilterSupport? {
        switch self {
        case .genres, .tags, .people: return nil
        case .status: return .status
        case .publishers: return .publishers
        case .format: return .formats
        case .year: return .years
        case .language: return .languages
        }
    }

    /// The Browse tile's label: short enough for the narrowest tile.
    var tileTitle: String { self == .people ? "People" : title }

    var symbol: String {
        switch self {
        case .genres: return "square.grid.3x2"
        case .tags: return "tag"
        case .people: return "person.2"
        case .status: return "clock"
        case .publishers: return "newspaper"
        case .format: return "doc"
        case .year: return "calendar"
        case .language: return "globe"
        }
    }
}

extension AppModel {
    /// Genre and tag names on the profile's servers as Browse entries. A
    /// name a server's filter hides is never listed (`ContentLevel.hidden`);
    /// blurred ones are, and their series stay blurred on the page.
    func browseFacets() async -> [BrowseFacet] {
        let shown = servers
        let facets = await contentFacets(of: shown, keeping: .none)
        let filters = shown.map { contentFilter(for: $0.id) }
        let names = (facets.genres + facets.tags).filter { name in
            !filters.contains { $0.level(ofGenre: name) == .hidden || $0.level(ofTag: name) == .hidden }
        }
        return BrowseFacet.build(names)
    }

    /// Writers and artists on the profile's servers, one entry per name.
    func browsePeople() async -> [Person] {
        let clients = servers.map { client(for: $0) }
        let lists = await withTaskGroup(of: [Person].self) { group in
            for c in clients { group.addTask { (try? await c.people()) ?? [] } }
            var out: [[Person]] = []
            for await list in group { out.append(list) }
            return out
        }
        return Person.merged(lists)
    }

    /// Publishers on the profile's servers, each name once, A–Z.
    func browsePublishers() async -> [String] {
        let clients = servers.map { client(for: $0) }.filter { $0.libraryFilterSupport.contains(.publishers) }
        let names = await withTaskGroup(of: [String].self) { group in
            for c in clients { group.addTask { (try? await c.publishers()) ?? [] } }
            var out: [String] = []
            for await list in group { out += list }
            return out
        }
        return LibraryFilter.genreList(names)
    }

    /// The codes the profile's servers use for each language, by its name.
    func browseLanguages() async -> [String: Set<String>] {
        let clients = servers.map { client(for: $0) }.filter { $0.libraryFilterSupport.contains(.languages) }
        let codes = await withTaskGroup(of: [String].self) { group in
            for c in clients { group.addTask { (try? await c.languages()) ?? [] } }
            var out: [String] = []
            for await list in group { out += list }
            return out
        }
        // "ja" and "ja-JP" are one row; Chinese and Portuguese keep their region.
        return Dictionary(grouping: codes.filter { !$0.isEmpty }) { code in
            let language = Locale(identifier: code).language.languageCode?.identifier ?? code
            let shown = ["zh", "pt"].contains(language) ? code : language
            return Locale.current.localizedString(forIdentifier: shown) ?? shown
        }.mapValues(Set.init)
    }

    /// The Browse tiles the profile's servers can fill.
    var browsePages: [BrowsePage] {
        let support = servers.reduce(into: LibraryFilterSupport()) { $0.formUnion(client(for: $1).libraryFilterSupport) }
        return BrowsePage.allCases.filter { $0.needs.map(support.contains) ?? true }
    }
}

extension ContentFormat {
    /// Browse > Format's name for it.
    var browseTitle: String {
        switch self {
        case .images: return "Comics and Manga"
        case .epub: return "EPUB"
        case .pdf: return "PDF"
        case .text: return "Text"
        }
    }
}

/// The Browse tiles under the search field. Buttons, not links: on Apple
/// TV the page sits in `TVSearchField`'s own hosting controller, where a
/// link can't reach the NavigationStack.
struct BrowseTiles: View {
    @Environment(AppModel.self) private var model
    let open: (BrowsePage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.s)) {
            SettingsHeader("Browse")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: platformValue(tv: 360, touch: 150)),
                                         spacing: platformValue(tv: 40, touch: Space.m))],
                      alignment: .leading, spacing: platformValue(tv: 40, touch: Space.m)) {
                ForEach(model.browsePages) { page in
                    Button { open(page) } label: {
                        Label(page.tileTitle, panelImage: page.symbol)
                            .lineLimit(1) // full-text: fixed label
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, platformValue(tv: Space.s, touch: Space.xs))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("browse.tile.\(page.rawValue)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browse.tiles")
    }
}

/// One Browse list: genres as tiles (genres, then demographics), tags and
/// people as an A–Z list.
struct BrowseListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSeriesQuery) private var openQuery
    let page: BrowsePage

    @State private var facets: [BrowseFacet]?
    @State private var people: [Person]?
    @State private var publishers: [String]?
    @State private var languages: [String: Set<String>]?

    var body: some View {
        content
            .browseBar(page.title, titled: true)
            .accessibilityIdentifier("browse.\(page.rawValue)")
            .task(id: "\(model.contentKey)|\(page.rawValue)") { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .genres:
            if let facets {
                genreGrid(facets.filter { $0.kind != .tag })
            } else {
                loading
            }
        case .tags:
            if let facets {
                letterList(facets.filter { $0.kind == .tag }.map { BrowseRow(id: $0.id, name: $0.name, detail: nil) }) { name in
                    openQuery?(.tag(name))
                }
            } else {
                loading
            }
        case .format:
            tilePage {
                tileGrid([ContentFormat.images, .epub, .pdf]) { format in
                    tile(format.browseTitle, id: "browse.format.\(format.rawValue)") { openQuery?(.format(format)) }
                }
            }
        case .year:
            tilePage {
                // This decade and the last by year, then whole decades.
                let now = Calendar(identifier: .gregorian).component(.year, from: Date())
                let recent = now / 10 * 10 - 10
                yearTiles((recent...now).reversed().map { $0...$0 })
                yearTiles(stride(from: recent - 10, through: 1970, by: -10).map { $0...($0 + 9) } + [1...1969])
            }
        case .language:
            if let languages {
                letterList(languages.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                    .map { BrowseRow(id: $0, name: $0, detail: nil) }) { name in
                    openQuery?(.language(name, codes: languages[name] ?? []))
                }
            } else {
                loading
            }
        case .publishers:
            if let publishers {
                letterList(publishers.map { BrowseRow(id: $0, name: $0, detail: nil) }) { name in
                    openQuery?(.publisher(name))
                }
            } else {
                loading
            }
        case .status:
            tilePage {
                tileGrid(PublicationStatus.allCases) { status in
                    tile(status.title, id: "browse.status.\(status.title)") { openQuery?(.status(status)) }
                }
            }
        case .people:
            if let people {
                letterList(people.map { BrowseRow(id: $0.id, name: $0.name, detail: Self.roleLine($0.roles)) }) { name in
                    openQuery?(.search(name))
                }
            } else {
                loading
            }
        }
    }

    private func yearTiles(_ years: [ClosedRange<Int>]) -> some View {
        tileGrid(years) { range in
            let title = SeriesQuery.years(range).title
            tile(title, id: "browse.year.\(title)") { openQuery?(.years(range)) }
        }
    }

    private var loading: some View {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            .emptyStateFocus()
    }

    private func empty(_ message: String) -> some View {
        BrowseMessage(title: "Nothing to browse", message: message, systemImage: page.symbol)
            .emptyStateFocus()
    }

    @ViewBuilder
    private func genreGrid(_ all: [BrowseFacet]) -> some View {
        if all.isEmpty {
            empty("Your servers list no genres.")
        } else {
            tilePage {
                // The page title already says Genres.
                genreSection(nil, all.filter { $0.kind == .genre })
                genreSection("Demographics", all.filter { $0.kind == .demographic })
            }
        }
    }

    @ViewBuilder
    private func genreSection(_ title: String?, _ items: [BrowseFacet]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.s)) {
                if let title { SettingsHeader(title) }
                tileGrid(items) { facet in
                    tile(facet.name, id: "browse.genre.\(facet.name)") { openQuery?(.tag(facet.name)) }
                }
            }
        }
    }

    /// The tile pages' scrolling shell.
    private func tilePage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                #if os(tvOS)
                Text(page.title).font(AppFont.ui(.title3, weight: .bold))
                #endif
                content()
            }
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            .backScrollsToTop()
        }
        .screenMargins()
    }

    private func tileGrid<Item: Hashable, Tile: View>(_ items: [Item],
                                                          @ViewBuilder tile: @escaping (Item) -> Tile) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: platformValue(tv: 300, touch: 140)),
                                     spacing: platformValue(tv: 40, touch: Space.m))],
                  alignment: .leading, spacing: platformValue(tv: 40, touch: Space.m)) {
            ForEach(items, id: \.self, content: tile)
        }
    }

    private func tile(_ name: String, id: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            Text(name)
                .fullTextWraps(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, platformValue(tv: Space.s, touch: Space.xs))
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(id)
    }

    /// Names under their first letter, in the Library's A–Z groups.
    @ViewBuilder
    private func letterList(_ rows: [BrowseRow],
                            open: @escaping (String) -> Void) -> some View {
        if rows.isEmpty {
            empty(page == .tags ? "Your servers list no tags."
                  : page == .publishers ? "Your servers name no publishers."
                  : page == .language ? "Your servers name no languages." : "Your servers name no writers or artists.")
        } else {
            let letters = Dictionary(grouping: rows) { AlphabetIndex.letter(for: $0.name) }
            List {
                ForEach(AlphabetIndex.letters(present: Set(letters.keys)), id: \.self) { letter in
                    let group = letters[letter] ?? []
                    Section(settingsHeader: letter) {
                        ForEach(group) { row in
                            Button { open(row.name) } label: {
                                HStack(spacing: Space.m) {
                                    Text(row.name).fullTextOnFocus(1)
                                    Spacer(minLength: Space.m)
                                    if let detail = row.detail {
                                        Text(detail)
                                            .font(TextStyle.detail)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1) // full-text: fixed label
                                    }
                                }
                                .fullTextMenu(row.name)
                                #if os(iOS)
                                .foregroundStyle(Color(uiColor: .label))
                                #endif
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("browse.row.\(row.name)")
                            #if os(iOS)
                            .pageListRow(first: row.id == group.first?.id, last: row.id == group.last?.id)
                            #endif
                        }
                    }
                    #if os(iOS)
                    .pageListSection()
                    #endif
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            #else
            .listStyle(.grouped)
            #endif
        }
    }

    static func roleLine(_ roles: Set<Person.Role>) -> String {
        switch (roles.contains(.writer), roles.contains(.artist)) {
        case (true, true): return "Writer, Artist"
        case (true, false): return "Writer"
        default: return "Artist"
        }
    }

    private func load() async {
        switch page {
        case .genres, .tags:
            let found = await model.browseFacets()
            guard !Task.isCancelled else { return }
            facets = found
        case .people:
            let found = await model.browsePeople()
            guard !Task.isCancelled else { return }
            people = found
        case .publishers:
            let found = await model.browsePublishers()
            guard !Task.isCancelled else { return }
            publishers = found
        case .language:
            let found = await model.browseLanguages()
            guard !Task.isCancelled else { return }
            languages = found
        case .status, .format, .year:
            break
        }
    }
}

/// A tag or a person in an A–Z list.
private struct BrowseRow: Identifiable {
    let id: String
    let name: String
    let detail: String?
}

/// Sort and filter for a genre, tag, year or language page: two icons in the bar on iPhone
/// and iPad, a row above the series on Apple TV. One order and one status
/// and read filter for every server. They start from Library Defaults (the
/// global default, Settings > Library Defaults) and change for this page
/// only; Reset goes back to the defaults.
struct FacetOptionsBar: View {
    @Binding var sort: LibrarySort
    @Binding var filter: LibraryFilter
    let defaults: (sort: LibrarySort, filter: LibraryFilter)
    /// Other genres the page's series must also carry, or must not (D8).
    @Binding var also: Set<String>
    @Binding var without: Set<String>
    /// The genres offered for Also Has and Without.
    let genres: [String]
    /// Nil where a Smart List has no such rule (years, languages).
    let saveAsSmartList: (() -> Void)?
    @Environment(\.featureAccess) private var featureAccess

    var body: some View {
        #if os(tvOS)
        HStack(spacing: Space.m) {
            sortMenu
            SortOrderButton(title: sort.directionLabel ?? "", ascending: sort.ascending,
                            identifier: "facet.sort.direction") { sort = sort.reversed }
            filterMenu
            if isChanged { resetButton }
            Spacer(minLength: 0)
        }
        .font(AppFont.ui(.callout))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("facet.options")
        #else
        sortMenu
        filterMenu
        #endif
    }

    private var sortMenu: some View {
        Menu {
            SortMenuItems(fields: LibrarySort.browseFields, title: \.title, selected: sort.field,
                          order: sort.directionLabel, ascending: sort.ascending, identifier: "facet.sort",
                          pick: { sort = sort.selecting($0) }, flip: { sort = sort.reversed })
        } label: {
            Label("Sort: \(sort.title)", panelImage: "arrow.up.arrow.down")
                .lineLimit(1) // full-text: the same words are in the menu
        }
        .help("Sort")
        .accessibilityIdentifier("facet.sort")
        .accessibilityValue(sort.rawValue)
    }

    private var filterMenu: some View {
        Menu {
            Picker("Status", selection: statusBinding) {
                Text("Any Status").tag(PublicationStatus?.none)
                ForEach(PublicationStatus.allCases) { Text($0.title).tag(PublicationStatus?.some($0)) }
            }
            Picker("Read", selection: $filter.readProgress) {
                ForEach(ReadProgressFilter.allCases) { Text($0 == .any ? "Read or Not" : $0.title).tag($0) }
            }
            if !genres.isEmpty {
                genreMenu("Also Has", $also, other: $without)
                genreMenu("Without", $without, other: $also)
            }
            if let saveAsSmartList, featureAccess.isUnlocked(.smartLists) {
                Button { saveAsSmartList() } label: { Label("Save as Smart List", panelImage: "line.3.horizontal.decrease.circle") }
                    .accessibilityIdentifier("facet.saveSmartList")
            }
            #if os(iOS)
            if isChanged { resetButton }
            #endif
        } label: {
            Label(filterLabel, panelImage: filterLabel == "Filter" ? "line.3.horizontal.decrease"
                                                                   : "line.3.horizontal.decrease.circle.fill")
                .lineLimit(1) // full-text: the same words are in the menu
        }
        .help("Filter")
        .accessibilityIdentifier("facet.filter")
        .accessibilityValue(filter.key)
    }

    private var isChanged: Bool {
        sort != defaults.sort || filter != defaults.filter || !also.isEmpty || !without.isEmpty
    }

    /// Back to Library Defaults' order and filter.
    private var resetButton: some View {
        Button {
            sort = defaults.sort
            filter = defaults.filter
            also = []
            without = []
        } label: {
            Label("Reset", panelImage: "arrow.counterclockwise")
                .lineLimit(1) // full-text: fixed label
        }
        .accessibilityIdentifier("facet.reset")
    }

    private var filterLabel: String {
        var parts = filter.isEmpty ? [] : [filter.summary]
        if !also.isEmpty { parts.append("+ " + also.sorted().joined(separator: ", ")) }
        if !without.isEmpty { parts.append("− " + without.sorted().joined(separator: ", ")) }
        return parts.isEmpty ? "Filter" : parts.joined(separator: ", ")
    }

    /// A submenu of genres to tick; ticking one here unticks it in `other`.
    private func genreMenu(_ title: String, _ picked: Binding<Set<String>>, other: Binding<Set<String>>) -> some View {
        Menu(picked.wrappedValue.isEmpty ? title : "\(title) (\(picked.wrappedValue.count))") {
            ForEach(genres, id: \.self) { name in
                Toggle(name, isOn: Binding(get: { picked.wrappedValue.contains(name) }, set: { on in
                    if on {
                        picked.wrappedValue.insert(name)
                        other.wrappedValue.remove(name)
                    } else {
                        picked.wrappedValue.remove(name)
                    }
                }))
            }
        }
        .accessibilityIdentifier("facet.\(title == "Without" ? "without" : "also")")
    }

    /// One status at a time: a page is narrowed, not built up.
    private var statusBinding: Binding<PublicationStatus?> {
        Binding(get: { filter.statuses.first },
                set: { filter.statuses = $0.map { [$0] } ?? [] })
    }
}
