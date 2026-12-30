import SwiftUI
import MangaCore

/// The Settings tab on iPhone and iPad (the Look update, John 2026-12-07;
/// mockup sheet frames "Settings", "iPad · Settings"). No title: the
/// profile card is the top of the screen and the selected tab names it.
/// Then every row the app has, in groups: Reading, Library (servers,
/// folders and downloads, each on its own page), Sync and Backup, Privacy,
/// Display and Advanced. Poster and Look Up switches stay in Customize Home
/// and Default Reader Settings, so nothing is said twice. iPad shows the
/// same rows on the readable column. An iPhone held open wide shows the rows
/// on the left of the fold and the picked page on the right.
///
/// Apple TV keeps its own form (`SettingsView`).
struct IOSSettingsRoot: View {
    @Environment(AppModel.self) private var model
    @AppStorage(FrameMeter.defaultsKey) private var showsFrameMeter = false
    #if targetEnvironment(macCatalyst)
    /// The part of Settings picked in the window's sidebar.
    var macPage = MacSettingsPage.reader

    @ViewBuilder var body: some View {
        switch macPage {
        case .servers: IOSServersPage()
        case .reader: ReaderDefaultsView()
        case .display:
            form {
                DisplaySection()
                Section {
                    homeRow
                    // A guest gets none of these, as in Files before.
                    if !model.isGuest { NotificationSettingsRow() }
                }
                Section(settingsHeader: "Library and Series") {
                    libraryDefaultsRow
                    browseRow(.covers).settingsRow("settings.covers")
                    browseRow(.series).settingsRow("settings.seriesPages")
                }
                if !model.isGuest {
                    SearchSettingsSection()
                    ListsSettingsSection()
                }
            }
        case .history: HistoryPrivacyPage()
        case .profile:
            form {
                profileSection
                if !model.isGuest {
                    Section { contentRows }
                    advancedSection
                }
            }
        case .sync: syncPage
        case .files:
            form {
                Section {
                    foldersRow
                    DownloadSettingsRow()
                }
            }
        case .about:
            form {
                helpSection
                aboutSections
            }
        case .diagnostics:
            form { diagnosticsSection }
        }
    }

    private func form<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        Form(content: rows).settingsPage(macPage.title, systemImage: macPage.symbolName)
    }

    private func browseRow(_ part: BrowseSettingsView.Part) -> some View {
        SettingsRootLink {
            BrowseSettingsView(part: part)
        } label: {
            Label(part.rawValue, panelImage: part.symbolName)
        }
    }
    #else

    var body: some View {
        SettingsPanes {
            Form {
                profileSection

                readingSection

                // A guest can't change servers, logins, sync or backups.
                if !model.isGuest {
                    librarySection
                    syncSection
                    privacySection
                }

                // This device's look; guests may change it too.
                DisplaySection()

                if !model.isGuest {
                    advancedSection
                }

                helpSection
                aboutSections
            }
            .settingsPage("Settings", systemImage: "gearshape")
            .tabRootTitle()
        }
        .resetsNavigationWhenLeft()
    }
    #endif

    // MARK: Groups

    @ViewBuilder
    private var profileSection: some View {
        if model.isGuest {
            GuestSessionSection()
        } else {
            Section {
                ProfileCardRow()
            }
        }
    }

    private var helpSection: some View {
        // Every how-to in one place (John 2026-12-08): the
        // annotation gestures and reading away from home.
        Section {
            SettingsRootLink {
                GuidesPage()
            } label: {
                Label("Guides", panelImage: "questionmark.circle")
            }
            .settingsRow("settings.guides")
            if Platform.isMac { acknowledgementsRow }
        } header: {
            if !Platform.isMac { SettingsHeader("Help") }
        }
    }

    private var diagnosticsSection: some View {
        // Measures scrolling smoothness on the device (docs/PERFORMANCE.md).
        Section {
            // An icon like the row under it, so both labels start
            // on one line.
            // Not in App Store builds (`FrameMeter.isAvailable`).
            if FrameMeter.isAvailable {
                Toggle(isOn: $showsFrameMeter) {
                    Label("Frame Rate Meter", panelImage: "gauge.with.dots.needle.50percent")
                }
                .accessibilityIdentifier("settings.frameMeter")
            }
            // Each step of loading Home, timed (`HomeLoadLogView`).
            SettingsRootLink {
                HomeLoadLogView()
            } label: {
                Label("Home Loading", panelImage: "list.bullet")
            }
            .accessibilityIdentifier("settings.homeLoading")
        } header: {
            if !Platform.isMac { SettingsHeader("Diagnostics") }
        } footer: {
            SettingsFooter(FrameMeter.isAvailable
                ? "Frame Rate Meter shows at the top of the vertical reader. Home Loading lists how long each server and row took."
                : "Home Loading lists how long each server and row took to load.")
        }
    }

    @ViewBuilder
    private var aboutSections: some View {
        // On the Mac a page of its own, from the Help menu (`SyncAppDelegate`).
        if !Platform.isMac { diagnosticsSection }

        // Credits for everything the app uses from others
        // (docs/CREDITS.md), for guests too.
        // The Mac's page is About already: the row stands with Guides.
        if !Platform.isMac { Section(settingsHeader: "About") { acknowledgementsRow } }

        // Which build this is, last on the page (John, 2026-11-29).
        Section {} footer: {
            SettingsFooter(AppVersionLabel.text(info: Bundle.main.infoDictionary))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .textSelection(.enabled)
                .accessibilityIdentifier("settings.version")
        }
    }

    private var acknowledgementsRow: some View {
        SettingsRootLink {
            AcknowledgementsView()
        } label: {
            Label("Acknowledgements", panelImage: "info.circle")
                // One long word: smaller at the largest text, not broken.
                .lineLimit(1) // full-text: fixed label
                .minimumScaleFactor(0.7)
        }
        .settingsRow("settings.acknowledgements")
    }

    private var readingSection: some View {
        Section(settingsHeader: "Reading") {
            SettingsRootLink {
                ReaderDefaultsView()
            } label: {
                Label("Default Reader Settings", panelImage: "book")
            }
            .accessibilityIdentifier("settings.readerDefaults")
            homeRow
            libraryDefaultsRow
            // A guest keeps the host's filter and can't change it.
            if !model.isGuest { contentRows }
        }
    }

    private var homeRow: some View {
        SettingsRootLink {
            BrowseSettingsView()
        } label: {
            Label("Customize Home", panelImage: "house")
        }
        .settingsRow("settings.customizeHome")
    }

    private var libraryDefaultsRow: some View {
        SettingsRootLink {
            LibraryDefaultsView()
        } label: {
            Label("Library Defaults", panelImage: "square.grid.3x3")
        }
        .settingsRow("settings.libraryDefaults")
    }

    @ViewBuilder
    private var contentRows: some View {
        SettingsRootLink {
            PINGate(reason: "Enter the parental PIN to change what this profile can see.") {
                ContentSettingsView()
            }
        } label: {
            SettingsValueLabel(ContentSettingsView.title, panelImage: "eye",
                               value: model.hasContentFilter ? "Filtered" : "None")
        }
        .settingsRow("settings.content")

        // No admin to unlock it: an administrator login for a
        // Kavita or Komga server resets it (docs/PIN_AND_AGE_GATING.md).
        if model.hasParentalPIN {
            SettingsRootLink {
                ResetParentalPINView()
            } label: {
                Label("Forgot Parental PIN?", panelImage: "questionmark.circle")
            }
            .settingsRow("settings.forgotPIN")
        }
    }

    private var librarySection: some View {
        Section(settingsHeader: "Library") {
            SettingsRootLink {
                IOSServersPage()
            } label: {
                ValueRowStack(spacing: Space.s) {
                    Label("Servers", panelImage: "server.rack")
                    Spacer(minLength: Space.m)
                    ServersSummaryValue()
                }
            }
            .accessibilityIdentifier("settings.servers")

            foldersRow

            // Offline downloads, on their own page.
            DownloadSettingsRow()

            // New chapters of favorites, on its own page.
            NotificationSettingsRow()

            // Search results and recent searches, and the Lists defaults,
            // each on a page of its own so the root stays one row each.
            searchRow
            listsRow
        }
    }

    private var foldersRow: some View {
        SettingsRootLink {
            FoldersPage()
        } label: {
            SettingsValueLabel("Folders", panelImage: "folder", value: FoldersPage.summary(model.folderServers.count))
        }
        .settingsRow("settings.folders")
    }

    private var searchRow: some View {
        SettingsRootLink {
            Form { SearchSettingsSection() }
                .settingsPage("Search", systemImage: "magnifyingglass")
        } label: {
            Label("Search", panelImage: "magnifyingglass")
        }
        .accessibilityIdentifier("settings.search")
    }

    private var listsRow: some View {
        SettingsRootLink {
            Form { ListsSettingsSection() }
                .settingsPage("Lists", systemImage: "list.bullet")
        } label: {
            Label("Lists", panelImage: "list.bullet")
        }
        .accessibilityIdentifier("settings.lists")
    }

    // Restoring a backup rewrites library choices and settings.
    private var syncPage: some View {
        PINGate(reason: "Enter the parental PIN to change sync or restore a backup.") {
            ICloudSyncView()
        }
    }

    private var syncSection: some View {
        Section(settingsHeader: "Sync and Backup") {
            SettingsRootLink {
                syncPage
            } label: {
                ICloudSyncLabel()
            }
            .accessibilityIdentifier("settings.icloud")
            TrackersSettingsRow()
        }
    }

    private var privacySection: some View {
        Section {
            SettingsRootLink {
                HistoryPrivacyPage()
            } label: {
                Label(HistoryPrivacyPage.title, panelImage: "clock")
            }
            .accessibilityIdentifier("settings.historyPrivacy")
        } header: {
            SettingsHeader("Privacy")
        } footer: {
            SettingsFooter("Clearing history asks first, on its own page.")
        }
    }

    /// Profiles are for a device several people share, so they're off until
    /// this is on (docs/IOS.md, "Profiles"). What it brings comes in under
    /// the switch, never above it, so the page doesn't jump
    /// (docs/DESIGN_GUIDE.md, "Switches add rows below themselves").
    @ViewBuilder
    private var advancedSection: some View {
        Section {
            Toggle(isOn: Binding(get: { model.sharedDevice }, set: { model.setSharedDevice($0) })) {
                Label("Shared Device", panelImage: "person.2")
            }
            .settingsRow("settings.sharedDevice")
            if showsInAppProfiles {
                ProfileSwitchRows()
            }
        } header: {
            SettingsHeader("Advanced")
        } footer: {
            SettingsFooter(model.sharedDevice
                 ? "Each profile keeps its own server logins. Turning this off keeps every profile; the app stays on \(model.activeProfile.name)."
                 : "Gives each person their own progress, favorites, settings and logins, and lets visitors read as a guest.")
        }
        if model.showsProfiles {
            GuestStartSection()
        }
    }

    /// In-app profiles show only with Shared Device on.
    private var showsInAppProfiles: Bool {
        !model.isGuest && model.showsProfiles
    }
}

/// The Settings root in its navigation stack. On an iPhone held open wide,
/// two stacks that meet at the fold: the rows, and the page picked from them,
/// where that page's own links open too. The picked page is the same one
/// either way, so it stays open as the phone folds and turns.
private struct SettingsPanes<Rows: View>: View {
    @ViewBuilder let rows: Rows
    @State private var picked: SettingsRootPage?

    var body: some View {
        if let fold = FoldLine.current, fold.isVertical {
            // The pages' own margins make the gap at the fold (`isFoldHalf`).
            HStack(spacing: 0) {
                // The side bar is past the other half; iOS insets this one for it too.
                NavigationStack { rows.ignoresSafeArea(.container, edges: .trailing) }
                    .environment(\.pickSettingsPage) { picked = $0 }
                NavigationStack {
                    // The rows' grey also behind a page with no background of
                    // its own (the PIN pad), so the halves match at the fold.
                    Group {
                        if let picked { picked.view() } else { ReaderDefaultsView() }
                    }
                    .background(Color(uiColor: .systemGroupedBackground), ignoresSafeAreaEdges: .all)
                }
                .id(picked?.id)
            }
            .environment(\.isFoldHalf, true)
            // Each half is as wide as a phone.
            .environment(\.horizontalSizeClass, .compact)
            // The left half is as wide as the right one, which ends at the side bar.
            .padding(.leading, fold.leadingWidth - fold.trailingWidth)
            .background(Color(uiColor: .systemGroupedBackground), ignoresSafeAreaEdges: .all)
        } else {
            NavigationStack(path: Binding(get: { picked.map { [$0] } ?? [] }, set: { picked = $0.first })) {
                rows.navigationDestination(for: SettingsRootPage.self) { $0.view() }
            }
        }
    }
}

/// A page a row of the Settings root opens.
struct SettingsRootPage: Hashable {
    let id: UUID
    let view: () -> AnyView

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension EnvironmentValues {
    /// Opens a page on the right half (`SettingsPanes`); nil where Settings
    /// is one column.
    @Entry var pickSettingsPage: ((SettingsRootPage) -> Void)?
}

/// A row of the Settings root that opens a page (`SettingsPanes`).
struct SettingsRootLink<Page: View, Row: View>: View {
    @Environment(\.pickSettingsPage) private var pick
    @ViewBuilder let page: () -> Page
    @ViewBuilder let label: () -> Row
    @State private var id = UUID()

    var body: some View {
        if let pick {
            // Not a link: its own stack would show the page for a moment
            // before giving it to the other half.
            Button { pick(SettingsRootPage(id: UUID()) { AnyView(page()) }) } label: {
                HStack {
                    label()
                    Spacer(minLength: Space.s)
                    SettingsChevron(inButton: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            #if targetEnvironment(macCatalyst)
            NavigationLink(value: SettingsRootPage(id: id) { AnyView(page()) }) { label().macLinkArrow() }
                .navigationLinkIndicatorVisibility(.hidden)
            #else
            NavigationLink(value: SettingsRootPage(id: id) { AnyView(page()) }, label: label)
            #endif
        }
    }
}

/// AniList, MyAnimeList and MangaUpdates, per profile (docs/TRACKERS.md).
struct TrackersSettingsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.showsTrackers {
            SettingsRootLink {
                TrackersSettingsView()
            } label: {
                Label(TrackersSettingsView.title, panelImage: "list.bullet")
            }
            .settingsRow("settings.trackers")
        }
    }
}

/// The card at the top of Settings: who's reading, how many servers and
/// series they have, and the way to their profile (name and picture).
private struct ProfileCardRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsRootLink {
            PINGate(reason: "Enter the parental PIN to edit this profile.") {
                ProfileEditorView(editing: model.activeProfile)
            }
        } label: {
            HStack(spacing: Space.m) {
                ProfileAvatarView(profile: model.activeProfile, size: ProfileCardMetrics.avatar)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(model.activeProfile.name)
                        .font(AppFont.ui(.body, weight: .medium))
                        // full-text: long-press menu; the editor shows the name
                        .lineLimit(1)
                        .foregroundStyle(Color(uiColor: .label))
                    Text(subtitle)
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        // full-text: long-press menu
                        .lineLimit(1)
                }
            }
            .padding(.vertical, ProfileCardMetrics.extraPadding)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edit name and picture")
        .fullTextMenu(model.activeProfile.name, subtitle)
        .settingsRow("settings.profileCard")
    }

    /// "2 servers · 248 series"; the series only once every server has
    /// counted its own.
    private var subtitle: String {
        let servers = model.settingsServers.filter { $0.kind != .freeLibrary && $0.kind != .folder }
        var parts = [servers.count == 1 ? "1 server" : "\(servers.count) servers"]
        let totals = servers.map { model.libraryStats(for: $0)?.totalSeries }
        if !servers.isEmpty, totals.allSatisfy({ $0 != nil }) {
            parts.append(LibraryStats.seriesLabel(totals.compactMap { $0 }.reduce(0, +)))
        }
        return parts.joined(separator: " · ")
    }
}

enum ProfileCardMetrics {
    /// The avatar on the Settings profile card (mockup: 44 pt).
    static let avatar: CGFloat = 44
    /// Above and below the card's text, on top of the row's own padding
    /// (mockup: 10 pt, two lines beside a 44 pt avatar).
    static let extraPadding: CGFloat = 2
}

/// Switch Profile (opens "Who's reading?") and Manage Profiles, under the
/// Shared Device switch.
struct ProfileSwitchRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.openProfilePicker()
        } label: {
            HStack(spacing: Space.m) {
                ProfileAvatarView(profile: model.activeProfile, size: Size.avatarRow)
                // A row that opens a picker, not a link: primary name,
                // secondary subtitle (a Form button tints its whole label
                // otherwise).
                VStack(alignment: .leading, spacing: Space.xxs) {
                    // full-text: long-press menu
                    Text(model.activeProfile.name).lineLimit(1).foregroundStyle(Color(uiColor: .label))
                    Text("Switch Profile").font(TextStyle.detail).foregroundStyle(Color(uiColor: .supportingLabel))
                }
            }
        }
        .settingsRow("settings.switchProfile")
        .fullTextMenu(model.activeProfile.name)

        SettingsRootLink {
            ProfilesListView()
        } label: {
            Label("Manage Profiles", panelImage: "person.2")
        }
        .settingsRow("settings.manageProfiles")
    }
}

/// A settings row's label with its value on the trailing line ("Filtered",
/// "1 folder").
struct SettingsValueLabel: View {
    let title: String
    let panelImage: String
    let value: String

    init(_ title: String, panelImage: String, value: String) {
        self.title = title
        self.panelImage = panelImage
        self.value = value
    }

    var body: some View {
        ValueRowStack(spacing: Space.s) {
            Label(title, panelImage: panelImage)
            Spacer(minLength: Space.m)
            Text(value)
                .font(TextStyle.value)
                .foregroundStyle(.secondary)
                .rowLines()
        }
    }
}
