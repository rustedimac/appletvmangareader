import SwiftUI
import MangaCore

/// Settings → Content & PIN: the parental PIN, then what can be seen, as
/// Visible, Not on Home, Blurred, Blurred and Locked or Hidden
/// (`ContentLevel`): the age limit, each server's libraries and
/// categories, then genres and tags (only those of libraries that are
/// imported and not Hidden). One set for every profile on this Apple TV
/// (`ContentRules`); a profile that has servers added for it alone picks
/// "Only <name>'s Servers" to set the genres, tags and age limit there.
/// Opened through `PINGate`, so it asks for the PIN every time.
/// Every change saves right away.
struct ContentSettingsView: View {
    /// "Content & PIN" on Apple TV; iPhone and iPad have no PIN settings.
    #if os(tvOS)
    static let title = "Content & PIN"
    static let symbol = "lock.shield"
    #else
    static let title = "Content Filters"
    static let symbol = "eye.slash"
    #endif

    @Environment(AppModel.self) private var model
    @State private var facets: ContentFacets?
    /// A Blurred and Locked choice waiting for a parental PIN to be set first.
    @State private var pendingLock: PendingLock?
    /// Remove Parental PIN waits for OK: it unlocks every profile.
    @State private var confirmsRemovePIN = false
    @State private var target: Target = .everyone
    #if os(tvOS)
    /// The server whose libraries and categories page is open.
    @State private var categoriesServer: ServerConfig?
    #endif

    /// Which genre, tag and age-limit levels the page edits.
    enum Target: Hashable {
        /// The shared set, for every server everyone can use.
        case everyone
        /// The active profile's own, for servers added for it only.
        case own
    }

    private var profile: Profile { model.activeProfile }
    private var editsOwn: Bool { target == .own && !model.ownServers.isEmpty }
    private var filter: ContentFilter { editsOwn ? model.ownContentFilter : model.contentRules.filter }
    /// The servers whose genres, tags and age limit the page edits: every
    /// shared one, or the profile's own.
    private var scopedServers: [ServerConfig] {
        editsOwn ? model.ownServers : model.servers.filter { !model.state.isPrivate($0.id, to: profile.id) }
    }

    var body: some View {
        Form {
            // The parental PIN is Apple TV only (John 2026-11-29): iPhone
            // and iPad keep the filters but have no PIN setup.
            #if os(tvOS)
            pinSection
            targetSection
            ageSection
            librariesSection
            #else
            // iPhone and iPad (the Look update, mockup frame "Content
            // Filters"): Applies To, Libraries, Age, then the parental PIN
            // rows shown but turned off (John 2026-12-08: no PIN on iPhone
            // and iPad for now; the rows stay, disabled, not removed).
            targetSection
            librariesSection
            ageSection
            disabledPINSection
            #endif
            // Below the libraries: the genres listed come only from the
            // libraries and categories that show.
            listSection(title: "Genres", names: facets?.genres, kind: "genre",
                        level: filter.level(ofGenre:)) { name, level in
                change { $0.setGenre(name, level: level) }
            }
            if let tags = facets?.tags, !tags.isEmpty {
                listSection(title: "Tags", names: tags, kind: "tag", level: filter.level(ofTag:)) { name, level in
                    change { $0.setTag(name, level: level) }
                }
            }
        }
        .settingsPage(ContentSettingsView.title, systemImage: ContentSettingsView.symbol)
        .confirmDestructive("Remove the parental PIN?", isPresented: $confirmsRemovePIN,
                            action: "Remove PIN", actionID: "content.confirmRemovePIN",
                            message: "Every profile opens without it, and Blurred and Locked series open without asking.") {
            model.setParentalPIN(nil)
        }
        .asksForPINBeforeLocking($pendingLock)
        #if os(tvOS)
        .navigationDestination(item: $categoriesServer) { CategoryLevelsView(server: $0) }
        #endif
        // Reloads after a library is imported, Hidden or shown again.
        .task(id: facetKey) {
            facets = nil
            facets = await model.contentFacets(of: scopedServers, keeping: filter)
        }
    }

    /// Applies a genre, tag or age-limit change to the set being edited
    /// now, or, when it locks something and there's no parental PIN yet,
    /// asks for one to be set first.
    private func change(_ apply: @escaping (inout ContentFilter) -> Void) {
        var f = filter
        apply(&f)
        let model = self.model
        let write: () -> Void = editsOwn
            ? { var f = model.ownContentFilter; apply(&f); model.setOwnContentFilter(f) }
            : { var r = model.contentRules; apply(&r.filter); model.setContentRules(r) }
        pendingLock = PendingLock.writeOrWait(write, locking: f.locksAnything && !filter.locksAnything, model: model)
    }

    /// Every server's import choice and library levels, and which set is
    /// edited, so the genre list follows them.
    private var facetKey: String {
        let servers = scopedServers.map {
            "\($0.id.uuidString)=\(AppModel.scopeKey(model.selectedCategories(for: $0)))|\(model.contentFilter(for: $0.id).hiddenCategoryIDs.sorted())"
        }
        return ([editsOwn ? "own" : "everyone"] + servers).joined(separator: ";")
    }

    // MARK: Who it applies to

    @ViewBuilder
    private var targetSection: some View {
        if !model.ownServers.isEmpty {
            Section {
                SettingsPicker("Applies To", selection: $target, options: [Target.everyone, .own],
                               systemImage: "person.2") { $0 == .everyone ? "Every Profile" : "Only \(profile.name)'s Servers" }
                    .accessibilityIdentifier("content.target")
            } footer: {
                SettingsFooter(editsOwn
                     ? "The age limit, genres and tags below apply on the servers added only for \(profile.name)."
                     : "The age limit, genres and tags below apply to every profile on this \(Platform.deviceName), on every server they share. Servers added only for \(profile.name) have their own.")
            }
        }
    }

    // MARK: Libraries and categories

    @ViewBuilder
    private var librariesSection: some View {
        // Every server the profile reads from, shared or its own, whichever
        // set Applies To edits: library levels are per server either way.
        if !model.servers.isEmpty {
            Section {
                ForEach(model.servers) { server in
                    let summary = model.contentRules.categorySummary(server: server.id)
                    #if os(tvOS)
                    // The same value row as the genres below, so the value
                    // sits the same distance from the chevron (the system
                    // link's own chevron pushed it further in).
                    Button {
                        categoriesServer = server
                    } label: {
                        SettingsValueRow(title: server.name, value: summary)
                    }
                    .accessibilityIdentifier("content.categories.\(server.name)")
                    #else
                    NavigationLink {
                        CategoryLevelsView(server: server)
                    } label: {
                        HStack {
                            Text(server.name).lineLimit(1) // full-text: long-press menu
                            Spacer()
                            Text(summary)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("content.categories.\(server.name)")
                    .fullTextMenu(server.name)
                    #endif
                }
            } header: {
                SettingsHeader("Libraries and Categories")
            } footer: {
                SettingsFooter("Set a level for a whole library or category, for every profile that can use the server. Hidden ones' genres and tags leave the lists below.")
            }
        }
    }

    // MARK: PIN

    @ViewBuilder
    private var pinSection: some View {
        Section {
            if model.hasParentalPIN {
                NavigationLink {
                    PINSetupView { model.setParentalPIN($0, kind: $1) }
                } label: {
                    Label("Change Parental PIN", panelImage: "lock.rotation")
                }
                .accessibilityIdentifier("content.changePIN")

                checkRow("Ask for PIN to Open \(profile.name)", isOn: model.requiresPINToOpen(profile.id),
                         id: "content.requirePIN") {
                    model.setRequiresPINToOpen(!model.requiresPINToOpen(profile.id), profile: profile.id)
                }

                Button(role: .destructive) {
                    confirmsRemovePIN = true
                } label: {
                    Label("Remove Parental PIN", panelImage: "lock.open")
                }
                .accessibilityIdentifier("content.removePIN")
            } else {
                NavigationLink {
                    PINSetupView { model.setParentalPIN($0, kind: $1) }
                } label: {
                    Label("Set Parental PIN", panelImage: "lock")
                }
                .accessibilityIdentifier("content.setPIN")
            }
        } header: {
            SettingsHeader("Parental PIN")
        } footer: {
            SettingsFooter(model.hasParentalPIN
                 ? "One PIN for every profile on this \(Platform.deviceName). It's needed to change what any profile can see, its libraries, servers, profiles, or sync. Leave \"Ask for PIN to Open\" off on a child's profile so they can still read."
                 : "Set a parental PIN to stop anyone else changing what profiles on this \(Platform.deviceName) can see. It applies to every profile.")
        }
    }

    #if os(iOS)
    /// The parental PIN rows on iPhone and iPad: shown greyed out as plain
    /// text (nothing to press), never active.
    private var disabledPINSection: some View {
        Section {
            Label("Set Parental PIN", panelImage: "lock")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("content.setPIN")
        } header: {
            SettingsHeader("Parental PIN")
        } footer: {
            SettingsFooter("A parental PIN can't be set on this \(Platform.deviceName). These filters apply as they are.")
        }
    }
    #endif

    // MARK: Age limit

    @ViewBuilder
    private var ageSection: some View {
        if facets?.supportsAgeRating == true || filter.maxAgeRating != nil {
            Section {
                checkRow("No Limit", isOn: filter.maxAgeRating == nil, id: "content.age.none") {
                    change {
                        $0.maxAgeRating = nil
                        $0.hideUnrated = false
                    }
                }
                ForEach(AgeRating.limitChoices) { rating in
                    checkRow("Up to \(rating.title)", isOn: filter.maxAgeRating == rating,
                             id: "content.age.\(rating.rawValue)") {
                        change { $0.maxAgeRating = rating }
                    }
                }
                if filter.maxAgeRating != nil {
                    checkRow(Self.unratedTitle(filter.ageLimitLevel),
                             isOn: filter.hideUnrated, id: "content.age.hideUnrated") {
                        change { $0.hideUnrated.toggle() }
                    }
                    SettingsPicker("Over the Limit", selection: Binding(get: { Self.shown(filter.ageLimitLevel) },
                                                                       set: { level in change { $0.ageLimitLevel = level } }),
                                   options: Self.levelOptions.filter { $0 != .visible }, systemImage: "eye",
                                   footnote: Self.levelFootnote) { $0.title }
                        .accessibilityIdentifier("content.age.level")
                }
            } header: {
                SettingsHeader("Age Limit")
            } footer: {
                SettingsFooter("Uses Kavita and Komga age ratings. Suwayomi, Calibre and OPDS have none, so hide their libraries, categories or genres instead.")
            }
        }
    }

    // MARK: Genres and tags

    /// The levels offered, mildest first. iPhone and iPad have no parental
    /// PIN (John 2026-11-29), so no Blurred and Locked there.
    static var levelOptions: [ContentLevel] {
        #if os(tvOS)
        return ContentLevel.allCases
        #else
        return ContentLevel.allCases.filter { $0 != .blurred }
        #endif
    }

    /// The level a row shows for a saved one. On iPhone and iPad a saved
    /// Blurred and Locked shows as Blurred, which is how it behaves there
    /// (nothing to ask for without a PIN); it's only rewritten when picked.
    static func shown(_ level: ContentLevel) -> ContentLevel {
        #if os(tvOS)
        return level
        #else
        return level == .blurred ? .coverBlurred : level
        #endif
    }

    /// "Also … Series Without a Rating", worded for the level over the limit.
    static func unratedTitle(_ level: ContentLevel) -> String {
        switch level {
        case .offHome: return "Also Keep Unrated Series Off Home"
        case .coverBlurred, .blurred: return "Also Blur Series Without a Rating"
        case .hidden, .visible: return "Also Hide Series Without a Rating"
        }
    }

    /// The Blurred and Locked sentence of a section footer, where offered.
    static var lockedFooterNote: String {
        levelOptions.contains(.blurred) ? " Blurred and Locked: they also need the parental PIN to open." : ""
    }

    /// Where a series at a partial level stays off.
    static let offHomePlaces = Platform.isTV ? "Home and Top Shelf" : "Home"

    /// Under the level choices.
    static var levelFootnote: String {
        let locked = levelOptions.contains(.blurred) ? " Blurred and Locked: also asks for the parental PIN to open." : ""
        return "Not on Home: left off \(offHomePlaces), still in Library, Search and Favorites. Blurred: the same, with a blurred cover; opens without a PIN.\(locked) Hidden: gone everywhere."
    }

    @ViewBuilder
    private func listSection(title: String, names: [String]?, kind: String, level: @escaping (String) -> ContentLevel,
                             set: @escaping (String, ContentLevel) -> Void) -> some View {
        Section {
            if let names {
                if names.isEmpty {
                    Text("The ticked libraries and categories don't list any \(kind)s.").foregroundStyle(.secondary)
                }
                ForEach(names, id: \.self) { name in
                    SettingsPicker(name, selection: Binding(get: { Self.shown(level(name)) }, set: { set(name, $0) }),
                                   options: Self.levelOptions, systemImage: "eye",
                                   footnote: Self.levelFootnote) { $0.title }
                        .accessibilityIdentifier("content.\(kind).\(name)")
                }
            } else {
                HStack {
                    Text("Loading \(kind)s…").foregroundStyle(.secondary)
                    Spacer()
                    ProgressView()
                }
            }
        } header: {
            SettingsHeader(title)
        } footer: {
            SettingsFooter("Not on Home: series with this \(kind) stay off \(Self.offHomePlaces) and show everywhere else. Blurred: the same, with a blurred cover.\(Self.lockedFooterNote) Hidden: they disappear everywhere. A series with several \(kind)s takes the strictest. New \(kind)s start Visible. Only \(kind)s from libraries that show are listed.")
        }
    }

    private func checkRow(_ title: String, isOn: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).choiceTitleStyle()
                Spacer()
                if isOn { Image(panelName: "checkmark").checkMarkStyle(true) }
            }
        }
        .accessibilityIdentifier(id)
        .accessibilityValue(isOn ? "on" : "off")
    }
}

/// A Blurred and Locked choice. It needs a parental PIN (it's what opening
/// such a series asks for), so without one the choice waits until a PIN is
/// set. Blurred (cover only) and Not on Home need none.
struct PendingLock {
    let write: () -> Void

    /// Writes a change right away, or returns it to wait for a PIN when it
    /// locks something and there's none yet. iPhone and iPad have no PIN
    /// setup and no Blurred and Locked choice, so nothing waits there.
    @MainActor
    static func writeOrWait(_ write: @escaping () -> Void, locking: Bool, model: AppModel) -> PendingLock? {
        if Platform.isTV, locking, !model.hasParentalPIN { return PendingLock(write: write) }
        write()
        return nil
    }
}

extension View {
    /// Asks to set a parental PIN while `pending` waits for one, then
    /// writes it. Setting a PIN is Apple TV only (John 2026-11-29).
    @ViewBuilder
    func asksForPINBeforeLocking(_ pending: Binding<PendingLock?>) -> some View {
        #if os(tvOS)
        modifier(PINBeforeLocking(pending: pending))
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct PINBeforeLocking: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var pending: PendingLock?
    @State private var setsPIN = false

    func body(content: Content) -> some View {
        content
            .alert("Set a Parental PIN First", isPresented: Binding(get: { pending != nil && !setsPIN },
                                                                     // The buttons decide what happens next.
                                                                     set: { _ in })) {
                Button("Set Parental PIN") { setsPIN = true }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: {
                Text("Blurred and Locked series ask for the parental PIN to open, so set one before locking anything. Blurred alone needs no PIN.")
            }
            .navigationDestination(isPresented: $setsPIN) {
                PINSetupView { pin, kind in
                    guard model.setParentalPIN(pin, kind: kind) else { return false }
                    pending?.write()
                    pending = nil
                    return true
                }
            }
            .onChange(of: setsPIN) { _, showing in if !showing { pending = nil } }
    }
}
#endif
