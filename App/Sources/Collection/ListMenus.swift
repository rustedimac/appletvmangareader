import SwiftUI
import MangaCore

/// "Add to List" for a series: a submenu with every list of picked series
/// (smart lists fill themselves from Favorites; a checkmark on
/// the ones that hold the series; picking one adds or removes it) and New
/// List. Goes in the series page's More menu and in the long-press menu of
/// posters and list rows, on iPhone, iPad and Apple TV alike.
struct AddToListMenu: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary
    /// Set to ask for a new list's name; the view that owns the menu hosts
    /// the prompt with `listNamePrompt(_:)`.
    @Binding var prompt: ListNamePrompt?

    var body: some View {
        Menu {
            ForEach(model.readingLists.filter { !$0.isSmart }) { list in
                let member = list.contains(series.ref)
                Button {
                    model.setSeries(series, inList: list.id, !member)
                } label: {
                    if member {
                        Label(list.name, panelImage: "checkmark")
                    } else {
                        Text(list.name)
                    }
                }
                .accessibilityIdentifier("listMenu.list.\(list.name)")
                .accessibilityValue(member ? "on" : "off")
            }
            Button {
                prompt = .new(adding: series)
            } label: {
                Label("New List…", panelImage: "plus")
            }
            .accessibilityIdentifier("listMenu.new")
        } label: {
            Label("Add to List", panelImage: "text.badge.plus")
        }
        .accessibilityIdentifier("listMenu")
    }
}

/// What a series' long-press menu offers about the profile's own
/// collection, on posters and list rows everywhere: Favorite or Unfavorite,
/// Add to List and, on a list's own page, Move (in List Order) and Remove
/// from List.
struct CollectionMenuItems: View {
    @Environment(AppModel.self) private var model
    @Environment(\.currentReadingList) private var currentList
    let series: SeriesSummary
    @Binding var prompt: ListNamePrompt?

    var body: some View {
        let favorite = model.isFavorite(series.ref)
        Button {
            model.toggleFavorite(series)
        } label: {
            Label(favorite ? "Unfavorite" : "Favorite", panelImage: favorite ? "heart.slash" : "heart")
        }
        .accessibilityIdentifier("poster.menu.favorite")
        AddToListMenu(series: series, prompt: $prompt)
        if let currentList {
            // Only while the list is in List Order, where the order shows.
            let moves = model.listMoves(for: series.ref, in: currentList)
            if !moves.isEmpty {
                Menu {
                    ForEach(moves) { move in
                        Button(move.title) {
                            model.moveInList(series.ref, move, list: currentList)
                        }
                        .accessibilityIdentifier("poster.menu.move.\(move.rawValue)")
                    }
                } label: {
                    Label("Move", panelImage: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("poster.menu.move")
            }
            // A smart list's series come from its rules.
            if model.readingList(currentList)?.isSmart == false {
                Button(role: .destructive) {
                    model.setSeries(series, inList: currentList, false)
                } label: {
                    Label("Remove from List", panelImage: "minus.circle")
                }
                .accessibilityIdentifier("poster.menu.removeFromList")
            }
        }
    }
}

private struct CurrentReadingListKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

// Apple TV Search hosts its page apart: a value read under it must also be
// passed in `TVSearchField.hosted` (that list is kept by hand).
extension EnvironmentValues {
    /// The list whose page the posters are on, so their menu can offer
    /// Remove from List. Nil everywhere else.
    var currentReadingList: UUID? {
        get { self[CurrentReadingListKey.self] }
        set { self[CurrentReadingListKey.self] = newValue }
    }
}

extension View {
    /// Hosts the name prompt for a new list or a rename: one text field,
    /// the action and Cancel. A name another list has gets a number.
    /// `created` gets a list the prompt made (Lists uses it to open a new
    /// smart list's rules).
    func listNamePrompt(_ prompt: Binding<ListNamePrompt?>, created: ((ReadingList) -> Void)? = nil) -> some View {
        modifier(ListNamePromptHost(prompt: prompt, created: created))
    }
}

private struct ListNamePromptHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var prompt: ListNamePrompt?
    let created: ((ReadingList) -> Void)?
    @State private var name = ""
    #if targetEnvironment(macCatalyst)
    @Environment(\.macNamesListsInSidebar) private var inSidebar

    /// The Mac's main window: the name is typed in the list's row instead.
    private func goesToSidebar(_ prompt: ListNamePrompt?) -> Bool { inSidebar && prompt != nil && prompt != .newSmart }
    #else
    private func goesToSidebar(_ prompt: ListNamePrompt?) -> Bool { false }
    #endif

    private var isRename: Bool {
        if case .rename = prompt { return true }
        return false
    }

    private var title: String {
        switch prompt {
        case .rename: "Rename List"
        case .newSmart: "New Smart List"
        default: "New List"
        }
    }

    private func confirm(_ prompt: ListNamePrompt?) {
        switch prompt {
        case .new(let series):
            if let list = model.createList(named: name, adding: series) { created?(list) }
        case .newSmart:
            if let list = model.createSmartList(named: name, rules: SmartListRules()) { created?(list) }
        case .rename(let id): model.renameList(id, to: name)
        case nil: break
        }
    }

    func body(content: Content) -> some View {
        let isPresented = Binding(get: { prompt != nil && !goesToSidebar(prompt) }, set: { if !$0 { prompt = nil } })
        content
            #if targetEnvironment(macCatalyst)
            .sheet(isPresented: isPresented) { [prompt] in
                MacFieldDialog(title: title, prompt: "Name", start: name, action: isRename ? "Rename" : "Create", identifier: "listName") {
                    name = $0
                    confirm(prompt)
                }
            }
            #else
            .alert(title, isPresented: isPresented, presenting: prompt) { prompt in
                TextField("Name", text: $name) // design-ok: a system alert's own field
                    .accessibilityIdentifier("listName.field")
                Button(isRename ? "Rename" : "Create") { confirm(prompt) }
                    .accessibilityIdentifier("listName.confirm")
                Button("Cancel", role: .cancel) {}
            }
            #endif
            .onChange(of: prompt) { _, new in
                #if targetEnvironment(macCatalyst)
                if goesToSidebar(new) {
                    switch new {
                    case .new(let series): MacLists.shared.make(with: series.map { [$0] } ?? [], model)
                    case .rename(let id): MacLists.shared.naming = id
                    default: break
                    }
                    return prompt = nil
                }
                #endif
                // Start from the list's own name when renaming, empty otherwise.
                if case .rename(let id) = new {
                    name = model.readingList(id)?.name ?? ""
                } else if new != nil {
                    name = ""
                }
            }
    }
}
