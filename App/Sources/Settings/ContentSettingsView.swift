import SwiftUI
import MangaCore

/// Settings → Content & PIN, for the active profile: the profile's PIN, an
/// age limit, which libraries/categories each server imports, then each
/// genre's and tag's level, Visible, Blurred or Hidden (only those of the
/// ticked libraries and categories).
/// Opened through `PINGate`, so a profile with a PIN asks for it every time.
/// Every change saves right away.
struct ContentSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var facets: ContentFacets?
    /// A Blurred choice waiting for a parental PIN to be set first.
    @State private var pendingBlur: PendingBlur?
    @State private var setsPINForBlur = false

    /// Blurred needs a parental PIN (it's what opening a Blurred series
    /// asks for), so without one the choice waits until a PIN is set.
    private struct PendingBlur: Identifiable {
        let id = UUID()
        let apply: (inout ContentFilter) -> Void
    }

    private var profile: Profile { model.activeProfile }
    private var filter: ContentFilter { model.contentFilter }

    var body: some View {
        Form {
            pinSection
            ageSection
            librariesSection
            // Below the libraries: the genres listed come only from the
            // libraries and categories ticked there.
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
        .settingsPage("Content & PIN", systemImage: "lock.shield")
        .alert("Set a Parental PIN First", isPresented: Binding(get: { pendingBlur != nil && !setsPINForBlur },
                                                                 // The buttons decide what happens next.
                                                                 set: { _ in })) {
            Button("Set Parental PIN") { setsPINForBlur = true }
            Button("Cancel", role: .cancel) { pendingBlur = nil }
        } message: {
            Text("Blurred series ask for the parental PIN to open, so set one before blurring anything.")
        }
        .navigationDestination(isPresented: $setsPINForBlur) {
            PINSetupView { pin in
                model.setParentalPIN(pin)
                if let pending = pendingBlur {
                    var f = model.contentFilter
                    pending.apply(&f)
                    model.setContentFilter(f)
                }
                pendingBlur = nil
            }
        }
        .onChange(of: setsPINForBlur) { _, showing in if !showing { pendingBlur = nil } }
        // Reloads after a library or category is ticked or unticked.
        .task(id: scopeKey) { facets = await model.contentFacets() }
    }

    /// Applies a change now, or, when it blurs something and there's no
    /// parental PIN yet, asks for one to be set first.
    private func change(_ apply: @escaping (inout ContentFilter) -> Void) {
        var f = filter
        apply(&f)
        if f.blursAnything && !filter.blursAnything && !model.hasParentalPIN {
            pendingBlur = PendingBlur(apply: apply)
            return
        }
        model.setContentFilter(f)
    }

    /// Every server's import selection, so the genre list follows it.
    private var scopeKey: String {
        model.servers.map { "\($0.id.uuidString)=\(AppModel.scopeKey(model.selectedCategories(for: $0)))" }
            .joined(separator: ";")
    }

    // MARK: Libraries and categories

    @ViewBuilder
    private var librariesSection: some View {
        if !model.servers.isEmpty {
            Section {
                ForEach(model.servers) { server in
                    NavigationLink {
                        CategorySelectionView(server: server)
                    } label: {
                        HStack {
                            Text(server.name)
                            Spacer()
                            Text(model.selectedCategories(for: server).map { "\($0.count) picked" } ?? "All")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("content.categories.\(server.name)")
                }
            } header: {
                SettingsHeader("Libraries and Categories")
            } footer: {
                Text("Untick a library or category to hide all of it from \(profile.name). Its genres and tags then leave the lists below.")
            }
        }
    }

    // MARK: PIN

    @ViewBuilder
    private var pinSection: some View {
        Section {
            if model.hasParentalPIN {
                NavigationLink {
                    PINSetupView { model.setParentalPIN($0) }
                } label: {
                    Label("Change Parental PIN", systemImage: "lock.rotation")
                }
                .accessibilityIdentifier("content.changePIN")

                checkRow("Ask for PIN to Open \(profile.name)", isOn: model.requiresPINToOpen(profile.id),
                         id: "content.requirePIN") {
                    model.setRequiresPINToOpen(!model.requiresPINToOpen(profile.id), profile: profile.id)
                }

                Button(role: .destructive) {
                    model.setParentalPIN(nil)
                } label: {
                    Label("Remove Parental PIN", systemImage: "lock.open")
                }
                .accessibilityIdentifier("content.removePIN")
            } else {
                NavigationLink {
                    PINSetupView { model.setParentalPIN($0) }
                } label: {
                    Label("Set Parental PIN", systemImage: "lock")
                }
                .accessibilityIdentifier("content.setPIN")
            }
        } header: {
            SettingsHeader("Parental PIN")
        } footer: {
            Text(model.hasParentalPIN
                 ? "One PIN for every profile on this \(Platform.deviceName). It's needed to change what any profile can see, its libraries, servers, profiles, or sync. Leave \"Ask for PIN to Open\" off on a child's profile so they can still read."
                 : "Set a parental PIN to stop anyone else changing what profiles on this \(Platform.deviceName) can see. It applies to every profile.")
        }
    }

    // MARK: Age limit

    @ViewBuilder
    private var ageSection: some View {
        if facets?.supportsAgeRating == true || filter.maxAgeRating != nil {
            Section {
                checkRow("No Limit", isOn: filter.maxAgeRating == nil, id: "content.age.none") {
                    var f = filter
                    f.maxAgeRating = nil
                    f.hideUnrated = false
                    model.setContentFilter(f)
                }
                ForEach(AgeRating.limitChoices) { rating in
                    checkRow("Up to \(rating.title)", isOn: filter.maxAgeRating == rating,
                             id: "content.age.\(rating.rawValue)") {
                        var f = filter
                        f.maxAgeRating = rating
                        model.setContentFilter(f)
                    }
                }
                if filter.maxAgeRating != nil {
                    let blurs = filter.ageLimitLevel == .blurred
                    checkRow(blurs ? "Also Blur Series Without a Rating" : "Also Hide Series Without a Rating",
                             isOn: filter.hideUnrated, id: "content.age.hideUnrated") {
                        var f = filter
                        f.hideUnrated.toggle()
                        model.setContentFilter(f)
                    }
                    SettingsPicker("Over the Limit", selection: Binding(get: { filter.ageLimitLevel },
                                                                       set: { level in change { $0.ageLimitLevel = level } }),
                                   options: [ContentLevel.blurred, .hidden], systemImage: "eye",
                                   footnote: Self.levelFootnote) { $0.title }
                        .accessibilityIdentifier("content.age.level")
                }
            } header: {
                SettingsHeader("Age Limit")
            } footer: {
                Text("Uses Kavita and Komga age ratings. Suwayomi, Calibre and OPDS have none, so hide their libraries, categories or genres instead.")
            }
        }
    }

    // MARK: Genres and tags

    /// Under the Visible / Blurred / Hidden choices.
    static let levelFootnote = "Blurred: listed in Library, Search and Favorites with its title and a blurred cover, and opening it asks for the parental PIN. Never on Home or Top Shelf. Hidden: gone everywhere."

    @ViewBuilder
    private func listSection(title: String, names: [String]?, kind: String, level: @escaping (String) -> ContentLevel,
                             set: @escaping (String, ContentLevel) -> Void) -> some View {
        Section {
            if let names {
                if names.isEmpty {
                    Text("The ticked libraries and categories don't list any \(kind)s.").foregroundStyle(.secondary)
                }
                ForEach(names, id: \.self) { name in
                    SettingsPicker(name, selection: Binding(get: { level(name) }, set: { set(name, $0) }),
                                   options: ContentLevel.allCases, systemImage: "eye",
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
            Text("Hidden: series with this \(kind) disappear everywhere. Blurred: they stay in Library, Search and Favorites with a blurred cover and need the parental PIN to open, but never show on Home or Top Shelf. A series with several \(kind)s takes the strictest. Only \(kind)s from the libraries and categories ticked above are listed.")
        }
    }

    private func checkRow(_ title: String, isOn: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if isOn { Image(systemName: "checkmark").checkMarkStyle(true) }
            }
        }
        .accessibilityIdentifier(id)
        .accessibilityValue(isOn ? "on" : "off")
    }
}
