import SwiftUI
import MangaCore

// "Words from This Series" (docs/WORD_LIST.md, "Organize"): Collection >
// Word List narrowed to a series' saved words by its automatic tag. In the
// series page's "…" menu and the page and vertical readers' options, only for
// a series with saved words and while the gate studyOrganize is open. Not in
// the book reader: words saved there keep no series.

/// The series page's menu item.
struct SeriesWordsMenuItem: View {
    let series: SeriesRef
    @Environment(\.featureAccess) private var featureAccess

    var body: some View {
        if featureAccess.isUnlocked(.studyOrganize), let tag = WordListModel.shared.list.seriesTag(of: series) {
            Button {
                ShortcutRouter.shared.send(.words(tag: tag))
            } label: {
                Label("Words from This Series", panelImage: "character.book.closed")
            }
            .accessibilityIdentifier("series.more.words")
        }
    }
}

/// The reader options' row. The options close first, then the reader, then
/// the Word List opens (`opensSeriesWords`, `ShortcutRouter.readerClosed`).
struct ReaderSeriesWordsRow: View {
    let series: SeriesRef
    let closeOptions: () -> Void
    @Environment(\.featureAccess) private var featureAccess
    #if targetEnvironment(macCatalyst)
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        if featureAccess.isUnlocked(.studyOrganize), let tag = WordListModel.shared.list.seriesTag(of: series) {
            PanelValueRow(title: "Words from This Series", value: "") {
                #if targetEnvironment(macCatalyst)
                // In the main window, open or not. The reader doesn't cover it and stays.
                ShortcutRouter.shared.send(.words(tag: tag))
                openWindow(id: MacWindow.main, value: MacWindow.main)
                #else
                ShortcutRouter.shared.wordsAfterReader = tag
                #endif
                closeOptions()
            }
            .accessibilityIdentifier("reader.menu.seriesWords")
        }
    }
}

extension View {
    /// The reader's options: loads the profile's words for
    /// `ReaderSeriesWordsRow`, and closes the reader once the options are
    /// gone when that row was tapped (its closing card is a picture of the
    /// screen, so they can't still be on it).
    func opensSeriesWords(model: AppModel, closeReader: @escaping () -> Void) -> some View {
        onAppear { WordListModel.shared.bind(model) }
            .onDisappear {
                guard ShortcutRouter.shared.wordsAfterReader != nil else { return }
                DispatchQueue.main.async(execute: closeReader)
            }
    }
}
