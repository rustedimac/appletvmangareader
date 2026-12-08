import SwiftUI
import MangaCore

/// Sort & View for one library or category on iPhone and iPad: a sheet
/// from the library's bar that opens at half height, so the grid above
/// stays visible and changes live as options change (no Save button). A
/// tap outside the sheet closes it (`slideUpSheet()`).
/// Three tabs: Filter, Sort, Display. Under each tab's options, a line
/// says whether the library uses Library Defaults for them or its own,
/// with Reset to Default when it has its own. tvOS keeps `LibraryOptionsView`.
struct LibraryOptionsSheet: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let category: MangaCategory
    /// The library's window is regular width (an iPad, not a narrow Split
    /// View): the sheet opens tall enough for every sort row and the tabs
    /// are larger. iPhones keep the half-height sheet.
    var isRegularWidth = false

    enum Tab: String, CaseIterable, Identifiable {
        case filter = "Filter"
        case sort = "Sort"
        case display = "Display"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .sort

    var body: some View {
        NavigationStack {
            Form {
                switch tab {
                case .filter: filterTab
                case .sort: sortTab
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
        .slideUpSheet(isRegularWidth ? [LibraryOptionsSheetMetrics.regularDetent, .large] : [.medium, .large])
        // Solid: the half-height sheet's default glass let the grid show
        // through the rows and made them hard to read.
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
        .accessibilityIdentifier("libraryOptions.sheet")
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
        if support.contains(.status) {
            Section {
                OptionRow(title: "Any Status", isOn: filter.statuses.isEmpty, style: .checkbox,
                          identifier: "libraryFilter.status.any") {
                    changeFilter { $0.statuses.removeAll() }
                }
                ForEach(PublicationStatus.allCases) { status in
                    OptionRow(title: status.title, isOn: filter.statuses.contains(status), style: .checkbox,
                              identifier: "libraryFilter.status.\(status.rawValue)") {
                        changeFilter { f in
                            if f.statuses.contains(status) { f.statuses.remove(status) } else { f.statuses.insert(status) }
                        }
                    }
                }
            } header: {
                SettingsHeader("Status")
            } footer: {
                Text(filter.statuses.isEmpty ? "Tick one or more to show only those."
                                             : "Series without a status are hidden.")
            }
        }
        if support.contains(.readProgress) {
            Section {
                ForEach(ReadProgressFilter.allCases) { read in
                    OptionRow(title: read.title, isOn: filter.readProgress == read, style: .radio,
                              identifier: "libraryFilter.read.\(read.rawValue)") {
                        changeFilter { $0.readProgress = read }
                    }
                }
            } header: {
                SettingsHeader("Read Progress")
            }
        }
        if support.contains(.genres) {
            Section {
                NavigationLink {
                    GenreFilterView(server: server, category: category)
                } label: {
                    HStack {
                        Text("Genres")
                        Spacer()
                        Text(filter.genres.isEmpty ? "Any" : LibraryFilter.genreList(filter.genres).joined(separator: ", "))
                            .lineLimit(1) // full-text: opens the genre list
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("libraryFilter.genres")
            } header: {
                SettingsHeader("Genres")
            }
        }
    }

    private func changeFilter(_ change: (inout LibraryFilter) -> Void) {
        model.updateLibraryOptions(server, category) { options in
            var filter = options.filter ?? model.libraryDefaults.filter
            change(&filter)
            options.filter = filter
        }
    }

    // MARK: Sort

    @ViewBuilder
    private var sortTab: some View {
        let sort = options.sort ?? defaults.sort
        Section {
            ForEach(LibrarySort.allCases) { option in
                OptionRow(title: option.title, isOn: sort == option, style: .radio,
                          identifier: "libraryOptions.sort.\(option.rawValue)") {
                    if option == .random && sort == .random {
                        // Picking Random again shuffles again.
                        model.reshuffle(server, category)
                    } else {
                        model.updateLibraryOptions(server, category) { $0.sort = option }
                    }
                }
            }
        } header: {
            SettingsHeader("Sort By")
        } footer: {
            Text(sort == .random
                 ? "Random shuffles the whole library once, so the order stays put while you scroll. Tap Random again, or the shuffle button, for a new order."
                 : sort.isTitleOrder ? "The A–Z index beside the grid jumps to a letter."
                 : sort == .authorAscending ? "Series without an author go last. A big library takes a moment to sort the first time." : "")
        }
    }

    // MARK: Display

    @ViewBuilder
    private var displayTab: some View {
        Section {
            Picker("Layout", selection: Binding(
                get: { model.libraryDisplay(server, category) },
                set: { value in model.updateLibraryOptions(server, category) { $0.display = value } })) {
                ForEach(GridDensity.allCases) { Text($0.title).tag($0) }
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
            Text("Show Percentage Read puts \"40%\" in the bottom right corner of a poster you've started, and \"(40%)\" after the chapters read on series pages. Show Author puts the author under the title.")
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
        case .sort:
            return Scope(isOwn: options.sort != nil,
                         usingDefaults: "Using Library Defaults: \(defaults.sort.title).",
                         own: "\(category.name) has its own sort order.",
                         identifier: "sort") { $0.sort = nil }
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
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if scope.isOwn {
                    Button("Reset to Default") {
                        model.updateLibraryOptions(server, category, scope.reset)
                    }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
                    .frame(minHeight: Size.minTarget)
                    .accessibilityIdentifier("libraryOptions.reset.\(scope.identifier)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("libraryOptions.scope.\(scope.identifier)")
            .accessibilityValue(scope.isOwn ? "own" : "defaults")
            // Last, so the header's capitals reach neither the text nor the
            // accessibility value (it read "OWN").
            .textCase(nil)
        } footer: {
            Text("What every library without its own settings uses.")
        }
    }
}

enum LibraryOptionsSheetMetrics {
    static let tabsMaxWidth: CGFloat = 320
    /// iPad: the sheet's first height, tall enough for the tabs and all six
    /// sort options without scrolling (half height showed four on a 13-inch
    /// iPad, 2026-12-02); the large detent stays for the longer Filter tab.
    static let regularDetent: PresentationDetent = .height(600)
    /// Before iOS 26: how far under the header the rows fade out.
    static let fadeHeight: CGFloat = Space.l
}

/// The sheet's own header above its form. On iOS 26 and later it's a
/// safe-area bar, so the form gets the system's soft scroll edge under it,
/// like a navigation bar's. The header is solid on every iOS: with no
/// background of its own, rows scrolling under it stayed readable through
/// the tabs ("Title Z–A" over "Filter"). Before iOS 26 it also fades into
/// the rows below it.
private struct SheetHeaderBar<Header: View>: ViewModifier {
    @ViewBuilder let header: Header

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .scrollEdgeEffectStyle(.soft, for: .top)
                .safeAreaBar(edge: .top, spacing: 0) {
                    header.background(Color(uiColor: .systemGroupedBackground))
                }
        } else {
            content.safeAreaInset(edge: .top, spacing: 0) { solidHeader }
        }
        #else
        content.safeAreaInset(edge: .top, spacing: 0) { solidHeader }
        #endif
    }

    private var solidHeader: some View {
        let background = Color(uiColor: .systemGroupedBackground)
        return header
            .background(background)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [background, background.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: LibraryOptionsSheetMetrics.fadeHeight)
                    .offset(y: LibraryOptionsSheetMetrics.fadeHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// A row that turns an option on: a checkbox for options that combine
/// (filters you can tick several of), a radio mark for one-of choices.
/// The label stays in the primary color; it's a setting, not a link.
struct OptionRow: View {
    enum Style { case checkbox, radio }

    let title: String
    let isOn: Bool
    let style: Style
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // The form gives the row its height, the same as the toggle and
            // link rows of the sheet; the target reaches into its padding.
            HStack(spacing: Space.m) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                    // No height of its own: the title sets the row's height
                    // (the larger symbol made these rows 53 pt beside 52).
                    .frame(width: Size.icon, height: 0)
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .formRowTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(isOn ? "selected" : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var symbol: String {
        switch style {
        case .checkbox: return isOn ? "checkmark.square.fill" : "square"
        case .radio: return isOn ? "checkmark.circle.fill" : "circle"
        }
    }
}
