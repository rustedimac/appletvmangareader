import SwiftUI
import MangaCore

/// Filter & Display for one library or category on iPhone and iPad: a sheet
/// from the library's bar that opens at half height, so the grid above
/// stays visible and changes live as options change (no Save button). A
/// tap outside the sheet closes it (`slideUpSheet()`).
/// Two tabs: Filter and Display. Sort has its own icon in the bar
/// (`SortControl`). Under each tab's options, a line
/// says whether the library uses Library Defaults for them or its own,
/// with Reset to Default when it has its own. tvOS has `LibraryOptionsDrawer`.
struct LibraryOptionsSheet: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let category: MangaCategory
    /// The library's window is regular width (an iPad, not a narrow Split
    /// View): the sheet opens at a set height and the tabs
    /// are larger. iPhones keep the half-height sheet.
    var isRegularWidth = false

    enum Tab: String, CaseIterable, Identifiable {
        case filter = "Filter"
        case display = "Display"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .filter
    /// The library's genres; empty until the server lists them.
    @State private var genres: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                switch tab {
                case .filter: filterTab
                case .display: displayTab
                }
                defaultsSection(scope)
            }
            // The tab's first options start just under the tabs; the
            // Form's own top margin left a gap as tall as a row there.
            .contentMargins(.top, Space.s, for: .scrollContent) // margin-ok: top only, under the sheet's own header
            .formRowTrailingLine()
            // The tabs are the sheet's title, in a header of our own, not
            // the navigation bar: as the bar's principal item the picker sat
            // at the very top of the sheet, over the grabber (John,
            // 2026-11-29). The header leaves the grabber its room; rows
            // fade out under it (`headerBar`) instead of a hard cut.
            .modifier(SheetHeaderBar { header })
            .navigationTitle(category.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
        }
        // Half height, so the grid behind stays in view and changes live;
        // a tap on it (or anywhere outside the sheet) closes the sheet
        // (John, 2026-11-30), it doesn't open a series.
        .slideUpSheet(isRegularWidth ? [LibraryOptionsSheetMetrics.regularDetent] : [.medium, .large])
        // Solid: the half-height sheet's default glass let the grid show
        // through the rows and made them hard to read.
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
        .accessibilityIdentifier("libraryOptions.sheet")
        .task {
            let client = model.client(for: server)
            guard client.libraryFilterSupport.contains(.genres) else { return }
            genres = (try? await client.filterGenres(in: category)) ?? []
        }
    }

    /// The tabs, centered. No Done button (John, 2026-12-01): drag the
    /// sheet down, tap outside it, or press Escape to close it.
    private var header: some View {
        Picker("\(category.name) options", selection: $tab) {
            ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        // iPad: taller tabs (31 pt read small on a 13-inch screen).
        .controlSize(isRegularWidth ? .large : .regular)
        .frame(maxWidth: LibraryOptionsSheetMetrics.tabsMaxWidth)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("libraryOptions.tabs")
        // The row keeps the 44 pt height it had with Done beside the tabs,
        // so the tabs stay as far under the grabber as before.
        .frame(minHeight: Size.minTarget)
        .padding(.horizontal, Space.l)
        .padding(.top, SheetMetrics.headerTop)
        .padding(.bottom, Space.s)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("libraryOptions.header")
    }

    private var options: LibraryOptions { model.libraryOptions(server, category) }
    private var defaults: LibraryDefaults { model.libraryDefaults }

    // MARK: Filter

    @ViewBuilder
    private var filterTab: some View {
        let support = model.client(for: server).libraryFilterSupport
        let filter = (options.filter ?? defaults.filter).limited(to: support)
        if support.isEmpty {
            Section {
                Text("\(server.kind.displayName) doesn't send the details filters need, such as status or genre.")
                    .foregroundStyle(.secondary)
            }
        }
        LibraryFilterSections(filter: filter, support: support, change: changeFilter)
        if support.contains(.genres) {
            let shown = genreChips(filter)
            Section {
                if !shown.isEmpty {
                    FilterChips(choices: [FilterChoice(title: "Any", isOn: filter.genres.isEmpty,
                                                       identifier: "libraryFilter.genre.any") {
                        changeFilter { $0.genres = [] }
                    }] + shown.map { genre in
                        FilterChoice(title: genre, isOn: filter.includes(genre: genre),
                                     identifier: "libraryFilter.genre.\(genre)") {
                            changeFilter { $0.toggle(genre: genre) }
                        }
                    })
                }
                if genres.isEmpty || genres.count > Self.genreLimit {
                    // A plain link: as a card under the chips its top
                    // corners were square.
                    NavigationLink { GenreFilterView(server: server, category: category) } label: {
                        Text("All Genres")
                            .font(AppFont.ui(.footnote, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .navigationLinkIndicatorVisibility(.hidden)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("libraryFilter.genres")
                }
            } header: {
                SettingsHeader("Genres")
            }
        }
    }

    /// How many genres are chips; more are on the All Genres page.
    private static let genreLimit = 12

    /// The library's genres as chips, known genres before a server's tags,
    /// then any others picked on the All Genres page.
    private func genreChips(_ filter: LibraryFilter) -> [String] {
        let first = Array(GenreVocabulary.chipOrder(genres).prefix(Self.genreLimit))
        let folded = Set(first.map(LibraryFilter.fold))
        return first + LibraryFilter.genreList(filter.genres.filter { !folded.contains(LibraryFilter.fold($0)) })
    }

    private func changeFilter(_ change: (inout LibraryFilter) -> Void) {
        model.updateLibraryOptions(server, category) { options in
            var filter = options.filter ?? model.libraryDefaults.filter
            change(&filter)
            options.filter = filter
        }
    }

    // MARK: Display

    @ViewBuilder
    private var displayTab: some View {
        Section {
            Picker("Layout", selection: Binding(
                // The Mac has As a Table instead of List.
                get: {
                    let display = model.libraryDisplay(server, category)
                    return Platform.isMac && display.isList ? .standard : display
                },
                set: { value in model.updateLibraryOptions(server, category) { $0.display = value } })) {
                ForEach(GridDensity.allCases.filter { !Platform.isMac || !$0.isList }) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .settingsSegmentedRow()
            .accessibilityIdentifier("libraryOptions.layout")
            MenuValueRow(title: "Shelf Direction",
                         choices: GridOrder.allCases.map { MenuChoice(id: $0, title: $0.title) },
                         selected: options.gridOrder ?? defaults.gridOrder,
                         pick: { value in model.updateLibraryOptions(server, category) { $0.gridOrder = value } },
                         identifier: "libraryOptions.gridOrder", formRow: true)
            MenuValueRow(title: "Reading Direction",
                         choices: [MenuChoice<LibraryReadingStyle?>(id: nil, title: "My Default")]
                             + LibraryReadingStyle.allCases.map { MenuChoice(id: $0, title: $0.title) },
                         selected: options.readingStyle,
                         pick: { value in model.updateLibraryOptions(server, category) { $0.readingStyle = value } },
                         identifier: "libraryOptions.readingStyle", formRow: true)
        } header: {
            SettingsHeader("This Library")
        } footer: {
            Text("Series in \(category.name) open in this reading direction unless a series has its own settings.")
                .font(TextStyle.fineDetail)
        }
        Section {
            Toggle("Show Percentage Read", isOn: Binding(
                get: { model.browsePreferences.showsProgressPercent },
                set: { on in model.updateBrowse { $0.showsProgressPercent = on } }))
                .accessibilityIdentifier("libraryOptions.showsPercent")
            Toggle("Show Author", isOn: Binding(
                get: { model.browsePreferences.showsAuthor },
                set: { on in model.updateBrowse { $0.showsAuthor = on } }))
                .accessibilityIdentifier("libraryOptions.showsAuthor")
        } header: {
            SettingsHeader("Every Library")
        } footer: {
            Text("The percentage shows on posters you've started.")
                .font(TextStyle.fineDetail)
        }
    }

    // MARK: Scope

    /// Whether the library follows Library Defaults for the open tab's
    /// options or has its own, and how to go back to the defaults.
    private struct Scope {
        let isOwn: Bool
        let usingDefaults: String
        let own: String
        let identifier: String
        let reset: (inout LibraryOptions) -> Void
    }

    private var scope: Scope {
        switch tab {
        case .filter:
            let support = model.client(for: server).libraryFilterSupport
            return Scope(isOwn: options.filter != nil,
                         usingDefaults: "Using Library Defaults: \(defaults.filter.limited(to: support).summary)",
                         own: "\(category.name) has its own filters.",
                         identifier: "filter") { $0.filter = nil }
        case .display:
            return Scope(isOwn: options.display != nil || options.gridOrder != nil || options.readingStyle != nil,
                         usingDefaults: "Using your defaults for layout, shelf direction and reading direction.",
                         own: "\(category.name) has its own layout settings.",
                         identifier: "display") { o in
                o.display = nil
                o.gridOrder = nil
                o.readingStyle = nil
            }
        }
    }

    /// The last section of every tab: the defaults themselves, with the
    /// tab's scope as a plain line above the row (John, 2026-11-30: as a
    /// card of its own at the top it sat on an island with a row's worth of
    /// space above and below, pushing the options down).
    private func defaultsSection(_ scope: Scope) -> some View {
        Section {
            NavigationLink {
                LibraryDefaultsView()
            } label: {
                Text("Library Defaults")
            }
            .accessibilityIdentifier("libraryOptions.defaults")
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(scope.isOwn ? scope.own : scope.usingDefaults)
                    // The header's own grey: `.secondary` on top of it is fainter.
                    .font(AppFont.ui(.footnote))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if scope.isOwn {
                    Button {
                        model.updateLibraryOptions(server, category, scope.reset)
                    } label: {
                        // As tall as the line, so nothing moves when it
                        // appears; the touch area reaches the card below.
                        Text("Reset to Default").contentShape(MinTargetShape())
                    }
                    .font(AppFont.ui(.footnote, weight: .semibold))
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("libraryOptions.reset.\(scope.identifier)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("libraryOptions.scope.\(scope.identifier)")
            .accessibilityValue(scope.isOwn ? "own" : "defaults")
            // Last, so the header's capitals reach neither the text nor the
            // accessibility value (it read "OWN").
            .textCase(nil)
        }
    }
}

enum LibraryOptionsSheetMetrics {
    static let tabsMaxWidth: CGFloat = 320
    /// iPad: the sheet's only height. Both tabs fit it, and a longer genre
    /// list scrolls; full height was half empty (John, 2026-12-24).
    static let regularDetent: PresentationDetent = .height(600)
}

/// The sheet's own header above its form: a safe-area bar, so the form
/// gets the system's soft scroll edge under it, like a navigation bar's.
/// The header is solid: with no
/// background of its own, rows scrolling under it stayed readable through
/// the tabs ("Title Z–A" over "Filter").
private struct SheetHeaderBar<Header: View>: ViewModifier {
    @ViewBuilder let header: Header

    func body(content: Content) -> some View {
        content
            .scrollEdgeEffectStyle(.soft, for: .top)
            .safeAreaBar(edge: .top, spacing: 0) {
                header.background(Color(uiColor: .systemGroupedBackground))
            }
    }
}
