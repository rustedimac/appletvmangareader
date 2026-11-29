import SwiftUI
import MangaCore

/// Settings → Content & PIN, for the active profile: the profile's PIN, an
/// age limit, which libraries/categories each server imports, then hidden
/// genres and tags (only those of the ticked libraries and categories).
/// Opened through `PINGate`, so a profile with a PIN asks for it every time.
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

    private var profile: Profile { model.activeProfile }
    private var filter: ContentFilter { model.contentFilter }

    var body: some View {
        Form {
            // The parental PIN is Apple TV only (John 2026-11-29): iPhone
            // and iPad keep the filters but have no PIN setup.
            #if os(tvOS)
            pinSection
            #endif
            ageSection
            librariesSection
            // Below the libraries: the genres listed come only from the
            // libraries and categories ticked there.
            listSection(title: "Hidden Genres", names: facets?.genres, kind: "genre",
                        isHidden: filter.isGenreHidden) { name, hidden in
                var f = filter
                f.setGenre(name, hidden: hidden)
                model.setContentFilter(f)
            }
            if let tags = facets?.tags, !tags.isEmpty {
                listSection(title: "Hidden Tags", names: tags, kind: "tag", isHidden: filter.isTagHidden) { name, hidden in
                    var f = filter
                    f.setTag(name, hidden: hidden)
                    model.setContentFilter(f)
                }
            }
        }
        .settingsPage(ContentSettingsView.title, systemImage: ContentSettingsView.symbol)
        // Reloads after a library or category is ticked or unticked.
        .task(id: scopeKey) { facets = await model.contentFacets() }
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
                            Text(server.name).lineLimit(1)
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
                    PINSetupView { model.setParentalPIN($0, kind: $1) }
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
                    PINSetupView { model.setParentalPIN($0, kind: $1) }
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
                    checkRow("Also Hide Series Without a Rating", isOn: filter.hideUnrated, id: "content.age.hideUnrated") {
                        var f = filter
                        f.hideUnrated.toggle()
                        model.setContentFilter(f)
                    }
                }
            } header: {
                SettingsHeader("Age Limit")
            } footer: {
                Text("Uses Kavita and Komga age ratings. Suwayomi, Calibre and OPDS have none, so hide their libraries, categories or genres instead.")
            }
        }
    }

    // MARK: Genres and tags

    @ViewBuilder
    private func listSection(title: String, names: [String]?, kind: String, isHidden: @escaping (String) -> Bool,
                             set: @escaping (String, Bool) -> Void) -> some View {
        Section {
            if let names {
                if names.isEmpty {
                    Text("The ticked libraries and categories don't list any \(kind)s.").foregroundStyle(.secondary)
                }
                ForEach(names, id: \.self) { name in
                    let hidden = isHidden(name)
                    Button {
                        set(name, !hidden)
                    } label: {
                        HStack {
                            Text(name)
                            Spacer()
                            Image(systemName: hidden ? "eye.slash.fill" : "eye")
                                .foregroundStyle(hidden ? Color.red : .secondary)
                        }
                    }
                    .accessibilityIdentifier("content.\(kind).\(name)")
                    .accessibilityValue(hidden ? "hidden" : "shown")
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
            Text("Series with a hidden \(kind) disappear from Home, Library, Search and Favorites. Only \(kind)s from the libraries and categories ticked above are listed.")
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
