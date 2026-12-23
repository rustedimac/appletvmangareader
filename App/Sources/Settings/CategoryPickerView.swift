import SwiftUI
import MangaCore

/// Loading the server's libraries/categories for the "import" checklist.
enum CategoryLoad: Equatable {
    case idle
    case loading
    case loaded(CategorySelection)
    case failed(String)

    var selection: CategorySelection? {
        if case .loaded(let s) = self { return s }
        return nil
    }
}

/// Checklist rows for a server's Kavita libraries or Suwayomi categories.
/// Used inline in the server editor and on `CategorySelectionView`.
struct CategoryChecklist: View {
    let kind: ServerKind
    @Binding var load: CategoryLoad
    var retry: () -> Void

    var body: some View {
        switch load {
        case .idle:
            EmptyView()
        case .loading:
            HStack {
                Text("Loading \(kind.categoryNoun.lowercased())…").foregroundStyle(.secondary)
                Spacer()
                ProgressView()
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Couldn't load \(kind.categoryNoun.lowercased())")
                Text(message).font(TextStyle.detail).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Button("Try Again", action: retry)
                .accessibilityIdentifier("categories.retry")
        case .loaded(let selection):
            if selection.available.isEmpty {
                Text("This server has no \(kind.categoryNoun.lowercased()) your account can see.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(selection.available) { category in
                    let isOn = selection.isSelected(category.id)
                    Button {
                        var s = selection
                        s.toggle(category.id)
                        load = .loaded(s)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(category.name)
                                if let note = Self.note(for: category, kind: kind) {
                                    Text(note).font(TextStyle.detail).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(panelName: isOn ? "checkmark.circle.fill" : "circle") // option-chip-ok: full-width checklist row
                                .checkMarkStyle(isOn)
                        }
                    }
                    .accessibilityIdentifier("categories.item.\(category.id)")
                    .accessibilityValue(isOn ? "on" : "off")
                }
                if selection.available.count > 1 {
                    Button(selection.allSelected ? "Select None" : "Select All") {
                        var s = selection
                        if s.allSelected { s.selectNone() } else { s.selectAll() }
                        load = .loaded(s)
                    }
                    .accessibilityIdentifier("categories.toggleAll")
                }
            }
        }
    }

    /// Suwayomi's built-in "Default" category is where series without a
    /// category live. It's an ordinary tick box like the rest, but its name
    /// reads like a "use the default" choice, so it says what it holds.
    static func note(for category: MangaCategory, kind: ServerKind) -> String? {
        kind == .suwayomi && category.id == SuwayomiClient.defaultCategoryID ? "Series not in any category" : nil
    }

    /// Footer text under the checklist. `live`: ticks apply as they change,
    /// so with none ticked the last choice stays in effect.
    static func footer(kind: ServerKind, load: CategoryLoad, live: Bool = false) -> String? {
        guard let selection = load.selection, !selection.available.isEmpty else { return nil }
        let noun = kind.categoryNoun.lowercased()
        if !selection.canSave {
            return live ? "Pick at least one to import. Until you do, the last choice stays." : "Pick at least one to import."
        }
        let base = "\(selection.summary(kind: kind)). Home, Library, Search and Favorites only show what's ticked."
        return selection.includesNew ? base + " New \(noun) on the server are added automatically." : base
    }
}

/// Picks which libraries/categories of a saved server the active profile
/// imports. Opened from the Library tab. Every tick applies right away;
/// there's no Save button (docs/DESIGN_GUIDE.md, "No Save buttons"). With
/// nothing ticked, the last choice that had at least one stays in effect.
///
/// Its first row opens the server's content filters (`CategoryLevelsView`),
/// so people looking for a way to keep a category off Home or out of
/// History find it here (John, 2026-12-21). It's above the list so a long
/// one doesn't bury it.
struct CategorySelectionView: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig

    @State private var load: CategoryLoad = .idle
    #if os(tvOS)
    @State private var showsFilters = false
    #endif

    private var filterSummary: String { model.contentRules.categorySummary(server: server.id) }

    var body: some View {
        Form {
            // A guest keeps the host's filters and can't change them.
            if !model.isGuest {
                Section {
                    #if os(tvOS)
                    // Like Content & PIN's rows: the system link's own
                    // chevron would sit far from the value.
                    Button { showsFilters = true } label: {
                        SettingsValueRow(title: "Content Filters", value: filterSummary)
                    }
                    .accessibilityIdentifier("categories.contentFilters")
                    #else
                    NavigationLink {
                        CategoryLevelsView(server: server)
                    } label: {
                        HStack {
                            Text("Content Filters")
                                .layoutPriority(1)
                            Spacer(minLength: Space.m)
                            Text(filterSummary)
                                .foregroundStyle(.secondary)
                                .lineLimit(1) // full-text: the page it opens shows each one
                        }
                    }
                    .accessibilityIdentifier("categories.contentFilters")
                    #endif
                } footer: {
                    SettingsFooter("Keep \(server.kind.categoryNoun.lowercased()) off Home, out of History and Stats, or hidden everywhere.")
                }
            }
            Section {
                CategoryChecklist(kind: server.kind, load: $load, retry: { Task { await fetch() } })
            } header: {
                SettingsHeader("\(server.kind.categoryNoun) to Import for \(model.activeProfile.name)")
            } footer: {
                if let footer = CategoryChecklist.footer(kind: server.kind, load: load, live: true) { SettingsFooter(footer) }
            }
        }
        .settingsPage("\(server.name) \(server.kind.categoryNoun)", systemImage: "checklist")
        #if os(tvOS)
        .navigationDestination(isPresented: $showsFilters) { CategoryLevelsView(server: server) }
        #endif
        .task { if load == .idle { await fetch() } }
        .onChange(of: load) { _, new in apply(new) }
    }

    /// Stores the ticks as soon as they change (skipped while nothing is ticked).
    private func apply(_ load: CategoryLoad) {
        guard let selection = load.selection, selection.canSave,
              selection.storedValue != model.selectedCategories(for: server) else { return }
        model.setSelectedCategories(selection.storedValue, for: server)
    }

    private func fetch() async {
        load = .loading
        do {
            let available = try await model.availableCategories(server, credential: model.credential(for: server))
            let picked = model.asListed(model.selectedCategories(for: server), on: server, in: available)
            load = .loaded(CategorySelection(available: available, saved: picked))
        } catch {
            load = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
