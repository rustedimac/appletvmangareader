import SwiftUI
import MangaCore

/// "Customize Home": the order of Home rows, which are shown, whether
/// server rows are merged, where posters name their server, the poster
/// size for grids, and what posters show under the title. Opened from the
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

    #if os(iOS)
    /// iPhone/iPad: a normal inset-grouped form (the tvOS layout below uses
    /// fixed 560 pt rows and ran off both sides of an iPhone, John
    /// 2026-11-28). Rows show/hide with a switch and reorder with Edit.
    private var touchBody: some View {
        let layout = model.homeLayout
        return Form {
            Section {
                ForEach(layout.rows) { kind in
                    Toggle(kind.title, isOn: Binding(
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

            Section {
                SettingsPicker("Server Rows", selection: binding(\.home.serverRows),
                               options: HomeServerRows.allCases, systemImage: "server.rack") { $0.title }
                    .accessibilityIdentifier("homeLayout.serverRows")
            } header: {
                SettingsHeader("Servers on Home")
            } footer: {
                SettingsFooter(layout.serverRows == .merged
                     ? "Continue Reading, Recently Updated and Newly Added each show every server's series in one row, newest first."
                     : "Continue Reading, Recently Updated and Newly Added get a row for each server.")
            }

            Section {
                SettingsPicker("Server Name", selection: binding(\.home.serverLabel),
                               options: PosterServerLabel.allCases) { $0.title }
                    .accessibilityIdentifier("homeLayout.serverLabel")
                SettingsPicker("Poster Size", selection: binding(\.gridDensity),
                               options: GridDensity.allCases) { $0.title }
                    .accessibilityIdentifier("browse.density")
                SettingsPicker("Under Each Poster", selection: binding(\.posterCaption),
                               options: PosterCaption.allCases) { $0.title }
                    .accessibilityIdentifier("browse.caption")
                Toggle("Show Percentage Read", isOn: binding(\.showsProgressPercent))
                    .accessibilityIdentifier("browse.showsPercent")
            } header: {
                SettingsHeader("Posters")
            } footer: {
                SettingsFooter("Server Name shows which server a series is from where servers mix. Poster Size and Under Each Poster apply everywhere posters appear. Show Percentage Read puts \"40%\" next to every poster progress bar, and \"(40%)\" after the chapters read on series pages.")
            }

            Section {
                SettingsPicker("Bookmarks", selection: Binding(
                    get: { model.browsePreferences.bookmarksSection },
                    set: { value in model.updateBrowse { $0.setBookmarksSectionDefault(value) } }),
                               options: SectionDisclosure.allCases, systemImage: "bookmark") { $0.title }
                    .accessibilityIdentifier("browse.bookmarksSection")
                let overrides = model.browsePreferences.seriesBookmarksSection.count
                Button("Reset Series Choices") {
                    model.updateBrowse { $0.seriesBookmarksSection = [:] }
                }
                .disabled(overrides == 0)
                .accessibilityIdentifier("browse.bookmarksSection.reset")
                .accessibilityValue(overrides == 0 ? "" : "\(overrides) series")
            } header: {
                SettingsHeader("Series Pages")
            } footer: {
                Text("Whether a series page shows its bookmarks or only the Bookmarks header. Tap the header on a series page to change it for that series; Reset Series Choices puts every series back on this setting.")
            }

            Section {
                NavigationLink {
                    LibraryDefaultsView()
                } label: {
                    LabeledContent("Library Defaults",
                                   value: "\(model.libraryDefaults.sort.title), \(model.libraryDefaults.filter.summary)")
                }
                .accessibilityIdentifier("browse.libraryDefaults")
            } header: {
                SettingsHeader("Libraries")
            } footer: {
                SettingsFooter("The sort, filters and grid order for libraries that don't set their own in Sort & View.")
            }
        }
        .formStyle(.grouped)
        .formRowTrailingLine()
        .readableFormColumn()
        .navigationTitle("Customize Home") // pinned-header-ok: iOS large title collapses into the bar
        .navigationBarTitleDisplayMode(.large)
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
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, RowMetrics.textLeading)
                    .accessibilityIdentifier("homeLayout.hint")
                ForEach(layout.rows) { kind in
                    HomeRowEditor(kind: kind, layout: layout) { change in
                        model.updateBrowse { change(&$0.home) }
                    }
                }
                Button("Reset Home Rows") {
                    model.updateBrowse { $0.home.resetRows() }
                }
                .disabled(layout.rowsAreDefault)
                .accessibilityIdentifier("homeLayout.reset")

                Text("Servers on Home")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsPicker("Server Rows", selection: binding(\.home.serverRows),
                               options: HomeServerRows.allCases, systemImage: "server.rack") { $0.title }
                    .accessibilityIdentifier("homeLayout.serverRows")
                PanelFootnote(layout.serverRows == .merged
                              ? "Continue Reading, Recently Updated and Newly Added each show every server's series in one row, newest first."
                              : "Continue Reading, Recently Updated and Newly Added get a row for each server.")

                Text("Posters")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                SettingsPicker("Server Name", selection: binding(\.home.serverLabel),
                               options: PosterServerLabel.allCases, systemImage: "tag",
                               footnote: "Shows which server a series is from in rows and grids that mix servers.") { $0.title }
                    .accessibilityIdentifier("homeLayout.serverLabel")
                SettingsPicker("Poster Size", selection: binding(\.gridDensity),
                               options: GridDensity.allCases, systemImage: "square.grid.3x2",
                               footnote: Platform.isTV ? "List shows rows with a small cover, in Library and Favorites."
                                                     : "List fits more series on screen.") { $0.title }
                    .accessibilityIdentifier("browse.density")
                SettingsPicker("Under Each Poster", selection: binding(\.posterCaption),
                               options: PosterCaption.allCases, systemImage: "text.below.photo",
                               footnote: PosterCaption.footnote) { $0.title }
                    .accessibilityIdentifier("browse.caption")
                let showsPercent = model.browsePreferences.showsProgressPercent
                PanelValueRow(title: "Show Percentage Read", isOn: showsPercent) {
                    model.updateBrowse { $0.showsProgressPercent.toggle() }
                }
                .accessibilityIdentifier("browse.showsPercent")
                PanelFootnote("Server Name shows which server a series is from where servers mix. Poster Size and Under Each Poster apply everywhere posters appear. Show Percentage Read puts \"40%\" next to every poster progress bar, and \"(40%)\" after the chapters read on series pages.")

                Text("Libraries")
                    .sectionLabelStyle()
                    .padding(.top, Space.m)
                NavigationLink {
                    LibraryDefaultsView()
                } label: {
                    SettingsValueRow(title: "Library Defaults",
                                     value: "\(model.libraryDefaults.sort.title), \(model.libraryDefaults.filter.summary)")
                        .padding(.vertical, RowMetrics.textInset)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("browse.libraryDefaults")
                PanelFootnote("The sort, filters and grid order for libraries that don't set their own in Sort & View.")
            }
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .settingsRowsOutsideForm()
        .settingsPage("Customize Home", systemImage: "house")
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
    let layout: HomeLayout
    let change: ((inout HomeLayout) -> Void) -> Void

    var body: some View {
        let hidden = layout.isHidden(kind)
        HStack(spacing: 24) {
            Button {
                change { $0.setHidden(kind, !hidden) }
            } label: {
                HStack(spacing: 20) {
                    Image(systemName: hidden ? "eye.slash" : "eye")
                        .frame(width: 44)
                    Text(kind.title)
                        .lineLimit(1)
                        .foregroundStyle(hidden ? Color.secondary : Color.primary)
                    Spacer(minLength: Space.m)
                    Text(hidden ? "Hidden" : "Shown")
                        .lineLimit(1)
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
                Image(systemName: "arrow.up")
                    .lineHeightLabel()
            }
            .disabled(!layout.canMove(kind, by: -1))
            .accessibilityLabel("Move \(kind.title) Up")
            .accessibilityIdentifier("homeLayout.up.\(kind.rawValue)")

            Button {
                change { $0.move(kind, by: 1) }
            } label: {
                Image(systemName: "arrow.down")
                    .lineHeightLabel()
            }
            .disabled(!layout.canMove(kind, by: 1))
            .accessibilityLabel("Move \(kind.title) Down")
            .accessibilityIdentifier("homeLayout.down.\(kind.rawValue)")
        }
        .tvFocusSection()
    }
}
