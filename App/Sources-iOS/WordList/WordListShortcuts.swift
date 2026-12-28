import AppIntents
import MangaCore

/// The Word List in the Shortcuts app (docs/SHORTCUTS.md): read it out to
/// other apps, or add a phrase to it. Free, no gate.
struct GetWordListIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Word List"
    static let description: IntentDescription? = IntentDescription(
        "Gives the words and phrases in your Word List, newest first, one line each: the text, its reading and meaning.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let model = try await ShortcutRouter.shared.readyModel()
        let words = WordListModel.shared
        words.bind(model)
        return .result(value: words.list.entries.map(WordListExport.line))
    }
}

struct AddToWordListIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Word List"
    static let description: IntentDescription? = IntentDescription("Saves text to your Word List as a phrase.")
    static let openAppWhenRun = false

    @Parameter(title: "Text")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to Word List")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await ShortcutRouter.shared.readyModel()
        let words = WordListModel.shared
        words.bind(model)
        let phrase = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TextLimit.bookmarkNote.max))
        guard !phrase.isEmpty else { return .result(dialog: "There's no text to add.") }
        let entry = WordListEntry.phrase(language: LookupSession.isKorean(phrase) ? "ko" : "ja", text: phrase)
        if words.list.contains(entry.id) { return .result(dialog: "It's already in your Word List.") }
        words.save(entry, at: nil)
        return .result(dialog: "Added to your Word List.")
    }
}
