import Foundation
import MangaCore

extension AppModel {
    /// In-section positions for books (see `BookPositionStore`). In memory
    /// for UI tests, like the rest of their state.
    static let bookPositions: BookPositionStore = {
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            return BookPositionStore(backing: InMemoryKeyValueStore())
        }
        return BookPositionStore(backing: UserDefaultsStore())
    }()

    /// Where book positions go for the active profile: in memory for a
    /// guest, so a guest session leaves nothing behind.
    var bookPositionStore: BookPositionStore {
        isGuest ? guestBookPositions : Self.bookPositions
    }

    /// The active profile's book reader settings.
    var bookSettings: BookSettings {
        state.bookSettings(profile: activeProfile.id)
    }

    func setBookSettings(_ settings: BookSettings) {
        let profile = activeProfile.id
        update { $0.setBookSettings(settings, profile: profile) }
    }

    // MARK: Highlights

    func bookHighlights(for ref: SeriesRef, chapterID: String) -> [BookHighlight] {
        state.bookHighlights(for: ref, chapterID: chapterID, profile: activeProfile.id)
    }

    /// Adds a highlight, or saves a new colour or note on one. A new
    /// colour or note goes to the server that has the highlight.
    func setBookHighlight(_ highlight: BookHighlight) {
        let profile = activeProfile.id
        let old = state.bookHighlights(profile: profile).first { $0.id == highlight.id }
        update { $0.setBookHighlight(highlight, profile: profile) }
        guard let old, old.color != highlight.color || old.note != highlight.note,
              let sync = highlightSync(highlight) else { return }
        Task { try? await sync.updateBookHighlight(highlight) }
    }

    /// Removes a highlight (its note goes with it), with Undo. The server's
    /// copy goes at once; Undo keeps it in the app, to be sent again.
    func removeBookHighlight(_ highlight: BookHighlight, offersUndo: Bool = true) {
        let profile = activeProfile.id
        update { $0.removeBookHighlight(highlight.id, profile: profile) }
        if let id = highlight.serverID, let sync = highlightSync(highlight) {
            Task { try? await sync.removeBookHighlight(serverID: id) }
        }
        guard offersUndo else { return }
        let isThere: @MainActor () -> Bool? = { [weak self] in self?.state.bookHighlights(profile: profile).contains { $0.id == highlight.id } }
        let again: @MainActor (Bool?) -> Void = { [weak self] _ in self?.removeBookHighlight(highlight) }
        // Undo has it sent again, under another number there.
        let hasServer = !isGuest && client(for: highlight.series.ref)?.unfiltered is BookHighlightSyncing
        offerUndo("Removed the highlight", as: "Remove Highlight", while: isThere, redo: hasServer ? nil : again) { [weak self] in
            var back = highlight
            back.serverID = nil
            self?.update { $0.setBookHighlight(back, profile: profile) }
        }
    }

    /// Takes in a chapter's highlights as the server has them.
    func mergeServerHighlights(_ list: [ServerBookHighlight], series: SeriesSummary, chapter: Chapter) {
        let profile = activeProfile.id
        update { $0.mergeServerHighlights(list, series: series, chapterID: chapter.id, chapterTitle: chapter.title,
                                          profile: profile) }
    }

    /// The server that keeps this highlight, if it keeps highlights (a
    /// guest's stay in the app).
    func highlightSync(_ highlight: BookHighlight) -> BookHighlightSyncing? {
        guard !isGuest, highlight.serverID != nil else { return nil }
        return client(for: highlight.series.ref)?.unfiltered as? BookHighlightSyncing
    }
}
