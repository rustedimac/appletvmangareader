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

    /// Adds a highlight, or saves a new colour or note on one.
    func setBookHighlight(_ highlight: BookHighlight) {
        let profile = activeProfile.id
        update { $0.setBookHighlight(highlight, profile: profile) }
    }

    /// Removes a highlight (its note goes with it), with Undo.
    func removeBookHighlight(_ highlight: BookHighlight) {
        let profile = activeProfile.id
        update { $0.removeBookHighlight(highlight.id, profile: profile) }
        offerUndo("Removed the highlight") { [weak self] in
            self?.update { $0.setBookHighlight(highlight, profile: profile) }
        }
    }
}
