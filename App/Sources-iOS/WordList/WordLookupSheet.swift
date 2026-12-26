import SwiftUI
import MangaCore

/// A Word List entry in the Look Up panel (docs/WORD_LIST.md): what a tap on
/// a row opens (John, 2026-12-06: the dictionary, not the manga page). The
/// word's card shows in the sentence it was last saved from, so its other
/// words, Speak, Translate Sentence and the language work as on the page.
/// Open Page under it goes to that page.
struct WordLookupSheet: View {
    let entry: WordListEntry
    /// Opens the page the entry was last saved from; nil hides the button.
    var openPage: (() -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var lookup: LookupSession?
    @State private var dictionary = LookupModel.shared

    var body: some View {
        Group {
            if let lookup {
                LookupPanel(lookup: lookup, onClose: { dismiss() })
            } else {
                Color.clear
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let openPage, let seen = entry.latest {
                HStack(spacing: Space.m) {
                    // The bubble it was saved from, as it looked on the page.
                    if let crop = WordListModel.shared.cropImage(entry) {
                        Image(uiImage: crop)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: Size.minTarget * 2, maxHeight: Size.minTarget * 1.5)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                            .accessibilityLabel("The bubble on \(seen.pageLabel)")
                            .accessibilityIdentifier("wordList.lookup.crop")
                    }
                    Button(action: openPage) {
                        Label("Open Page \u{00B7} \(seen.pageLabel)", panelImage: "book")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("wordList.lookup.openPage")
                }
                .padding(.horizontal, LookupPanel.defaultMargin)
                .padding(.vertical, Space.m)
                // A bar the panel scrolls under, so a card cut off at it
                // reads as more below, and the button stands apart from
                // the cards in Light as well as Dark.
                .background(.bar)
                .overlay(alignment: .top) { Divider() }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("wordList.lookup.bar")
            }
        }
        .background(Color(.systemGroupedBackground))
        .accessibilityIdentifier("wordList.lookup")
        .task {
            let session = LookupSession(isGuest: model.isGuest)
            session.languageSetting = model.defaultReaderSettings.lookUpLanguage
            // A language picked here becomes the default, as in the reader.
            session.onChooseLanguage = { [model] language in
                model.setDefaultReaderSettings(model.defaultReaderSettings.with(\.lookUpLanguage, language))
            }
            session.show(entry)
            lookup = session
        }
        // The dictionary finished downloading from the panel's prompt.
        .onChange(of: dictionary.isReady) { _, ready in
            if ready, let lookup, lookup.selection == nil { lookup.show(entry) }
        }
        .onDisappear { lookup?.dismiss() }
    }
}
