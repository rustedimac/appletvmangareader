#if os(tvOS)
import SwiftUI
import MangaCore

/// tvOS "Sort & View" for one library or category: a drawer on the right
/// over the library, so the grid on the left changes live while the user
/// adjusts it, like the iPhone's slide-up sheet (John, 2026-11-29). Three
/// tabs: Filter, Sort and Display. Every setting is a value row whose
/// choices slide in on the choices panel.
///
/// Which settings are this library's own and which come from Library
/// Defaults is said once, at the top, with Reset to Default beside it,
/// never as a "Default" row among the filters (John, 2026-11-29: it looked
/// like one of the filters). Each list of choices still offers
/// "Default (…)" first, the way to go back for that one setting.
struct LibraryOptionsDrawer: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let category: MangaCategory
    /// Closes the drawer; the library puts focus back on Sort & View.
    let close: () -> Void

    @State private var tab: LibraryOptionsTab = .filter
    @State private var picker: LibraryOptionsPicker?
    @State private var genres: [String]?
    @State private var genreError: String?
    @FocusState private var focus: String?

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            panel
                .frame(width: LibraryOptionsDrawerMetrics.width)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(.thickMaterial)
                .choicePanel(isPresented: picker != nil) {
                    if let picker { choiceList(picker) }
                }
        }
        .ignoresSafeArea()
        .tvFocusSection()
        .defaultFocus($focus, tabKey(tab))
        .onAppear { setFocus(tabKey(tab)) }
        // Menu closes an open list of choices first, then the drawer.
        .onRemoteExit { back() }
        .onChange(of: picker) { old, new in
            guard new == nil, let old else { return }
            setFocus(rowKey(old))
        }
        .onChange(of: tab) { _, _ in picker = nil }
        .task(id: "\(model.contentKey(for: server))|\(category.id)") { await loadGenres() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("libraryOptions")
    }

    // MARK: State

    private var options: LibraryOptions { model.libraryOptions(server, category) }
    private var defaults: LibraryDefaults { model.libraryDefaults }
    private var support: LibraryFilterSupport { model.client(for: server).libraryFilterSupport }
    /// The filter the grid uses: this library's own, or the default.
    private var filter: LibraryFilter { (options.filter ?? defaults.filter).limited(to: support) }

    private func set<V>(_ keyPath: WritableKeyPath<LibraryOptions, V>, _ value: V) {
        var own = options
        own[keyPath: keyPath] = value
        model.setLibraryOptions(own, server, category)
    }

    private func changeFilter(_ change: (inout LibraryFilter) -> Void) {
        var next = options.filter ?? defaults.filter
        change(&next)
        set(\.filter, next)
    }

    private func back() {
        if picker != nil { picker = nil } else { close() }
    }

    /// Focus changes made in the same pass a view appears are dropped on
    /// tvOS, so set it on the next turn of the run loop.
    private func setFocus(_ key: String) {
        DispatchQueue.main.async { focus = key }
    }

    private func tabKey(_ tab: LibraryOptionsTab) -> String { "tab.\(tab.rawValue)" }
    private func rowKey(_ picker: LibraryOptionsPicker) -> String { "row.\(picker.rawValue)" }

    // MARK: Layout

    /// Header, scope, tabs and the open pane scroll together, like the
    /// reader menu; the padding leaves room for focused rows to grow.
    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                SectionTabBar(tabs: LibraryOptionsTab.allCases, selection: $tab, title: \.title,
                              identifier: { "libraryOptions.tab.\($0.rawValue)" },
                              focus: $focus, focusKey: tabKey,
                              trackIdentifier: "libraryOptions.tabs")
                VStack(alignment: .leading, spacing: Space.s) {
                    switch tab {
                    case .filter: filterPane
                    case .sort: sortPane
                    case .display: displayPane
                    }
                }
                .tvFocusSection()
            }
            .padding(.leading, Space.xl)
            .padding(.trailing, Layout.safeSide)
            .padding(.vertical, Layout.safeTop)
        }
    }

    /// Title, whose settings these are, Reset to Default and Library
    /// Defaults.
    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Sort & View")
                .font(AppFont.ui(.title3, weight: .bold))
                .lineLimit(1) // full-text: fixed label
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("libraryOptions.title")
            Text(options.isEmpty
                 ? "\(category.name) uses your Library Defaults."
                 : "\(category.name) has its own settings. Reset to Default uses your Library Defaults again.")
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("libraryOptions.scope")
            HStack(spacing: Space.l) {
                Button {
                    model.setLibraryOptions(LibraryOptions(), server, category)
                } label: {
                    Label("Reset to Default", panelImage: "arrow.counterclockwise")
                        .lineLimit(1) // full-text: fixed label
                }
                .disabled(options.isEmpty)
                .accessibilityIdentifier("libraryOptions.reset")
                NavigationLink {
                    LibraryDefaultsView()
                } label: {
                    Label("Library Defaults", panelImage: "square.grid.3x3")
                        .lineLimit(1) // full-text: fixed label
                }
                .accessibilityIdentifier("libraryOptions.defaults")
            }
            .padding(.top, Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
    }

    // MARK: Panes

    @ViewBuilder
    private var filterPane: some View {
        if support.isEmpty {
            PanelFootnote("\(server.kind.displayName) doesn't send the details filters need, such as status or genre.")
        } else {
            // Where the filters come from, said once, apart from them.
            HStack(spacing: Space.m) {
                Text(options.filter == nil
                     ? "Filters: Library Defaults (\(defaults.filter.limited(to: support).summary))"
                     : "Filters: this library's own")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true) // full-text: wraps
                    // In line with the row titles below; the button's
                    // trailing edge lines up with the rows' (John, 2026-11-29).
                    .padding(.leading, RowMetrics.textLeading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("libraryOptions.filter.scope")
                Button("Use Defaults") { set(\.filter, nil) }
                    .lineLimit(1) // full-text: fixed label
                    .disabled(options.filter == nil)
                    .accessibilityIdentifier("libraryOptions.filter.default")
            }
            if support.contains(.status) {
                row(.status, title: "Status", value: statusValue)
            }
            if support.contains(.readProgress) {
                row(.readProgress, title: "Read Progress", value: filter.readProgress.title)
            }
            if support.contains(.genres) {
                row(.genres, title: "Genres",
                    value: filter.genres.isEmpty ? "Any" : LibraryFilter.genreList(filter.genres).joined(separator: ", "))
            }
            PanelFootnote("Series must match every filter that's set. Changing one gives \(category.name) its own filters.")
        }
    }

    @ViewBuilder
    private var sortPane: some View {
        let sort = options.sort ?? defaults.sort
        row(.sort, title: "Sort By", value: options.sort?.title ?? "Default (\(defaults.sort.title))")
        if let order = sort.directionLabel {
            PanelValueRow(title: "Order", value: order, kind: .toggle) { set(\.sort, sort.reversed) }
                .focused($focus, equals: "row.sortOrder")
                .accessibilityIdentifier("libraryOptions.sort.direction")
        }
        row(.gridOrder, title: "Shelf Direction", value: options.gridOrder?.title ?? "Default (\(defaults.gridOrder.title))")
        PanelFootnote("Right to left puts the first series at the top right, the way manga shelves read.")
    }

    @ViewBuilder
    private var displayPane: some View {
        row(.density, title: "Layout", value: options.display?.title ?? "Default (\(model.gridDensity.title))")
        PanelValueRow(title: "Show Percentage Read", isOn: model.browsePreferences.showsProgressPercent) {
            model.updateBrowse { $0.showsProgressPercent.toggle() }
        }
        .focused($focus, equals: "row.showsPercent")
        .accessibilityIdentifier("libraryOptions.showsPercent")
        PanelValueRow(title: "Show Author", isOn: model.browsePreferences.showsAuthor) {
            model.updateBrowse { $0.showsAuthor.toggle() }
        }
        .focused($focus, equals: "row.showsAuthor")
        .accessibilityIdentifier("libraryOptions.showsAuthor")
        PanelFootnote("Show Percentage Read puts \"40%\" in the bottom right corner of a poster you've started, and \"(40%)\" after the chapters read on series pages. Show Author puts the author under the title. Both apply to every library.")
        row(.readingStyle, title: "Reading Direction", value: options.readingStyle?.title ?? "My Default")
        PanelFootnote("Series in \(category.name) open this way, unless you change a series' settings in the reader.")
    }

    private var statusValue: String {
        filter.statuses.isEmpty
            ? "Any"
            : PublicationStatus.allCases.filter(filter.statuses.contains).map(\.title).joined(separator: ", ")
    }

    private func row(_ picker: LibraryOptionsPicker, title: String, value: String) -> some View {
        PanelValueRow(title: title, value: value) { self.picker = picker }
            .focused($focus, equals: rowKey(picker))
            .accessibilityIdentifier(picker.identifier)
    }

    // MARK: Choices

    @ViewBuilder
    private func choiceList(_ picker: LibraryOptionsPicker) -> some View {
        let prefix = picker.identifier
        let key = rowKey(picker)
        switch picker {
        case .sort:
            single(picker, "Sort By",
                   [PanelChoice(id: "default", title: "Default (\(defaults.sort.summary))")]
                       + LibrarySort.fields.map { PanelChoice(id: $0.rawValue, title: $0.title) },
                   selected: options.sort?.field.rawValue ?? "default") { raw in
                set(\.sort, LibrarySort(rawValue: raw).map { (options.sort ?? defaults.sort).selecting($0) })
            }
        case .gridOrder:
            single(picker, "Shelf Direction",
                   [PanelChoice(id: "default", title: "Default (\(defaults.gridOrder.title))")]
                       + GridOrder.allCases.map { PanelChoice(id: $0.rawValue, title: $0.title) },
                   selected: options.gridOrder?.rawValue ?? "default") { set(\.gridOrder, GridOrder(rawValue: $0)) }
        case .readingStyle:
            single(picker, "Reading Direction",
                   [PanelChoice(id: "default", title: "My Default")]
                       + LibraryReadingStyle.allCases.map { PanelChoice(id: $0.rawValue, title: $0.title) },
                   selected: options.readingStyle?.rawValue ?? "default") { set(\.readingStyle, LibraryReadingStyle(rawValue: $0)) }
        case .density:
            // This library's own layout, like the other rows here; the
            // default is the Poster Size in Library Defaults.
            single(picker, "Layout",
                   [PanelChoice(id: "default", title: "Default (\(model.gridDensity.title))")]
                       + GridDensity.allCases.map { PanelChoice(id: $0.rawValue, title: $0.title) },
                   selected: options.display?.rawValue ?? "default") {
                set(\.display, GridDensity(rawValue: $0))
            }
        case .readProgress:
            single(picker, "Read Progress", ReadProgressFilter.allCases.map { PanelChoice(id: $0.rawValue, title: $0.title) },
                   selected: filter.readProgress.rawValue,
                   footnote: "Not Finished shows series with chapters left to read, started or not.") { raw in
                if let read = ReadProgressFilter(rawValue: raw) { changeFilter { $0.readProgress = read } }
            }
        case .status:
            PanelMultiChoiceList(
                title: "Status",
                anyTitle: "Any Status",
                choices: PublicationStatus.allCases.map { PanelChoice(id: $0.rawValue, title: $0.title) },
                isOn: { raw in filter.statuses.contains { $0.rawValue == raw } },
                identifierPrefix: prefix, focusPrefix: key, focus: $focus,
                footnote: filter.statuses.isEmpty
                    ? "Showing every status. Pick one or more to show only those."
                    : "Series without a status are hidden.",
                clear: { changeFilter { $0.statuses = [] } },
                toggle: { raw in
                    guard let status = PublicationStatus(rawValue: raw) else { return }
                    changeFilter { f in
                        if f.statuses.contains(status) { f.statuses.remove(status) } else { f.statuses.insert(status) }
                    }
                })
        case .genres:
            if let genreError {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Couldn't load genres").font(AppFont.ui(.headline))
                    PanelFootnote(genreError)
                    Button("Try Again") { Task { await loadGenres() } }
                        .focused($focus, equals: "\(key).any")
                        .accessibilityIdentifier("genreFilter.retry")
                }
            } else if let genres {
                // Picked genres the server no longer lists stay visible so
                // they can be cleared.
                let listed = Set(genres.map(LibraryFilter.fold))
                let stale = LibraryFilter.genreList(filter.genres.filter { !listed.contains(LibraryFilter.fold($0)) })
                PanelMultiChoiceList(
                    title: "Genres",
                    anyTitle: "Any Genre",
                    choices: (stale + genres).map { PanelChoice(id: $0, title: $0) },
                    isOn: { name in filter.genres.contains { LibraryFilter.fold($0) == LibraryFilter.fold(name) } },
                    identifierPrefix: "genreFilter", focusPrefix: key, focus: $focus,
                    footnote: genres.isEmpty ? "\(category.name) has no genres yet." : "Series in any picked genre are shown.",
                    clear: { changeFilter { $0.genres = [] } },
                    toggle: { name in
                        let folded = LibraryFilter.fold(name)
                        changeFilter { f in
                            if f.genres.contains(where: { LibraryFilter.fold($0) == folded }) {
                                f.genres = f.genres.filter { LibraryFilter.fold($0) != folded }
                            } else {
                                f.genres.insert(name)
                            }
                        }
                    })
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
    }

    /// One-of-many choices: picking applies it and closes the list.
    private func single(_ picker: LibraryOptionsPicker, _ title: String, _ choices: [PanelChoice], selected: String,
                        footnote: String? = nil, pick: @escaping (String) -> Void) -> some View {
        PanelChoiceList(title: title, choices: choices, selected: selected,
                        identifierPrefix: picker.identifier, focusPrefix: rowKey(picker),
                        focus: $focus, footnote: footnote) { key in
            pick(key)
            self.picker = nil
        }
    }

    private func loadGenres() async {
        guard support.contains(.genres) else { return }
        do {
            genres = try await model.client(for: server).filterGenres(in: category)
            genreError = nil
        } catch {
            genreError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

enum LibraryOptionsTab: String, CaseIterable, Identifiable, Hashable {
    case filter, sort, display
    var id: String { rawValue }
    var title: String {
        switch self {
        case .filter: return "Filter"
        case .sort: return "Sort"
        case .display: return "Display"
        }
    }
}

/// A row's list of choices, open over the drawer.
enum LibraryOptionsPicker: String, Hashable {
    case status, readProgress, genres, sort, gridOrder, density, readingStyle

    /// The row's identifier; its choices are `<identifier>.<choice>`.
    var identifier: String {
        switch self {
        case .status: return "libraryFilter.status"
        case .readProgress: return "libraryFilter.read"
        case .genres: return "libraryFilter.genres"
        case .sort: return "libraryOptions.sort"
        case .gridOrder: return "libraryOptions.gridOrder"
        case .density: return "libraryOptions.density"
        case .readingStyle: return "libraryOptions.style"
        }
    }
}

enum LibraryOptionsDrawerMetrics {
    /// Like the reader menu drawer: the 720 pt choices panel reads as a
    /// layer on top, and about half the grid stays in view beside it.
    static let width: CGFloat = 900
}

/// Any-of-many choices on the choices panel (filters): each row has a
/// circle that fills with a check when it's on, so a list of filters
/// never reads as one-of-many. Clicking a row flips it and keeps the list
/// open; "Any …" first clears them all. Menu closes the list.
struct PanelMultiChoiceList: View {
    let title: String
    let anyTitle: String
    let choices: [PanelChoice]
    let isOn: (String) -> Bool
    let identifierPrefix: String
    let focusPrefix: String
    var focus: FocusState<String?>.Binding
    var footnote: String? = nil
    let clear: () -> Void
    let toggle: (String) -> Void

    var body: some View {
        let noneOn = !choices.contains { isOn($0.id) }
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title)
                .font(AppFont.ui(.headline))
                .lineLimit(1) // full-text: fixed label
                .padding(.bottom, Space.xs)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("\(identifierPrefix).title")
            item(id: "any", title: anyTitle, on: noneOn, action: clear)
            ForEach(choices) { choice in
                item(id: choice.id, title: choice.title, on: isOn(choice.id)) { toggle(choice.id) }
            }
            Text(footnote ?? "Press Menu when you're done.")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.xs)
        }
        .tvFocusSection()
        .defaultFocus(focus, "\(focusPrefix).any")
        .onAppear {
            let key = "\(focusPrefix).\(choices.first { isOn($0.id) }?.id ?? "any")"
            DispatchQueue.main.async { focus.wrappedValue = key }
        }
    }

    private func item(id: String, title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                Image(panelName: on ? "checkmark.circle.fill" : "circle") // option-chip-ok: full-width checklist row of any-of-many filters
                    .font(AppFont.ui(.body, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .fullTextOnFocus(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, RowMetrics.textInset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focused(focus, equals: "\(focusPrefix).\(id)")
        .accessibilityLabel(title)
        .accessibilityValue(on ? "selected" : "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("\(identifierPrefix).\(id)")
    }
}
#endif
