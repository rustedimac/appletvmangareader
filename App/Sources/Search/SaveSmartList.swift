import SwiftUI
import MangaCore

/// A smart list about to be saved from a genre page or search results.
struct SmartListDraft {
    var name: String
    var rules: SmartListRules
    /// Part of the search can't be a rule.
    var isPartial = false
}

/// Asks for the name of a drafted smart list and makes it. `note` then says
/// how that went, for `SmartListSavedNote`.
struct SaveSmartListPrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var draft: SmartListDraft?
    @Binding var note: String?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert("Save as Smart List", isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } }),
                   presenting: draft) { draft in
                TextField("Name", text: $name)
                    .font(SettingsFieldFont.text)
                    .accessibilityIdentifier("facet.listName")
                Button("Create List") { save(draft) }
                Button("Cancel", role: .cancel) {}
            } message: { draft in
                Text(draft.rules.summary + "."
                     + (draft.isPartial ? " The rest of this search can't be a rule, so it's left out." : ""))
            }
            .onChange(of: draft?.name) { _, new in
                if let new { name = new }
            }
    }

    private func save(_ draft: SmartListDraft) {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = model.createSmartList(named: typed.isEmpty ? draft.name : typed, rules: draft.rules)
        note = list.map { "Saved \u{201C}\($0.name)\u{201D} \(Platform.isMac ? "in the sidebar, under Lists" : "in Collection > Lists")." } ?? "Couldn't save the list. Try another name."
    }
}

struct SmartListSavedNote: View {
    let note: String?

    var body: some View {
        if let note {
            Text(note)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("facet.saved")
        }
    }
}
