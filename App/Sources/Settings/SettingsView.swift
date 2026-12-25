import SwiftUI
import MangaCore

/// Settings tab: who's reading, their servers, and their reader defaults.
/// iPhone and iPad have their own root (`IOSSettingsRoot`, the Look
/// update's groups); Apple TV keeps the form below.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        #if os(iOS)
        IOSSettingsRoot()
        #else
        tvBody
        #endif
    }

    private var tvBody: some View {
        NavigationStack {
            Form {
                if model.isGuest {
                    GuestSessionSection()
                } else if model.perAppleTVUser {
                    AppleTVUserSection()
                }

                Section(settingsHeader: showsProfileRowsFirst ? "Profile" : "Reading") { // rows-above-ok: tvOS only; iPhone and iPad show them under Shared Device
                    if showsProfileRowsFirst { // rows-above-ok: tvOS only; iPhone and iPad show them under Shared Device
                        profileRows
                    }

                    NavigationLink {
                        ReaderDefaultsView()
                    } label: {
                        Label("Default Reader Settings", panelImage: "book")
                    }
                    .accessibilityIdentifier("settings.readerDefaults")

                    // A guest keeps the host's filter and can't change it.
                    if !model.isGuest {
                        NavigationLink {
                            PINGate(reason: "Enter the parental PIN to change what this profile can see.") {
                                ContentSettingsView()
                            }
                        } label: {
                            // One line: the name, and "Filtered" only while a
                            // filter is on. Nothing when everything is shown
                            // (John, 2026-12-14: "Everything shown" beside it
                            // pushed the name onto two lines).
                            HStack {
                                Group {
                                    #if os(tvOS)
                                    Label(ContentSettingsView.title, panelImage: model.hasParentalPIN ? "lock.fill" : "lock.open")
                                    #else
                                    // No PIN settings on iPhone and iPad: the filters only.
                                    Label(ContentSettingsView.title, panelImage: "eye.slash")
                                    #endif
                                }
                                .layoutPriority(1)
                                Spacer(minLength: Space.s)
                                if model.hasContentFilter {
                                    Text("Filtered")
                                        .font(TextStyle.detail)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("settings.content")

                        // No admin to unlock it: an administrator login for a
                        // Kavita or Komga server resets it (docs/PIN_AND_AGE_GATING.md).
                        if model.hasParentalPIN {
                            NavigationLink {
                                ResetParentalPINView()
                            } label: {
                                Label("Forgot Parental PIN?", panelImage: "questionmark.circle")
                            }
                            .accessibilityIdentifier("settings.forgotPIN")
                        }
                    }

                    NavigationLink {
                        BrowseSettingsView()
                    } label: {
                        Label("Customize Home", panelImage: "rectangle.grid.1x2")
                    }
                    .accessibilityIdentifier("settings.customizeHome")

                    NavigationLink {
                        LibraryDefaultsView()
                    } label: {
                        Label("Library Defaults", panelImage: "square.grid.3x3")
                    }
                    .accessibilityIdentifier("settings.libraryDefaults")

                    // The remote's help page; touch controls are on screen.
                    #if os(tvOS)
                    NavigationLink {
                        ControlsHelpView()
                    } label: {
                        Label("Remote and Controller", panelImage: "appletvremote.gen4")
                    }
                    .accessibilityIdentifier("settings.controls")
                    #endif
                }

                // A guest can't change servers, logins, sync or backups.
                if !model.isGuest {
                    ownerSections
                }

                // This device's look; guests may change it too.
                DisplaySection()

                Section {
                    // Each step of loading Home, timed (`HomeLoadLogView`).
                    NavigationLink {
                        HomeLoadLogView()
                    } label: {
                        Label("Home Loading", panelImage: "list.bullet")
                    }
                    .accessibilityIdentifier("settings.homeLoading")
                    #if os(tvOS)
                    // Focus moves and frame gaps in poster grids (`GridFocusLogView`).
                    NavigationLink {
                        GridFocusLogView()
                    } label: {
                        Label("Grid Focus", panelImage: "list.bullet")
                    }
                    .accessibilityIdentifier("settings.gridFocus")
                    #endif
                } header: {
                    SettingsHeader("Diagnostics")
                } footer: {
                    SettingsFooter("Home Loading lists how long each server and row took. Grid Focus records moves in poster grids.")
                }

                // Credits for everything the app uses from others
                // (docs/CREDITS.md), for guests too.
                Section(settingsHeader: "About") {
                    NavigationLink {
                        AcknowledgementsView()
                    } label: {
                        Label("Acknowledgements", panelImage: "info.circle")
                    }
                    .accessibilityIdentifier("settings.acknowledgements")
                }

                // Which build this is, last on the page (John, 2026-11-29).
                Section {} footer: {
                    SettingsFooter(AppVersionLabel.text(info: Bundle.main.infoDictionary))
                        .font(TextStyle.detail)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        #if os(iOS)
                        .textSelection(.enabled)
                        #endif
                        .accessibilityIdentifier("settings.version")
                }
            }
            .settingsPage("Settings", systemImage: "gearshape")
            .tabRootTitle()
        }
        .resetsNavigationWhenLeft()
    }

    @ViewBuilder
    private var ownerSections: some View {
        ServersSection()

        HistorySettingsSection()

        SearchSettingsSection()

        ListsSettingsSection()

        Section(settingsHeader: "Sync and Backup") {
            NavigationLink {
                // Restoring a backup rewrites library choices and settings.
                PINGate(reason: "Enter the parental PIN to change sync or restore a backup.") {
                    ICloudSyncView()
                }
            } label: {
                ICloudSyncLabel()
            }
            .accessibilityIdentifier("settings.icloud")
            // AniList, MyAnimeList, MangaUpdates, Kitsu and Hardcover, per profile
            // (docs/TRACKERS.md).
            if model.showsTrackers {
                NavigationLink {
                    TrackersSettingsView()
                } label: {
                    Label(TrackersSettingsView.title, panelImage: "chart.line.uptrend.xyaxis")
                }
                .accessibilityIdentifier("settings.trackers")
            }
        }

        // A visitor on a device that's one person's can just be handed it.
        // iPhone, iPad and Mac show it under Shared Device instead, so
        // turning that on adds nothing above the switch.
        #if os(tvOS)
        if model.showsProfiles { // rows-above-ok: tvOS only; iPhone and iPad show them under Shared Device
            GuestStartSection()
        }
        #endif
    }

    /// The active profile (opens the picker) and Manage Profiles. On tvOS
    /// the first rows of the page; on iPhone, iPad and Mac under the Shared
    /// Device switch, the only thing that brings them.
    @ViewBuilder
    private var profileRows: some View {
        Button {
            model.openProfilePicker()
        } label: {
            HStack(spacing: Space.m) {
                ProfileAvatarView(profile: model.activeProfile, size: Size.avatarRow)
                // A row that opens a picker, not a link: primary
                // name, secondary subtitle (a Form button tints
                // its whole label accent blue otherwise).
                VStack(alignment: .leading, spacing: Space.xxs) {
                    #if os(tvOS)
                    Text(model.activeProfile.name).fullTextOnFocus(1)
                    Text("Switch Profile").font(TextStyle.detail).foregroundStyle(.secondary)
                    #else
                    Text(model.activeProfile.name).fullTextOnFocus(1).foregroundStyle(Color(uiColor: .label))
                    Text("Switch Profile").font(TextStyle.detail).foregroundStyle(Color(uiColor: .secondaryLabel))
                    #endif
                }
            }
        }
        .accessibilityIdentifier("settings.switchProfile")
        .fullTextMenu(model.activeProfile.name)

        NavigationLink {
            ProfilesListView()
        } label: {
            Label("Manage Profiles", panelImage: "person.2")
        }
        .accessibilityIdentifier("settings.manageProfiles")
    }

    /// In-app profiles are the fallback when there are no Apple TV users.
    /// With Apple TV users they only show for older state that already has
    /// several profiles.
    /// On iPhone, iPad and Mac they show only with Shared Device on.
    private var showsInAppProfiles: Bool {
        !model.isGuest && model.showsProfiles && (!model.perAppleTVUser || model.state.profiles.count > 1)
    }

    /// tvOS opens the page with the profile. iPhone, iPad and Mac show it
    /// under the Shared Device switch instead, so the first section keeps
    /// its "Reading" header and rows whatever the switch says.
    private var showsProfileRowsFirst: Bool {
        #if os(tvOS)
        showsInAppProfiles
        #else
        false
        #endif
    }
}

/// Settings' "Servers" section: every server this profile can use (each
/// opens its editor, where it can be removed), Add Server and the Free
/// Library. Also the whole of the Library tab's Servers page
/// (`ServersPage`), so both stay one list.
struct ServersSection: View {
    @Environment(AppModel.self) private var model

    /// tvOS: with profiles. iPhone, iPad and Mac say it under Shared Device,
    /// which sits below this section: a footer that came and went here would
    /// move the switch (docs/DESIGN_GUIDE.md, "Switches add rows below
    /// themselves").
    private var showsLoginsFooter: Bool {
        #if os(tvOS)
        model.showsProfiles
        #else
        false
        #endif
    }

    var body: some View {
        Section {
            // Every server this profile can use, turned off or not.
            ForEach(model.settingsServers) { server in
                NavigationLink {
                    PINGate(reason: "Enter the parental PIN to change servers.") {
                        if server.kind == .freeLibrary {
                            FreeLibrarySettingsView(server: server)
                        } else {
                            ServerEditorView(editing: server)
                        }
                    }
                } label: {
                    ServerRow(server: server, issue: model.serverIssue(for: server), syncs: model.syncsProgress(to: server.id),
                              credential: model.credential(for: server),
                              pickedCount: model.selectedCategories(for: server)?.count,
                              turnedOff: model.isServerTurnedOff(server))
                }
                .accessibilityIdentifier("settings.server.\(server.name)")
            }
            NavigationLink {
                PINGate(reason: "Enter the parental PIN to add a server.") {
                    ServerEditorView(editing: nil)
                }
            } label: {
                Label("Add Server", panelImage: "plus")
            }
            .accessibilityIdentifier("settings.addServer")
            if !model.state.hasFreeLibrary {
                Button {
                    model.restoreFreeLibrary()
                } label: {
                    RowActionLabel("Add the Free Library", systemImage: FreeLibrarySymbol.name)
                }
                .accessibilityIdentifier("settings.addFreeLibrary")
            }
        } header: {
            SettingsHeader("Servers")
        } footer: {
            if model.settingsServers.isEmpty {
                SettingsFooter("Add a Kavita or Suwayomi server to start reading.")
            } else if showsLoginsFooter {
                SettingsFooter("Logins are saved separately for each profile.")
            }
        }
    }
}

/// The Library tab's add/remove servers page: the same list as Settings'
/// Servers section, one tap from the server list (John, 2026-12-01).
struct ServersPage: View {
    var body: some View {
        Form {
            ServersSection()
        }
        .settingsPage("Servers", systemImage: "server.rack")
    }
}

private struct ServerRow: View {
    private var subtitle: String {
        if server.kind == .freeLibrary { return "Public-domain classics and Pepper&Carrot · No setup" }
        var parts = [server.kind.displayName, server.baseURL.host ?? server.baseURL.absoluteString]
        if server.hasAlternateAddresses { parts.append("\(server.addresses.count) addresses") }
        if let pickedCount {
            let noun = pickedCount == 1 ? server.kind.singularCategoryNoun
                                        : server.kind.categoryNoun.lowercased()
            parts.append("\(pickedCount) \(noun) picked")
        }
        return parts.joined(separator: " · ")
    }

    let server: ServerConfig
    /// Why its series aren't showing (Home leaves it out).
    let issue: ServerIssue?
    let syncs: Bool
    let credential: ServerCredential?
    /// How many libraries/categories are imported, or nil for all.
    let pickedCount: Int?
    /// The active profile turned this server off.
    var turnedOff = false

    /// One line each when everything fits beside the status (iPad, most
    /// iPhone rows). When it doesn't, the status moves under the subtitle
    /// so the server name keeps the full width and nothing truncates
    /// ("suwayomi.ho…" beside "Can't connect" on iPhone, John 2026-12-01).
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) {
                withIcon { titleBlock }
                Spacer(minLength: Space.m)
                status(alignment: .trailing)
            }
            HStack(spacing: Space.m) {
                withIcon {
                    VStack(alignment: .leading, spacing: 4) {
                        titleBlock
                        status(alignment: .leading)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// The server's symbol before its text. On iPhone and iPad a `Label`,
    /// so the name starts on the same text line as the rows around it
    /// (Add Server, Customize Home); a fixed-width icon put it 6 pt further
    /// right.
    @ViewBuilder
    private func withIcon<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        #if os(tvOS)
        HStack(spacing: Space.m) {
            Image(panelName: server.kind.symbolName)
                .frame(width: Size.avatarRow)
            content()
        }
        #else
        Label {
            content()
        } icon: {
            // The tint, like every other Settings row icon.
            Image(panelName: server.kind.symbolName)
        }
        #endif
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: Space.s) {
                // full-text: opens the server editor (Name field)
                Text(server.name).fullTextOnFocus(2)
                ServerScopeBadge(server: server, evenWithoutProfiles: true)
                if turnedOff { ServerTurnedOffBadge() }
            }
            Text(subtitle)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
        }
    }

    /// The trailing value ("john", "Can't connect") in `TextStyle.value`,
    /// like the other rows' trailing values; the local-progress note under
    /// it in `detail`.
    private func status(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            if let issue {
                ServerIssueLabel(issue: issue, font: TextStyle.value)
            } else if server.kind.requiresLogin && credential == nil {
                Text(server.kind == .kavita ? "Not signed in" : "No login").font(TextStyle.value).foregroundStyle(AppColor.errorText)
            } else if let user = credential?.username {
                // Signed in: green, like other good statuses (John, 2026-12-06).
                Text(user).font(TextStyle.value).foregroundStyle(AppColor.successText)
            }
            if !syncs && server.kind != .freeLibrary {
                Text("Progress saved locally").font(TextStyle.detail).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.serverStatus.\(server.name)")
    }
}

/// Settings > History and Stats: opens Clear History & Stats
/// (`ClearHistoryView`) and Reading Goals (`ReadingGoalsView`, behind the
/// `statsGoals` gate), on iPhone and iPad Export Reading Log
/// and Export Finished Books (`CSVExportRow`), then Show Stats and Pause Stats
/// (`StatsPreferences`) for this profile. Not offered to a guest (whose
/// reading is never kept anyway).
struct HistorySettingsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess

    #if os(iOS)
    private static let exportNote = " StoryGraph can import Finished Books."
    #else
    private static let exportNote = ""
    #endif

    var body: some View {
        Section {
            NavigationLink {
                ClearHistoryView()
            } label: {
                Label("Clear History & Stats", panelImage: "clock.arrow.circlepath")
            }
            .accessibilityIdentifier("settings.clearHistory")
            if featureAccess.isUnlocked(.statsGoals) {
                NavigationLink {
                    ReadingGoalsView()
                } label: {
                    Label("Reading Goals", panelImage: "target")
                }
                .accessibilityIdentifier("settings.readingGoals")
            }
            #if os(iOS)
            // CSV files through the export sheet; Apple TV has none.
            CSVExportRow(name: "Reading Log", id: "settings.exportReadingLog") {
                model.state.readingLogCSV(profile: model.activeProfile.id, gates: model.contentGates)
            }
            CSVExportRow(name: "Finished Books", id: "settings.exportFinishedBooks") {
                model.state.finishedBooksCSV(profile: model.activeProfile.id, gates: model.contentGates)
            }
            #endif
            Toggle("Show Stats", isOn: Binding(get: { !model.statsPreferences.hidesSection },
                                               set: { model.statsPreferences.hidesSection = !$0 }))
                .accessibilityIdentifier("settings.showStats")
            Toggle("Pause Stats", isOn: Binding(get: { model.statsPreferences.pausesRecording },
                                                set: { model.statsPreferences.pausesRecording = $0 }))
                .accessibilityIdentifier("settings.pauseStats")
        } header: {
            SettingsHeader("History and Stats")
        } footer: {
            SettingsFooter("Pause Stats still keeps your place.\(Self.exportNote)")
        }
    }
}

/// Settings > Search, for this profile: results By Server (a shelf per
/// server, the default) or Merged (one list), and whether the recent
/// searches are kept (off also clears them). Not offered to a guest, who
/// keeps no recents.
struct SearchSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            SettingsPicker("Results", selection: Binding(get: { model.searchPreferences.mergesServers },
                                                         set: { model.setMergesSearchResults($0) }),
                           options: [false, true], systemImage: "square.stack") { $0 ? "Merged" : "By Server" }
                .accessibilityIdentifier("settings.searchResults")
            Toggle("Keep Recent Searches", isOn: Binding(get: { model.searchPreferences.keepsRecents },
                                                         set: { model.setKeepsRecentSearches($0) }))
                .accessibilityIdentifier("settings.keepRecentSearches")
            #if os(iOS)
            NavigationLink {
                SearchFiltersPage()
            } label: {
                Text("Search Filters")
            }
            .accessibilityIdentifier("settings.searchFilters")
            #endif
        } header: {
            SettingsHeader("Search")
        } footer: {
            SettingsFooter("Merged shows every server's results in one list. Turning recent searches off clears them.")
        }
    }
}

/// Settings > Lists, for this profile: the sort of lists that don't pick
/// their own (Sort, then Order for a sort with a direction) and whether
/// Start Reading passes over finished series. A list's page overrides
/// each (its Sort menu and More > Start Reading, both with Use Default).
/// Then Ask to Add to Favorites (`listFavoriteOffer`).
struct ListsSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sort = model.listDefaultSort
        Section {
            SettingsPicker("Sort", selection: Binding(get: { sort.key }, set: { key in
                guard key != model.listDefaultSort.key else { return }
                model.setListDefaultSort(key == .random ? .shuffled()
                                         : ReadingListSort(key: key, ascending: key.defaultAscending))
            }), options: ReadingListSortKey.offered(smart: false), systemImage: "arrow.up.arrow.down") {
                $0.title(smart: false)
            }
            .accessibilityIdentifier("settings.lists.sort")
            if sort.key.hasDirection {
                SettingsPicker("Order", selection: Binding(get: { sort.ascending }, set: { ascending in
                    let current = model.listDefaultSort
                    model.setListDefaultSort(ReadingListSort(key: current.key, ascending: ascending))
                }), options: [true, false], systemImage: "list.number") {
                    ReadingListSort(key: sort.key, ascending: $0).directionLabel ?? ""
                }
                .accessibilityIdentifier("settings.lists.order")
            }
            Toggle("Start Reading Skips Finished Series",
                   isOn: Binding(get: { model.listDefaultSkipsFinished }, set: { model.setListDefaultSkipsFinished($0) }))
                .accessibilityIdentifier("settings.lists.skipsFinished")
            SettingsPicker("Move to Next Series", selection: Binding(get: { model.listDefaultMoveOnAfter },
                                                                     set: { model.setListDefaultMoveOnAfter($0) }),
                           options: [ListMoveOn.afterLastChapter] + ListMoveOn.choices, systemImage: "forward.end") {
                ListMoveOn.label($0)
            }
            .accessibilityIdentifier("settings.lists.moveOnAfter")
        } header: {
            SettingsHeader("Lists")
        } footer: {
            SettingsFooter("A list can set its own on its page. Smart lists start with Favorited, newest first.")
        }
        Section {
            Toggle("Ask to Add to Favorites",
                   isOn: Binding(get: { model.listOffersFavorites }, set: { model.setListOffersFavorites($0) }))
                .accessibilityIdentifier("settings.lists.offersFavorites")
        } header: {
            SettingsHeader("Adding to a List")
        } footer: {
            SettingsFooter("Asks when a series you add to a list isn't a favorite.")
        }
    }
}

/// Settings > Display > Appearance: Automatic follows the device's Light or
/// Dark setting; Light and Dark keep the app on one. Moving Backdrop: the
/// series page's blurred cover drifts slowly (`SeriesBackdropMotion`).
/// Settings of this device (not per profile), so guests may change them too.
struct DisplaySection: View {
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.standard
    @AppStorage(SeriesBackdropMotion.storageKey) private var backdropMoves = SeriesBackdropMotion.standard
    #if os(iOS)
    @AppStorage(ReaderScreenSleep.storageKey) private var keepScreenOn = ReaderScreenSleep.standard
    #endif

    var body: some View {
        Section {
            SettingsPicker("Appearance", selection: $appearance, options: AppAppearance.allCases,
                           systemImage: "circle.lefthalf.filled",
                           footnote: Self.note) { $0.title }
                .accessibilityIdentifier("settings.appearance")
            // No icon: the Appearance row above shows none, so the two
            // labels start on the same line.
            Toggle("Moving Backdrop", isOn: $backdropMoves)
            .accessibilityIdentifier("settings.backdropMotion")
            #if os(iOS)
            SettingsPicker("Keep Screen On", selection: $keepScreenOn, options: ReaderScreenSleep.allCases,
                           systemImage: "sun.max") { $0.title }
                .accessibilityIdentifier("settings.keepScreenOn")
            #endif
        } header: {
            // The Mac's Settings window shows this page under the same title.
            if !Platform.isMac { SettingsHeader("Display") }
        } footer: {
            #if os(iOS)
            SettingsFooter(Self.note + " " + Self.backdropNote + " " + Self.screenNote)
            #else
            SettingsFooter(Self.backdropNote)
            #endif
        }
    }

    #if os(iOS)
    private static let screenNote = "Keep Screen On: how long a reader keeps the screen from dimming after your last touch or page turn. Auto-scroll and Read Aloud keep it on while they play."
    private static let backdropNote = "Moving Backdrop drifts the cover behind a series page. Reduce Motion and Low Power Mode stop it."
    #else
    private static let backdropNote = "Moving Backdrop drifts the cover behind a series page. Reduce Motion stops it."
    #endif

    /// Under the choices on Apple TV (the panel), under the row on iPhone
    /// and iPad (the pop-up menu has no room for a note).
    private static let note = "Automatic follows this \(Platform.deviceName)'s Light or Dark setting."
}

#if os(iOS)
/// Settings > Annotation Gestures: replays the demo shown on the first
/// Annotate (`AnnotationGestureDemo`).
struct AnnotationGesturesRow: View {
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            // Reads as a row that opens a page (mockup frame "Settings"):
            // primary text and a chevron, not a tinted action.
            HStack {
                Label {
                    Text("Annotation Gestures").foregroundStyle(Color(uiColor: .label))
                } icon: {
                    Image(panelName: "pencil.tip.crop.circle").foregroundStyle(.tint)
                }
                Spacer(minLength: Space.m)
                // A button tints its label: the chevron keeps the
                // disclosure grey of every other row.
                SettingsChevron(inButton: true)
            }
        }
        .accessibilityIdentifier("settings.annotationGestures")
        .fullScreenCover(isPresented: $showing) {
            AnnotationGestureDemo { showing = false }
                .presentationBackground(.clear)
        }
    }
}
#endif
