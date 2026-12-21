import SwiftUI
import MangaCore

/// "Customize Home": the order of Home rows, which are shown, whether
/// Continue Reading is posters or cards, whether server rows are merged, where posters name their server, the poster
/// size (Normal or Large), and what posters show under the title. Opened from the
/// bottom of Home and from Settings.
struct BrowseSettingsView: View {
    @Environment(AppModel.self) private var model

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
        let layout = model.homeLayout
        return Form {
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
                SettingsFooter("Turn a row off to hide it. Tap Edit to change the order.")
            }

            // No footers that restate the rows (John 2026-12-06, "no repeats";
            // the Look update's Customize Home frame).
            Section {
                SettingsPicker("Continue Reading", selection: binding(\.home.continueReadingStyle),
                               options: ContinueReadingStyle.allCases, systemImage: "book") { $0.title }
                    .accessibilityIdentifier("homeLayout.continueStyle")
            } header: {
                SettingsHeader("Row Style")
            }

            Section {
                Toggle("Show On Deck", isOn: Binding(
                    get: { model.showsOnDeck },
                    set: { model.showsOnDeck = $0 }))
                    .accessibilityIdentifier("homeLayout.onDeck")
            } header: {
                SettingsHeader("On Deck")
            } footer: {
                SettingsFooter("When you close the reader before the end, the book waits in a small bar at the bottom of the screen. Tap it to read on, or swipe it sideways to put it away.")
            }

            Section {
                SettingsPicker("Server Rows", selection: binding(\.home.serverRows),
                               options: HomeServerRows.allCases, systemImage: "server.rack") { $0.title }
                    .accessibilityIdentifier("homeLayout.serverRows")
            } header: {
                SettingsHeader("Servers on Home")
            } footer: {
                SettingsFooter(layout.serverRows == .merged
                     ? "Continue Reading, Recently Updated and Newly Added each show every server's series in one row, newest first."
                     : "Recently Updated and Newly Added get a row for each server. Continue Reading stays one row with every server's series.")
            }

            Section {
                SettingsPicker("Server Name", selection: binding(\.home.serverLabel),
                               options: PosterServerLabel.allCases) { $0.title }
                    .accessibilityIdentifier("homeLayout.serverLabel")
                SettingsPicker("Poster Size", selection: binding(\.gridDensity),
                               options: GridDensity.posterSizes) { $0.sizeTitle }
                    .accessibilityIdentifier("browse.density")
                Toggle("Show Percentage Read", isOn: binding(\.showsProgressPercent))
                    .accessibilityIdentifier("browse.showsPercent")
                Toggle("Show Author", isOn: binding(\.showsAuthor))
                    .accessibilityIdentifier("browse.showsAuthor")
                Toggle("Show Favorite Mark", isOn: binding(\.showsFavoriteMark))
                    .accessibilityIdentifier("browse.showsFavoriteMark")
            } header: {
                SettingsHeader("Posters")
            } footer: {
                SettingsFooter("Server Name shows which server a series is from where servers mix. Poster Size applies everywhere posters appear; See All on a Home row also has a switch for a list. Show Percentage Read puts \"40%\" in the bottom right corner of a poster you've started, and \"(40%)\" after the chapters read on series pages. Show Author puts the author under the title in Library and Collection. Show Favorite Mark puts a heart in the top left corner of your favorites' posters.")
            }

            Section {
                // Short enough for one line on the narrowest iPhone (the series page's
                // Release menu spells it out: Fill Gaps from Other Releases).
                Toggle("Fill Release Gaps", isOn: Binding(
                    get: { model.fillsReleaseGapsDefault },
                    set: { model.setFillsReleaseGapsDefault($0) }))
                    .accessibilityIdentifier("browse.fillReleaseGaps")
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
                    .accessibilityIdentifier("browse.bookmarksSection")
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
                    .accessibilityIdentifier("browse.groupByVolume")
                let grouping = model.browsePreferences.seriesGroupsByVolume.count
                Button("Reset Series Grouping") {
                    model.updateBrowse { $0.seriesGroupsByVolume = [:] }
                }
                .disabled(grouping == 0)
                .accessibilityIdentifier("browse.groupByVolume.reset")
                .accessibilityValue(grouping == 0 ? "" : "\(grouping) series")
                chapterLayoutRows
            } header: {
                SettingsHeader("Series Pages")
            } footer: {
                SettingsFooter(Self.releasesFootnote + " Bookmarks sets whether a series page shows its bookmarks or only the Bookmarks header. Tap the header on a series page to change it for that series; Reset Series Bookmarks puts every series back on it. " + Self.volumesFootnote + " " + Self.chapterLayoutFootnote)
            }

            Section {
                NavigationLink {
                    LibraryDefaultsView()
                } label: {
                    LabeledContent("Library Defaults",
                                   value: "\(model.libraryDefaults.sort.summary), \(model.libraryDefaults.filter.summary)")
                }
                .accessibilityIdentifier("browse.libraryDefaults")
            } header: {
                SettingsHeader("Libraries")
            } footer: {
                SettingsFooter("The sort, filters and shelf direction for libraries that don't set their own in Sort & View.")
            }
        }
        .formStyle(.grouped)
        .formRowTrailingLine()
        .iPadReadingFormColumn()
        // The small bar title, like every page pushed from Settings
        // (`SettingsTitleMode`, John 2026-12-08), and the same end fade.
        .navigationTitle("Customize Home") // pinned-header-ok: iOS title lives in the bar
        .navigationBarTitleDisplayMode(.inline)
        .pushedPageEndFade()
        .toolbar { EditButton() }
        .accessibilityIdentifier("settingsPage.form")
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
                    .accessibilityIdentifier("homeLayout.continueStyle")
                PanelFootnote(Self.continueStyleFootnote)

                Text("Servers on Home")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsPicker("Server Rows", selection: binding(\.home.serverRows),
                               options: HomeServerRows.allCases, systemImage: "server.rack") { $0.title }
                    .accessibilityIdentifier("homeLayout.serverRows")
                PanelFootnote(layout.serverRows == .merged
                              ? "Continue Reading, Recently Updated and Newly Added each show every server's series in one row, newest first."
                              : "Recently Updated and Newly Added get a row for each server. Continue Reading stays one row with every server's series.")

                Text("Posters")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsPicker("Server Name", selection: binding(\.home.serverLabel),
                               options: PosterServerLabel.allCases, systemImage: "tag",
                               footnote: "Shows which server a series is from in rows and grids that mix servers.") { $0.title }
                    .accessibilityIdentifier("homeLayout.serverLabel")
                SettingsPicker("Poster Size", selection: binding(\.gridDensity),
                               options: GridDensity.posterSizes, systemImage: "square.grid.3x2",
                               footnote: "Large posters show more of each cover. A library's Sort & View can show it as a list.") { $0.sizeTitle }
                    .accessibilityIdentifier("browse.density")
                let showsPercent = model.browsePreferences.showsProgressPercent
                PanelValueRow(title: "Show Percentage Read", isOn: showsPercent) {
                    model.updateBrowse { $0.showsProgressPercent.toggle() }
                }
                .accessibilityIdentifier("browse.showsPercent")
                PanelValueRow(title: "Show Author", isOn: model.browsePreferences.showsAuthor) {
                    model.updateBrowse { $0.showsAuthor.toggle() }
                }
                .accessibilityIdentifier("browse.showsAuthor")
                PanelValueRow(title: "Show Favorite Mark", isOn: model.browsePreferences.showsFavoriteMark) {
                    model.updateBrowse { $0.showsFavoriteMark.toggle() }
                }
                .accessibilityIdentifier("browse.showsFavoriteMark")
                PanelFootnote("Server Name shows which server a series is from where servers mix. Poster Size applies everywhere posters appear; See All on a Home row also has a switch for a list. Show Percentage Read puts \"40%\" in the bottom right corner of a poster you've started, and \"(40%)\" after the chapters read on series pages. Show Author puts the author under the title in Library and Collection. Show Favorite Mark puts a heart in the top left corner of your favorites' posters.")

                Text("Series Pages")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                PanelValueRow(title: "Fill Release Gaps", isOn: model.fillsReleaseGapsDefault) {
                    model.setFillsReleaseGapsDefault(!model.fillsReleaseGapsDefault)
                }
                .accessibilityIdentifier("browse.fillReleaseGaps")
                Button("Reset Series Releases") {
                    model.resetSeriesReleases()
                }
                .disabled(model.seriesReleaseChoiceCount == 0)
                .accessibilityIdentifier("browse.releases.reset")
                PanelFootnote(Self.releasesFootnote)
                PanelValueRow(title: "Group by Volume", isOn: model.browsePreferences.groupsByVolume) {
                    model.updateBrowse { $0.groupsByVolume.toggle() }
                }
                .accessibilityIdentifier("browse.groupByVolume")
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
                NavigationLink {
                    LibraryDefaultsView()
                } label: {
                    SettingsValueRow(title: "Library Defaults",
                                     value: "\(model.libraryDefaults.sort.summary), \(model.libraryDefaults.filter.summary)")
                        .padding(.vertical, RowMetrics.textInset)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("browse.libraryDefaults")
                PanelFootnote("The sort, filters and shelf direction for libraries that don't set their own in Sort & View.")
            }
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .settingsRowsOutsideForm()
        .settingsPage("Customize Home", systemImage: "house")
    }

    /// Under the Series Pages settings (docs/RELEASE_GROUPS.md).
    static let releasesFootnote = "A series with chapters from more than one release group gets a Release menu on its page. With one group picked, Fill Release Gaps reads another group's chapter wherever that group skipped one; turn it off to read only that group's. Reset Series Releases puts every series back on All Releases and this setting."

    /// Chapter Layout and its reset (`ChapterGrid`), then Chapter Order,
    /// in Series Pages.
    @ViewBuilder private var chapterLayoutRows: some View {
        SettingsPicker("Chapter Layout", selection: Binding(
            get: { model.browsePreferences.chapterLayout },
            set: { value in model.updateBrowse { $0.setChapterLayoutDefault(value) } }),
                       options: [HomeGridLayout.list, .grid], systemImage: "square.grid.2x2") { $0.title }
            .accessibilityIdentifier("browse.chapterLayout")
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
            .accessibilityIdentifier("browse.chapterOrder")
    }

    /// Under Chapter Layout and Chapter Order.
    static let chapterLayoutFootnote = "Chapter Layout shows a series' chapters as rows or as a grid of their covers. Switch it for one series with the button on its Chapters line; Reset Series Chapter Layouts puts every series back on this setting. Chapter Order is the order series pages open in; the arrow on a Chapters line flips it while you're on that page."

    /// Under the Series Pages settings (`VolumeSections`).
    static let volumesFootnote = "Group by Volume lists a series' chapters under their volumes when its files say which volume each chapter is in. Change it for one series in its \u{2026} menu; Reset Series Grouping puts every series back on this setting."

    /// Under Continue Reading (`ContinueReadingStyle`).
    static var continueStyleFootnote: String {
        Platform.isTV
            ? "Card shows the chapter and page you're on and how much is left. Click a card to keep reading; hold it for Open Series."
            : "Posters shows covers, like the other rows. Card shows each series on a wide card with the chapter and page you're on, how much is left and a Resume button."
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

    var body: some View {
        let hidden = layout.isHidden(kind)
        HStack(spacing: 24) {
            Button {
                change { $0.setHidden(kind, !hidden) }
            } label: {
                HStack(spacing: 20) {
                    Image(panelName: hidden ? "eye.slash" : "eye")
                        .frame(width: 44)
                    Text(title)
                        .lineLimit(1) // full-text: fixed label
                        .foregroundStyle(hidden ? Color.secondary : Color.primary)
                    Spacer(minLength: Space.m)
                    Text(hidden ? "Hidden" : "Shown")
                        .lineLimit(1) // full-text: fixed label
                        .foregroundStyle(.secondary)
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
