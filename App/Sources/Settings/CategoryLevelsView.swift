import SwiftUI
import MangaCore

/// Settings → Content & PIN → a server: each Kavita, Komga, Calibre or OPDS
/// library, Free Library collection or Suwayomi category has a
/// `ContentLevel` (`ContentRules.categoryLevels`). One set for every
/// profile on this Apple TV; a server added for one profile only is that
/// profile's anyway. Anything new on the server starts Visible.
///
/// A second section marks each one Adult (`ContentRules.adultCategories`):
/// its series count as X18+ for every profile's age limit and never show
/// on the Top Shelf, for untagged adult libraries.
///
/// A third section sets each one Not Tracked (`ContentRules
/// .untrackedCategories`): reading there adds nothing to Stats or History,
/// never marks a chapter read on its own, sends no progress to the server
/// and stays out of Continue Reading; the page is still kept on this
/// device. Separate from the level, so a library can be Blurred and Not
/// Tracked. Its first switch sets the whole server Not Tracked
/// (`ContentRules.isServerUntracked`) and hides the others while it's on.
///
/// Opened from Content & PIN and from the Library tab's picker of what to
/// import (`CategorySelectionView`), both behind the parental PIN. Each
/// profile's own choice of what to import (Library tab) still applies on
/// top: a library has to be imported and not Hidden to show.
struct CategoryLevelsView: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig

    /// A Blurred and Locked choice waiting for a parental PIN to be set first.
    @State private var pendingLock: PendingLock?
    @State private var categories: [MangaCategory]?
    @State private var error: String?

    private var rules: ContentRules { model.contentRules }

    var body: some View {
        Form {
            Section {
                if let categories {
                    if categories.isEmpty {
                        Text("This server has no \(noun) your account can see.").foregroundStyle(.secondary)
                    }
                    ForEach(categories) { category in
                        SettingsPicker(category.name,
                                       selection: Binding(get: { ContentSettingsView.shown(rules.level(ofCategory: category.id, server: server.id)) },
                                                          set: { level in
                                                              change { $0.setLevel(level, category: category.id, server: server.id) }
                                                          }),
                                       options: ContentSettingsView.levelOptions, systemImage: "eye",
                                       footnote: ContentSettingsView.levelFootnote) { $0.title }
                            .accessibilityIdentifier("content.category.\(category.id)")
                    }
                } else if let error {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Couldn't load \(noun)")
                        Text(error).font(TextStyle.detail).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    Button("Try Again") { Task { await load() } }
                        .accessibilityIdentifier("content.categories.retry")
                } else {
                    HStack {
                        Text("Loading \(noun)…").foregroundStyle(.secondary)
                        Spacer()
                        ProgressView()
                    }
                }
            } header: {
                SettingsHeader(server.kind.categoryNoun)
            } footer: {
                SettingsFooter(footer)
            }

            if let categories, !categories.isEmpty {
                Section {
                    ForEach(categories) { category in
                        Toggle(category.name, isOn: Binding(
                            get: { rules.isAdult(category: category.id, server: server.id) },
                            set: { on in change { $0.setAdult(on, category: category.id, server: server.id) } }))
                            .accessibilityIdentifier("content.adult.\(category.id)")
                    }
                } header: {
                    SettingsHeader("Adult")
                } footer: {
                    SettingsFooter(adultFooter)
                }
            }

            // Shown before the list loads too: the whole-server switch
            // needs no list. Its rows come and go below it.
            Section {
                Toggle("Everything on This Server", isOn: Binding(
                    get: { rules.isServerUntracked(server.id) },
                    set: { on in change { $0.setServerUntracked(on, server: server.id) } }))
                    .accessibilityIdentifier("content.untracked.server")
                if !rules.isServerUntracked(server.id), let categories {
                    ForEach(categories) { category in
                        Toggle(category.name, isOn: Binding(
                            get: { rules.isUntracked(category: category.id, server: server.id) },
                            set: { on in change { $0.setUntracked(on, category: category.id, server: server.id) } }))
                            .accessibilityIdentifier("content.untracked.\(category.id)")
                    }
                }
            } header: {
                SettingsHeader("Not Tracked")
            } footer: {
                SettingsFooter(untrackedFooter)
            }
        }
        .settingsPage("\(server.name) Content Filters", systemImage: "eye")
        .asksForPINBeforeLocking($pendingLock)
        .task { if categories == nil { await load() } }
    }

    /// Applies a change, or asks for a PIN first when it locks something
    /// and there's no PIN yet.
    private func change(_ apply: @escaping (inout ContentRules) -> Void) {
        var changed = rules
        apply(&changed)
        let model = self.model
        pendingLock = PendingLock.writeOrWait({
            var r = model.contentRules
            apply(&r)
            model.setContentRules(r)
        }, locking: Self.locks(changed) && !Self.locks(rules), model: model)
    }

    private static func locks(_ rules: ContentRules) -> Bool {
        rules.categoryLevels.values.contains { $0.values.contains(.blurred) }
    }

    private var noun: String { server.kind.categoryNoun.lowercased() }

    private var footer: String {
        let who = server.isShared ? "every profile" : (model.state.profiles.first { $0.id == server.onlyForProfileID }?.name ?? "this profile")
        let locked = ContentSettingsView.lockedFooterNote
        return "Applies to \(who). Not on Home: its series stay off \(ContentSettingsView.offHomePlaces) and show everywhere else. Blurred: the same, with blurred covers.\(locked) Hidden: gone everywhere, and its genres leave the lists in \(ContentSettingsView.title). New \(noun) start Visible."
    }

    private var adultFooter: String {
        "Everything in these \(noun) counts as rated X18+, whatever its own rating: a profile's age limit hides or blurs it, and it never shows on the Top Shelf, whoever is reading. Use it for \(noun) of adult books that have no age rating."
    }

    private var untrackedFooter: String {
        "Reading on this server, or only in the \(noun) you switch on, isn't counted in Stats or History, never marks a chapter read unless you mark it, doesn't send progress to the server and stays out of Continue Reading. The page you're on is still kept on this device."
    }

    private func load() async {
        error = nil
        do {
            categories = try await model.availableCategories(server, credential: model.credential(for: server))
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

extension ContentRules {
    /// "2 hidden, 1 blurred, 1 not on Home" for one server's row in
    /// Content & PIN, or "All Visible".
    func categorySummary(server: UUID) -> String {
        let levels = self.levels(server: server).values
        let hidden = levels.filter { $0 == .hidden }.count, blurred = levels.filter(\.blursCover).count
        let offHome = levels.filter { $0 == .offHome }.count
        var parts: [String] = []
        if hidden > 0 { parts.append("\(hidden) hidden") }
        if blurred > 0 { parts.append("\(blurred) blurred") }
        if offHome > 0 { parts.append("\(offHome) not on Home") }
        let adult = adultCategoryIDs(server: server).count
        if adult > 0 { parts.append("\(adult) adult") }
        let untracked = untrackedCategoryIDs(server: server).subtracting([Self.wholeServerID]).count
        if isServerUntracked(server) { parts.append("server not tracked") }
        else if untracked > 0 { parts.append("\(untracked) not tracked") }
        return parts.isEmpty ? "All Visible" : parts.joined(separator: ", ")
    }
}
