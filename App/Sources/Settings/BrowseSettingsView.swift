import SwiftUI
import MangaCore

/// "Customize Home": the order of Home rows, which are shown, whether
/// Continue Reading is posters or cards, whether server rows are merged, where posters name their server, the poster
/// size (Normal or Large), and what posters show under the title. Opened from the
/// bottom of Home and from Settings.
struct BrowseSettingsView: View {
    @Environment(AppModel.self) private var model
    #if targetEnvironment(macCatalyst)
    /// Home has a page of its own; the rest is under Library and Series.
    enum Part: String {
        case home = "Customize Home", covers = "Covers", series = "Series Pages"

        var symbolName: String {
            switch self {
            case .home: "house"
            case .covers: "rectangle.grid.1x2"
            case .series: "books.vertical"
            }
        }
    }

    var part = Part.home
    #endif

    var body: some View {
        #if os(iOS)
        touchBody
        #else
        tvBody
        #endif
    }

    /// A row's name in Home Rows. At a Glance says when it can't show:
    /// Home leaves it out while Show Stats is off.
    private func rowTitle(_ kind: HomeRowKind) -> String {
        kind == .atAGlance && model.statsPreferences.hidesSection ? "\(kind.title) (needs Show Stats)" : kind.title
    }

    #if os(iOS)
    /// iPhone/iPad: a normal inset-grouped form (the tvOS layout below uses
    /// fixed 560 pt rows and ran off both sides of an iPhone, John
    /// 2026-11-28). Rows show/hide with a switch and reorder with Edit.
    private var touchBody: some View {
        Form {
            #if targetEnvironment(macCatalyst)
            switch part {
            case .home: homeSections
            case .covers: postersSection
            case .series: seriesSection
            }
            #else
            homeSections
            postersSection
            seriesSection
            Section {
                SettingsLink {
                    LibraryDefaultsView()
                } label: {
                    LabeledContent("Library Defaults",
                                   value: "\(model.libraryDefaults.sort.summary), \(model.libraryDefaults.filter.summary)")
                }
                .accessibilityIdentifier("browse.libraryDefaults")
            } header: {
                SettingsHeader("Libraries")
            } footer: {
                SettingsFooter("For libraries that don't set their own.")
            }
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .settingsPage(part.rawValue, systemImage: part.symbolName)
        #else
        .formStyle(.grouped)
        .formRowTrailingLine()
        .iPadReadingFormColumn()
        // The small bar title, like every page pushed from Settings
        // (`SettingsTitleMode`, John 2026-12-08).
        .navigationTitle("Customize Home") // pinned-header-ok: iOS title lives in the bar
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settingsPage.form")
        #endif
        .toolbar { if hasOrder { EditButton() } }
    }

    #if targetEnvironment(macCatalyst)
    private var hasOrder: Bool { part == .home }
    #else
    private var hasOrder: Bool { true }
    #endif

    @ViewBuilder private var homeSections: some View {
        let layout = model.homeLayout
        Section {
            ForEach(layout.rows) { kind in
                Toggle(rowTitle(kind), isOn: Binding(
                    get: { !model.homeLayout.isHidden(kind) },
                    set: { shown in model.updateBrowse { $0.home.setHidden(kind, !shown) } }))
                    .accessibilityIdentifier("homeLayout.toggle.\(kind.rawValue)")
            }
            .onMove { from, to in
                guard let i = from.first else { return }
                let kind = layout.rows[i]
                let offset = to > i ? to - i - 1 : to - i
                model.updateBrowse { $0.home.move(kind, by: offset) }
            }
            Button("Reset Home Rows") {
                model.updateBrowse { $0.home.resetRows() }
            }
            .disabled(layout.rowsAreDefault)
            .accessibilityIdentifier("homeLayout.reset")
        } header: {
            SettingsHeader("Home Rows")
        } footer: {
            SettingsFooter(DeviceName.words("Turn a row off to hide it. Tap Edit to change the order."))
        }

        // No footers that restate the rows (John 2026-12-06, "no repeats";
        // the Look update's Customize Home frame).
        Section {
            SettingsPicker("Continue Reading", selection: binding(\.home.continueReadingStyle),
                           options: ContinueReadingStyle.allCases, systemImage: "book") { Platform.isMac && $0 == .posters ? "Covers" : $0.title }
                .settingsRow("homeLayout.continueStyle")
        } header: {
            SettingsHeader("Row Style")
        }

        #if !targetEnvironment(macCatalyst) // no bar there
        Section {
            Toggle("Show On Deck", isOn: Binding(
                get: { model.showsOnDeck },
                set: { model.showsOnDeck = $0 }))
                .accessibilityIdentifier("homeLayout.onDeck")
        } header: {
            SettingsHeader("On Deck")
        } footer: {
            SettingsFooter("Keeps the book you're reading in a small bar at the bottom. Swipe it sideways to put it away.")
        }
        #endif

        Section {
            SettingsPicker("Server Rows", selection: binding(\.home.serverRows),
                           options: HomeServerRows.allCases, systemImage: "server.rack") { $0.title }
                .settingsRow("homeLayout.serverRows")
        } header: {
            SettingsHeader("Servers on Home")
        } footer: {
            SettingsFooter(layout.serverRows == .merged
                 ? "Each row mixes series from every server, newest first."
                 : "Recently Updated and Newly Added get a row per server. Continue Reading stays one row.")
        }
    }

    private var postersSection: some View {
        Section {
            SettingsPicker("Server Name", selection: binding(\.home.serverLabel),
                           options: PosterServerLabel.allCases) { $0.title }
                .settingsRow("homeLayout.serverLabel")
            SettingsPicker(Platform.isMac ? "Cover Size" : "Poster Size", selection: binding(\.gridDensity),
                           options: GridDensity.posterSizes) { $0.sizeTitle }
                .settingsRow("browse.density")
            Toggle("Show Percentage Read", isOn: binding(\.showsProgressPercent))
                .settingsRow("browse.showsPercent")
            Toggle("Show Author", isOn: binding(\.showsAuthor))
                .settingsRow("browse.showsAuthor")
            Toggle("Show Favorite Mark", isOn: binding(\.showsFavoriteMark))
                .settingsRow("browse.showsFavoriteMark")
        } header: {
            if !Platform.isMac { SettingsHeader("Posters") }
        } footer: {
            SettingsFooter("Server Name shows where servers mix, the percentage on \(Platform.isMac ? "covers" : "posters") you've started, and the author in Library and Collection.")
        }
    }

    private var seriesSection: some View {
        Section {
            // Short enough for one line on the narrowest iPhone (the series page's
            // Release menu spells it out: Fill Gaps from Other Releases).
            Toggle("Fill Release Gaps", isOn: Binding(
                get: { model.fillsReleaseGapsDefault },
                set: { model.setFillsReleaseGapsDefault($0) }))
                .settingsRow("browse.fillReleaseGaps")
            let choices = model.seriesReleaseChoiceCount
            Button("Reset Series Releases") {
                model.resetSeriesReleases()
            }
            .disabled(choices == 0)
            .accessibilityIdentifier("browse.releases.reset")
            .accessibilityValue(choices == 0 ? "" : "\(choices) series")
            SettingsPicker("Bookmarks", selection: Binding(
                get: { model.browsePreferences.bookmarksSection },
                set: { value in model.updateBrowse { $0.setBookmarksSectionDefault(value) } }),
                           options: SectionDisclosure.allCases, systemImage: "bookmark") { $0.title }
                .settingsRow("browse.bookmarksSection")
            let overrides = model.browsePreferences.seriesBookmarksSection.count
            Button("Reset Series Bookmarks") {
                model.updateBrowse { $0.seriesBookmarksSection = [:] }
            }
            .disabled(overrides == 0)
            .accessibilityIdentifier("browse.bookmarksSection.reset")
            .accessibilityValue(overrides == 0 ? "" : "\(overrides) series")
            Toggle("Group by Volume", isOn: Binding(
                get: { model.browsePreferences.groupsByVolume },
                set: { value in model.updateBrowse { $0.groupsByVolume = value } }))
                .settingsRow("browse.groupByVolume")
            let grouping = model.browsePreferences.seriesGroupsByVolume.count
            Button("Reset Series Grouping") {
                model.updateBrowse { $0.seriesGroupsByVolume = [:] }
            }
            .disabled(grouping == 0)
            .accessibilityIdentifier("browse.groupByVolume.reset")
            .accessibilityValue(grouping == 0 ? "" : "\(grouping) series")
            chapterLayoutRows
        } header: {
            if !Platform.isMac { SettingsHeader("Series Pages") }
        } footer: {
            SettingsFooter("Fill Release Gaps uses another group's chapter when the one you picked skipped it. A series can set its own for each of these; the Reset rows undo that.")
        }
    }
    #endif

    private var tvBody: some View {
        let layout = model.homeLayout
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 24) {
                Text("Home Rows")
                    .sectionLabelStyle()
                Text("Click a row to show or hide it. Use the arrows to move it.")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, RowMetrics.textLeading)
                    .accessibilityIdentifier("homeLayout.hint")
                ForEach(layout.rows) { kind in
                    HomeRowEditor(kind: kind, title: rowTitle(kind), layout: layout) { change in
                        model.updateBrowse { change(&$0.home) }
                    }
                }
                Button("Reset Home Rows") {
                    model.updateBrowse { $0.home.resetRows() }
                }
                .disabled(layout.rowsAreDefault)
                .accessibilityIdentifier("homeLayout.reset")

                Text("Row Style")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsPicker("Continue Reading", selection: binding(\.home.continueReadingStyle),
                               options: ContinueReadingStyle.allCases, systemImage: "book",
                               footnote: Self.continueStyleFootnote) { $0.title }
                    .settingsRow("homeLayout.continueStyle")
                PanelFootnote(Self.continueStyleFootnote)

                Text("Servers on Home")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsPicker("Server Rows", selection: binding(\.home.serverRows),
                               options: HomeServerRows.allCases, systemImage: "server.rack") { $0.title }
                    .settingsRow("homeLayout.serverRows")
                PanelFootnote(layout.serverRows == .merged
                              ? "Each row mixes series from every server, newest first."
                              : "Recently Updated and Newly Added get a row per server. Continue Reading stays one row.")

                Text("Posters")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsPicker("Server Name", selection: binding(\.home.serverLabel),
                               options: PosterServerLabel.allCases, systemImage: "tag",
                               footnote: "Shows which server a series is from where servers mix.") { $0.title }
                    .settingsRow("homeLayout.serverLabel")
                SettingsPicker("Poster Size", selection: binding(\.gridDensity),
                               options: GridDensity.posterSizes, systemImage: "square.grid.3x2",
                               footnote: "A library can show a list instead, from its own page.") { $0.sizeTitle }
                    .settingsRow("browse.density")
                let showsPercent = model.browsePreferences.showsProgressPercent
                PanelValueRow(title: "Show Percentage Read", isOn: showsPercent) {
                    model.updateBrowse { $0.showsProgressPercent.toggle() }
                }
                .settingsRow("browse.showsPercent")
                PanelValueRow(title: "Show Author", isOn: model.browsePreferences.showsAuthor) {
                    model.updateBrowse { $0.showsAuthor.toggle() }
                }
                .settingsRow("browse.showsAuthor")
                PanelValueRow(title: "Show Favorite Mark", isOn: model.browsePreferences.showsFavoriteMark) {
                    model.updateBrowse { $0.showsFavoriteMark.toggle() }
                }
                .settingsRow("browse.showsFavoriteMark")
                PanelFootnote("Server Name shows where servers mix, the percentage on posters you've started, and the author in Library and Collection.")

                Text("Series Pages")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                PanelValueRow(title: "Fill Release Gaps", isOn: model.fillsReleaseGapsDefault) {
                    model.setFillsReleaseGapsDefault(!model.fillsReleaseGapsDefault)
                }
                .settingsRow("browse.fillReleaseGaps")
                Button("Reset Series Releases") {
                    model.resetSeriesReleases()
                }
                .disabled(model.seriesReleaseChoiceCount == 0)
                .accessibilityIdentifier("browse.releases.reset")
                PanelFootnote(Self.releasesFootnote)
                PanelValueRow(title: "Group by Volume", isOn: model.browsePreferences.groupsByVolume) {
                    model.updateBrowse { $0.groupsByVolume.toggle() }
                }
                .settingsRow("browse.groupByVolume")
                Button("Reset Series Grouping") {
                    model.updateBrowse { $0.seriesGroupsByVolume = [:] }
                }
                .disabled(model.browsePreferences.seriesGroupsByVolume.isEmpty)
                .accessibilityIdentifier("browse.groupByVolume.reset")
                PanelFootnote(Self.volumesFootnote)
                chapterLayoutRows
                PanelFootnote(Self.chapterLayoutFootnote)

                Text("Libraries")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsLink {
                    LibraryDefaultsView()
                } label: {
                    SettingsValueRow(title: "Library Defaults",
                                     value: "\(model.libraryDefaults.sort.summary), \(model.libraryDefaults.filter.summary)")
                        .padding(.vertical, RowMetrics.textInset)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("browse.libraryDefaults")
                PanelFootnote("For libraries that don't set their own.")
            }
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .settingsRowsOutsideForm()
        .readableButtons()
        .settingsPage("Customize Home", systemImage: "house")
    }

    /// Under the Series Pages settings (docs/RELEASE_GROUPS.md).
    static let releasesFootnote = "Fill Release Gaps uses another group's chapter when the one you picked skipped it. Reset puts every series back on All Releases."

    /// Chapter Layout and its reset (`ChapterGrid`), then Chapter Order,
    /// in Series Pages.
    @ViewBuilder private var chapterLayoutRows: some View {
        SettingsPicker("Chapter Layout", selection: Binding(
            get: { model.browsePreferences.chapterLayout },
            set: { value in model.updateBrowse { $0.setChapterLayoutDefault(value) } }),
                       options: [HomeGridLayout.list, .grid], systemImage: "square.grid.2x2") { $0.title }
            .settingsRow("browse.chapterLayout")
        let layouts = model.browsePreferences.seriesChapterLayout.count
        Button("Reset Series Chapter Layouts") {
            model.updateBrowse { $0.seriesChapterLayout = [:] }
        }
        .disabled(layouts == 0)
        .accessibilityIdentifier("browse.chapterLayout.reset")
        .accessibilityValue(layouts == 0 ? "" : "\(layouts) series")
        // Newest first unless set to Oldest First (John, 2026-12-14).
        SettingsPicker("Chapter Order", selection: Binding(
            get: { model.browsePreferences.chaptersOldestFirst },
            set: { value in model.updateBrowse { $0.chaptersOldestFirst = value } }),
                       options: [false, true], systemImage: "arrow.up.arrow.down") { $0 ? "Oldest First" : "Newest First" }
            .settingsRow("browse.chapterOrder")
    }

    /// Under Chapter Layout and Chapter Order.
    static let chapterLayoutFootnote = "A series can switch its layout and order on its Chapters line."

    /// Under the Series Pages settings (`VolumeSections`).
    static let volumesFootnote = "Lists chapters under their volumes. A series can change it in its \u{2026} menu."

    /// Under Continue Reading (`ContinueReadingStyle`).
    static var continueStyleFootnote: String {
        Platform.isTV
            ? "Card shows your chapter and page, and how much is left."
            : "Card shows your chapter and page, how much is left and a Resume button."
    }

    /// A binding to one browse preference; writes go through
    /// `updateBrowse`, so they're saved and synced like every other change.
    private func binding<V>(_ keyPath: WritableKeyPath<BrowsePreferences, V>) -> Binding<V> {
        Binding(get: { model.browsePreferences[keyPath: keyPath] },
                set: { value in model.updateBrowse { $0[keyPath: keyPath] = value } })
    }
}

/// One Home row: a show/hide button and up/down arrows.
private struct HomeRowEditor: View {
    let kind: HomeRowKind
    let title: String
    let layout: HomeLayout
    let change: ((inout HomeLayout) -> Void) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let hidden = layout.isHidden(kind)
        HStack(spacing: 24) {
            Button {
                change { $0.setHidden(kind, !hidden) }
            } label: {
                HStack(spacing: 20) {
                    Image(panelName: hidden ? "eye.slash" : "eye")
                        .tvLargestText(.accessibility1)
                        .frame(width: 44)
                    Text(title)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 1) // full-text: fixed label
                        .foregroundStyle(hidden ? Color.secondary : Color.primary)
                    Spacer(minLength: Space.m)
                    // The eye says it too, and the name needs the room.
                    if !textSize.isAccessibilitySize {
                        Text(hidden ? "Hidden" : "Shown")
                            .lineLimit(1) // full-text: fixed label
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, RowMetrics.textInset)
                // Fills the form column, so the arrows end on the same
                // trailing line as every other row on the page.
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("homeLayout.toggle.\(kind.rawValue)")
            .accessibilityValue(hidden ? "hidden" : "shown")

            Button {
                change { $0.move(kind, by: -1) }
            } label: {
                Image(panelName: "arrow.up")
                    .lineHeightLabel()
            }
            .disabled(!layout.canMove(kind, by: -1))
            .accessibilityLabel("Move \(kind.title) Up")
            .accessibilityIdentifier("homeLayout.up.\(kind.rawValue)")

            Button {
                change { $0.move(kind, by: 1) }
            } label: {
                Image(panelName: "arrow.down")
                    .lineHeightLabel()
            }
            .disabled(!layout.canMove(kind, by: 1))
            .accessibilityLabel("Move \(kind.title) Down")
            .accessibilityIdentifier("homeLayout.down.\(kind.rawValue)")
        }
        .tvFocusSection()
    }
}
