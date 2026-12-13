import SwiftUI
import MangaCore

/// The first-run welcome, shown instead of the tabs while the active
/// profile has nothing to read (`AppModel.showsWelcome`). It offers the Free
/// Library's collections with a few already ticked, a way to add a server,
/// and a way to restore a backup. As soon as a server is saved, a backup
/// brings something back, or "Start Reading" is pressed, Home takes over.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @State private var catalog = FreeLibraryCatalog.bundled
    /// Nil until the person changes a tick; then their choice.
    @State private var picked: Set<String>?

    enum Route: Hashable {
        case addServer, backup

        var action: Welcome.Action {
            switch self {
            case .addServer: return .addServer
            case .backup: return .restoreBackup
            }
        }
    }

    /// "Welcome to ato。": the mark alone reads better here (John,
    /// 2026-12-07); VoiceOver says "Welcome to Ato Reader".
    static let title = "Welcome to \(AppName.mark)"

    static let explanation = """
        Read from your own Kavita, Komga, Suwayomi or OPDS server, or start right away with the Free Library: \
        public-domain classics and the Pepper&Carrot webcomic, free to read with no setup.
        """

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    #if os(iOS)
                    // iPhone/iPad: the title is part of the page, centered
                    // under the emblem and wrapping onto a second line, the
                    // way system welcome screens look. No navigation title:
                    // a large one was cut off (the old name was cut to "Welcome to Manga Re…") and
                    // then turned into a separate bar on scroll (John,
                    // 2026-11-28).
                    VStack(spacing: Space.m) {
                        WelcomeEmblem()
                            .accessibilityHidden(true)
                        Text(Self.title)
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(AppName.spoken(Self.title))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("welcome.title")
                        explanation
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, heroTopPadding)
                    .listRowBackground(Color.clear)
                    #else
                    explanation
                    #endif
                }

                Section {
                    ForEach(choices) { choice in
                        row(choice)
                    }
                } header: {
                    SettingsHeader(collectionsHeader)
                } footer: {
                    SettingsFooter(selection.isEmpty
                         ? "Pick at least one collection, or add your own server below."
                         : "Change these any time in Settings → Free Library.")
                }

                Section {
                    Button {
                        model.finishWelcome(collections: selection, allCollections: Set(choices.map(\.id)))
                    } label: {
                        Label("Start Reading", panelImage: "book")
                    }
                    .disabled(selection.isEmpty)
                    .accessibilityIdentifier("welcome.start")
                }

                Section(settingsHeader: "Other Ways to Start") {
                    NavigationLink(value: Route.addServer) {
                        Label("Add a Kavita, Komga, Suwayomi or OPDS Server", panelImage: "server.rack")
                    }
                    .accessibilityIdentifier("welcome.addServer")
                    NavigationLink(value: Route.backup) {
                        Label("Restore from a Backup", panelImage: "arrow.counterclockwise.icloud")
                    }
                    .accessibilityIdentifier("welcome.restore")
                }
            }
            #if os(iOS)
            .formStyle(.grouped)
            // Centered: there is no navigation title to line up with, and a
            // leading column left a third of a 13-inch iPad empty.
            .centeredFormColumn()
            .toolbar(.hidden, for: .navigationBar)
            #else
            .settingsPage(Self.title) { WelcomeEmblem() }
            #endif
            // Apple TV: Back on this first page does nothing, so it never
            // leaves the app (John 2026-12-09); the remote's Home Screen
            // button still does. Add a Server and Restore keep their own
            // Back to this page.
            .onRemoteExit {}
            .navigationDestination(for: Route.self) { route in
                // Both change the whole household, so with a parental PIN
                // they ask for it, as Settings does (`Welcome.Action`): a
                // new child profile limited to the Free Library sees this
                // page too. With no PIN, `PINGate` opens straight away.
                PINGate(reason: route.action.pinReason) {
                    switch route {
                    case .addServer: ServerEditorView(editing: nil)
                    case .backup:
                        #if os(tvOS)
                        WiFiBackupView()
                        #else
                        FilesBackupView()
                        #endif
                    }
                }
            }
        }
        .onChange(of: path.isEmpty) { _, isEmpty in model.isBusyInWelcome = !isEmpty }
        .onDisappear { model.isBusyInWelcome = false }
        .task {
            // UI tests stay on the bundled catalog, offline.
            guard !UITestingSeed.isUITesting else { return }
            catalog = await FreeLibraryStore.shared.catalog(transport: model.transport)
        }
    }

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// More room above the emblem on a big screen (regular width and
    /// height: an iPad held either way), so the page doesn't hug the top of
    /// a 13-inch display.
    private var heroTopPadding: CGFloat {
        sizeClass == .regular && verticalSizeClass == .regular ? Space.xxl * 2 : Space.l
    }
    #endif

    /// Plain text on the page, not a row: no platter, so it doesn't read as
    /// a button (DESIGN_GUIDE "Information isn't focusable"). Default insets
    /// keep it lined up with the header and row text below.
    private var explanation: some View {
        Text(Self.explanation)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, Space.s)
            .listRowBackground(Color.clear)
            .focusable(false)
            .accessibilityIdentifier("welcome.explanation")
    }

    private var choices: [Welcome.Choice] { Welcome.choices(from: catalog) }

    private var selection: Set<String> {
        picked ?? Welcome.initialSelection(model.state, profile: model.activeProfile.id, choices: choices)
    }

    private var collectionsHeader: String {
        model.showsProfiles && model.state.profiles.count > 1
            ? "Free Library Collections for \(model.activeProfile.name)"
            : "Free Library Collections"
    }

    private func row(_ choice: Welcome.Choice) -> some View {
        let isOn = selection.contains(choice.id)
        return Button {
            var s = selection
            if isOn { s.remove(choice.id) } else { s.insert(choice.id) }
            picked = s
        } label: {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(choice.name)
                    if !choice.summary.isEmpty {
                        Text(choice.summary)
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                    }
                    Text(choice.detail)
                        .font(TextStyle.fineDetail)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Space.m)
                Image(panelName: isOn ? "checkmark.circle.fill" : "circle") // option-chip-ok: full-width checklist row
                    .checkMarkStyle(isOn)
            }
            .padding(.vertical, Space.xs)
        }
        #if os(iOS)
        // A Button in a form tints its whole label; this is a checklist row,
        // so names read as normal text and only the check mark is colored.
        .tint(Color.primary)
        #endif
        .accessibilityIdentifier("welcome.collection.\(choice.id)")
        .accessibilityValue(isOn ? "on" : "off")
    }
}

/// The welcome's hero art, drawn in code (no cover art from any real book):
/// three fanned pages in the accent color with a stack of books on the
/// front one.
private struct WelcomeEmblem: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// iPad (regular width) draws the emblem a third larger so it holds its
    /// own beside the wider column (John, 2026-11-29: it looked small on a
    /// 13-inch iPad). iPhone keeps 72 pt.
    private var height: CGFloat { Size.heroSymbol * (sizeClass == .regular ? 1 : 0.75) }
    #else
    private let height = Size.heroSymbol * 0.75
    #endif
    private var width: CGFloat { height * 0.7 }

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                let step = CGFloat(i - 1)
                RoundedRectangle(cornerRadius: Radius.card)
                    .fill(Color.accentColor.opacity(0.35 + 0.3 * Double(i)))
                    .frame(width: width, height: height)
                    .overlay {
                        if i == 2 {
                            Image(panelName: "books.vertical.fill")
                                .resizable()
                                .scaledToFit()
                                .frame(width: width * 0.55)
                                .foregroundStyle(.white)
                        }
                    }
                    .rotationEffect(.degrees(Double(step) * 12), anchor: .bottom)
                    .offset(x: step * width * 0.45)
            }
        }
        .frame(height: height)
    }
}
