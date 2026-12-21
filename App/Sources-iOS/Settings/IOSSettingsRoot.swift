import SwiftUI
import MangaCore

/// The Settings tab on iPhone and iPad (the Look update, John 2026-12-07;
/// mockup sheet frames "Settings", "iPad · Settings"). No title: the
/// profile card is the top of the screen and the selected tab names it.
/// Then every row the app has, in groups: Reading, Library (servers,
/// folders and downloads, each on its own page), Sync and Backup, Privacy,
/// Display and Advanced. Poster and Look Up switches stay in Customize Home
/// and Default Reader Settings, so nothing is said twice. iPad shows the
/// same rows on the readable column.
///
/// Apple TV keeps its own form (`SettingsView`).
struct IOSSettingsRoot: View {
    @Environment(AppModel.self) private var model
    @AppStorage(FrameMeter.defaultsKey) private var showsFrameMeter = false

    var body: some View {
        NavigationStack {
            Form {
                if model.isGuest {
                    GuestSessionSection()
                } else {
                    Section {
                        ProfileCardRow()
                    }
                }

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

                // Every how-to in one place (John 2026-12-08): the
                // annotation gestures and reading away from home.
                Section(settingsHeader: "Help") {
                    NavigationLink {
                        GuidesPage()
                    } label: {
                        Label("Guides", panelImage: "questionmark.circle")
                    }
                    .accessibilityIdentifier("settings.guides")
                }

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
                    NavigationLink {
                        HomeLoadLogView()
                    } label: {
                        Label("Home Loading", panelImage: "list.bullet")
                    }
                    .accessibilityIdentifier("settings.homeLoading")
                } header: {
                    SettingsHeader("Diagnostics")
                } footer: {
                    SettingsFooter(FrameMeter.isAvailable
                        ? "Frame Rate Meter shows the frame rate and any stutter at the top of the vertical reader while it scrolls. Home Loading lists how long each server and row took to load."
                        : "Home Loading lists how long each server and row took to load.")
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
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("settings.version")
                }
            }
            .settingsPage("Settings", systemImage: "gearshape")
            .tabRootTitle()
        }
        .resetsNavigationWhenLeft()
    }

    // MARK: Groups

    private var readingSection: some View {
        Section(settingsHeader: "Reading") {
            NavigationLink {
                ReaderDefaultsView()
            } label: {
                Label("Default Reader Settings", panelImage: "book")
            }
            .accessibilityIdentifier("settings.readerDefaults")

            NavigationLink {
                BrowseSettingsView()
            } label: {
                Label("Customize Home", panelImage: "house")
            }
            .accessibilityIdentifier("settings.customizeHome")

            NavigationLink {
                LibraryDefaultsView()
            } label: {
                Label("Library Defaults", panelImage: "square.grid.3x3")
            }
            .accessibilityIdentifier("settings.libraryDefaults")

            // A guest keeps the host's filter and can't change it.
            if !model.isGuest {
                NavigationLink {
                    PINGate(reason: "Enter the parental PIN to change what this profile can see.") {
                        ContentSettingsView()
                    }
                } label: {
                    SettingsValueLabel(ContentSettingsView.title, panelImage: "eye",
                                       value: model.hasContentFilter ? "Filtered" : "None")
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

        }
    }

    private var librarySection: some View {
        Section(settingsHeader: "Library") {
            NavigationLink {
                IOSServersPage()
            } label: {
                HStack {
                    Label("Servers", panelImage: "server.rack")
                    Spacer(minLength: Space.m)
                    ServersSummaryValue()
                }
            }
            .accessibilityIdentifier("settings.servers")

            NavigationLink {
                FoldersPage()
            } label: {
                SettingsValueLabel("Folders", panelImage: "folder", value: FoldersPage.summary(model.folderServers.count))
            }
            .accessibilityIdentifier("settings.folders")

            // Offline downloads, on their own page.
            DownloadSettingsRow()

            // New chapters of favorites, on its own page.
            NotificationSettingsRow()

            // Search results and recent searches, and the Lists defaults,
            // each on a page of its own so the root stays one row each.
            NavigationLink {
                Form { SearchSettingsSection() }
                    .settingsPage("Search", systemImage: "magnifyingglass")
            } label: {
                Label("Search", panelImage: "magnifyingglass")
            }
            .accessibilityIdentifier("settings.search")

            NavigationLink {
                Form { ListsSettingsSection() }
                    .settingsPage("Lists", systemImage: "list.bullet")
            } label: {
                Label("Lists", panelImage: "list.bullet")
            }
            .accessibilityIdentifier("settings.lists")
        }
    }

    private var syncSection: some View {
        Section(settingsHeader: "Sync and Backup") {
            NavigationLink {
                // Restoring a backup rewrites library choices and settings.
                PINGate(reason: "Enter the parental PIN to change sync or restore a backup.") {
                    ICloudSyncView()
                }
            } label: {
                Label("iCloud Sync and Backup", panelImage: "icloud")
            }
            .accessibilityIdentifier("settings.icloud")
            // AniList and MyAnimeList, per profile; only in builds with
            // their client ids (docs/TRACKERS.md).
            if model.showsTrackers {
                NavigationLink {
                    TrackersSettingsView()
                } label: {
                    Label(TrackersSettingsView.title, panelImage: "list.bullet")
                }
                .accessibilityIdentifier("settings.trackers")
            }
        }
    }

    private var privacySection: some View {
        Section {
            NavigationLink {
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
            .accessibilityIdentifier("settings.sharedDevice")
            if showsInAppProfiles {
                ProfileSwitchRows()
            }
        } header: {
            SettingsHeader("Advanced")
        } footer: {
            SettingsFooter(model.sharedDevice
                 ? "Profiles and Read as Guest are on, for a \(Platform.deviceName) several people use. Each profile keeps its own server logins. Turning this off keeps every profile; the app stays on \(model.activeProfile.name)."
                 : "Turn on if several people read on this \(Platform.deviceName): each gets a profile with their own progress, favorites, settings and server logins, and visitors can read as a guest. Profiles you already have come back.")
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

/// The card at the top of Settings: who's reading, how many servers and
/// series they have, and the way to their profile (name and picture).
private struct ProfileCardRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationLink {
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
        .accessibilityIdentifier("settings.profileCard")
    }

    /// "2 servers · 248 series"; the series only once every server has
    /// counted its own.
    private var subtitle: String {
        let servers = model.settingsServers.filter { $0.kind != .freeLibrary && $0.kind != .folder }
        var parts = [servers.count == 1 ? "1 server" : "\(servers.count) servers"]
        let totals = servers.map { model.libraryStats(for: $0)?.totalSeries }
        if !servers.isEmpty, totals.allSatisfy({ $0 != nil }) {
            parts.append("\(totals.compactMap { $0 }.reduce(0, +)) series")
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
                    Text("Switch Profile").font(TextStyle.detail).foregroundStyle(Color(uiColor: .secondaryLabel))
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
        HStack {
            Label(title, panelImage: panelImage)
            Spacer(minLength: Space.m)
            Text(value)
                .font(TextStyle.value)
                .foregroundStyle(.secondary)
                // full-text: the page it opens shows the whole setting
                .lineLimit(1)
        }
    }
}
