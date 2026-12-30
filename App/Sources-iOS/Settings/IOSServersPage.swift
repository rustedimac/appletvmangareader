import SwiftUI
import MangaCore

/// Settings > Servers on iPhone and iPad (the Look update, mockup frame
/// "Servers page"; John 2026-12-04: servers on their own page, each showing
/// whether it can be reached rather than who is signed in, and a pointer to
/// Tailscale for reading away from home). The Library tab's server button
/// opens the same page. Folders have their own page (`FoldersPage`).
struct IOSServersPage: View {
    @Environment(AppModel.self) private var model
    #if targetEnvironment(macCatalyst)
    @State private var removing: ServerConfig?
    #endif

    var body: some View {
        Form {
            Section {
                ForEach(model.remoteServers) { server in
                    SettingsLink {
                        ServerSettingsGate(server: server)
                    } label: {
                        IOSServerRow(server: server, status: model.connectionStatus(for: server),
                                     seriesCount: model.libraryStats(for: server)?.totalSeries,
                                     syncs: model.syncsProgress(to: server.id))
                    }
                    .accessibilityIdentifier("settings.server.\(server.name)")
                    #if targetEnvironment(macCatalyst)
                    .contextMenu { MacServerMenuItems(server: server, removing: $removing) }
                    #endif
                }
                if !Platform.isMac { addRows }
            } footer: {
                if model.remoteServers.isEmpty {
                    SettingsFooter("Add a Kavita, Komga or Suwayomi server to start reading.")
                } else if !Platform.isMac {
                    SettingsFooter("Pull down to check again.")
                }
            }

            if Platform.isMac { Section { addRows } }

            // Only while a server can't be reached: then it's needed.
            if let away = model.remoteServers.first(where: { model.connectionStatus(for: $0).cantConnect }) {
                AwayFromHomeNote(serverName: away.name)
            }
            #if targetEnvironment(macCatalyst)
            Section { TrackersSettingsRow() }
            #endif
        }
        .refreshable { await model.reloadHome() }
        #if targetEnvironment(macCatalyst)
        // A saved server's login counts for all of them: "Connected" went until
        // Home loaded again, which is in another window. Its own task: leaving this
        // page doesn't stop it, Home has let go of its own load for it.
        .task(id: model.contentKey) { if !model.home.isLoaded(model.contentKey) { Task { await model.reloadHome() } } }
        .confirmRemoval(of: removing, isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }))
        #endif
        .settingsPage("Servers", systemImage: "server.rack")
    }

    @ViewBuilder private var addRows: some View {
        #if targetEnvironment(macCatalyst)
        // As "+" in the sidebar: one half filled in stays, whichever opened it.
        Button { MacServerSettings.shared.request = .init(addsServer: true) } label: { RowActionLabel("Add Server…", systemImage: "plus") }
            .settingsRow("settings.addServer")
        #else
        SettingsLink(isAction: true) {
            AddServerPage()
        } label: {
            RowActionLabel("Add Server", systemImage: "plus")
        }
        .settingsRow("settings.addServer")
        #endif
        if !model.state.hasFreeLibrary {
            Button {
                model.restoreFreeLibrary()
            } label: {
                RowActionLabel("Add the Free Library", systemImage: FreeLibrarySymbol.name)
            }
            .settingsRow("settings.addFreeLibrary")
        }
    }
}

struct AddServerPage: View {
    var body: some View {
        PINGate(reason: "Enter the parental PIN to add a server.") { ServerEditorView(editing: nil) }
    }
}

/// One server: its kind's glyph, name and what it holds, and on the
/// trailing line whether it answers ("Connected", "Can't connect"), with a
/// dot so the state never rests on the word's colour alone.
private struct IOSServerRow: View {
    let server: ServerConfig
    let status: ServerConnectionStatus
    let seriesCount: Int?
    let syncs: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                // Words only, each on its own line, as on the Library's cards.
                VStack(alignment: .leading, spacing: Space.xs) {
                    name
                    statusLabel
                    subtitleText
                    badges
                }
            } else {
                Label {
                    // Inside the label, so the room is measured past the glyph.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.m) {
                            titleBlock
                            Spacer(minLength: Space.m)
                            statusLabel
                        }
                        // A long name keeps the width; the status goes under it.
                        VStack(alignment: .leading, spacing: Space.xs) {
                            titleBlock
                            statusLabel
                        }
                    }
                } icon: {
                    Image(panelName: server.kind.symbolName)
                        .foregroundStyle(.tint)
                }
            }
        }
        .padding(.vertical, Platform.isMac ? Space.xs : 0)
        .accessibilityElement(children: .combine)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) {
                    name
                    badges
                }
                VStack(alignment: .leading, spacing: Space.xxs) {
                    name
                    HStack(spacing: Space.m) { badges }
                }
            }
            subtitleText
        }
    }

    private var name: some View {
        Text(server.name)
            .font(AppFont.ui(.body, weight: .medium))
            // full-text: opens the server editor (Name field)
            .lineLimit(textSize.isAccessibilitySize ? nil : 2)
    }

    private var subtitleText: some View {
        Text(subtitle)
            .font(TextStyle.fineDetail)
            .foregroundStyle(.secondary)
    }

    private var badges: some View {
        Group {
            ServerScopeBadge(server: server, evenWithoutProfiles: true)
            if status == .turnedOff { ServerTurnedOffBadge() }
        }
        .labelStyle(ServerStatusLabelStyle())
    }

    /// "Kavita · 212 series"; the address until the count is known.
    private var subtitle: String {
        if server.kind == .freeLibrary { return "Public-domain classics · No setup" }
        var parts = [server.kind.displayName]
        if let seriesCount {
            parts.append(LibraryStats.seriesLabel(seriesCount))
        } else {
            parts.append(server.baseURL.host ?? server.baseURL.absoluteString)
        }
        if !syncs { parts.append("Progress on this \(Platform.deviceName)") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch status {
        case .connected:
            // The Free Library is built in: nothing to connect to.
            if server.kind != .freeLibrary {
                StatusDotLabel("Connected", dot: .green, text: AppColor.successText)
            }
        case .problem(let issue):
            if issue.kind == .hiddenByFilters {
                ServerIssueLabel(issue: issue, font: TextStyle.detail).labelStyle(ServerStatusLabelStyle())
            } else {
                StatusDotLabel(issue.title, dot: .red, text: AppColor.errorText)
            }
        case .notSignedIn:
            StatusDotLabel("Sign-in needed", dot: .red, text: AppColor.errorText)
        case .checking, .turnedOff:
            EmptyView()
        }
    }
}

/// "● Connected": a small dot, then the word. The largest text drops the dot,
/// so the words start with the name and may take a second line.
private struct StatusDotLabel: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    let dot: Color
    let text: Color

    init(_ title: String, dot: Color, text: Color) {
        self.title = title
        self.dot = dot
        self.text = text
    }

    var body: some View {
        HStack(spacing: Space.s) {
            if !textSize.isAccessibilitySize {
                Circle()
                    .fill(dot)
                    .frame(width: StatusDotMetrics.size, height: StatusDotMetrics.size)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(TextStyle.detail)
                .foregroundStyle(text)
                // full-text: short fixed status words; VoiceOver reads them whole
                .lineLimit(textSize.isAccessibilitySize ? nil : 1)
        }
    }
}

enum StatusDotMetrics {
    static let size: CGFloat = 8
}

/// The Settings row's value: "● 1 of 2 reachable", the dot red while one
/// can't be reached.
struct ServersSummaryValue: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.s) {
            if model.settingsServers.contains(where: { model.connectionStatus(for: $0).needsAttention && $0.kind != .folder }) {
                Circle()
                    .fill(.red)
                    .frame(width: StatusDotMetrics.size, height: StatusDotMetrics.size)
                    .accessibilityHidden(true)
            }
            Text(model.serversSummary)
                .font(TextStyle.value)
                .foregroundStyle(.secondary)
                .rowLines()
        }
    }
}

/// Under the server list while a server can't be reached: a quiet note
/// that a home server answers only at home, and the way to Tailscale.
private struct AwayFromHomeNote: View {
    let serverName: String

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .top, spacing: Space.m) {
                    Image(panelName: "info.circle")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("\(serverName) is on your home network")
                            .font(AppFont.ui(.body, weight: .medium))
                        Text("It can't be reached from here. Tailscale is a free app that lets this \(Platform.deviceName) reach your servers from anywhere, without changing your router.")
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                SettingsLink(isAction: true) {
                    AwayFromHomeView()
                } label: {
                    Text("How to Set Up Tailscale")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .accessibilityIdentifier("settings.servers.awayFromHome")
            }
            .padding(.vertical, Space.xs)
            #if targetEnvironment(macCatalyst)
            // On the whole row: a search lights that up, not the button in it.
            .modifier(MacSettingsRow(row: "settings.servers.awayFromHome"))
            #endif
        } header: {
            SettingsHeader("Away from Home?")
        } footer: {
            SettingsFooter("You only need this for reading outside your home.")
        }
    }
}

/// Servers > How to Set Up Tailscale: why a home server stops answering
/// outside the home network, and Tailscale as one way to reach it (John,
/// 2026-12-04). Help only: the app changes nothing on the network.
struct AwayFromHomeView: View {
    static let tailscaleAddress = "tailscale.com/download"

    var body: some View {
        Form {
            Section {
                Text("A Kavita or Suwayomi server at home usually answers only on your home network. Away from home, on mobile data or someone else's Wi-Fi, the app can't reach it at its home address.")
            } header: {
                SettingsHeader("Why a Server Can't Be Reached")
            }
            Section {
                Text("Tailscale is an app that puts your devices on one private network, wherever they are. Install it on the computer that runs your server and on this \(Platform.deviceName), and sign in to both with the same account. Your server then has a Tailscale address that works at home and away.")
                Text("In this app, open the server in Servers and add that address under its addresses. The app uses whichever address answers.")
                if let url = URL(string: "https://\(Self.tailscaleAddress)") {
                    Link(destination: url) {
                        Label("Get Tailscale", panelImage: "arrow.up.right.square")
                    }
                    .accessibilityIdentifier("settings.servers.awayFromHome.tailscale")
                }
            } header: {
                SettingsHeader("One Way: Tailscale")
            } footer: {
                SettingsFooter("Tailscale is a separate service and isn't part of this app. Other ways work too, such as a VPN into your home network or a reverse proxy.")
            }
        }
        .settingsPage("Reading Away from Home", systemImage: "house")
    }
}

extension AppModel {
    /// Servers the Servers page lists: everything but folders, which have
    /// their own page.
    var remoteServers: [ServerConfig] {
        settingsServers.filter { $0.kind != .folder }
    }

    /// Folders of books (Files, WebDAV, SMB) this profile can use.
    var folderServers: [ServerConfig] {
        settingsServers.filter { $0.kind == .folder }
    }
}
