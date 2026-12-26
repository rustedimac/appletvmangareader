#if os(iOS)
import UIKit
#endif

/// Light haptics for a state the person just changed (a bookmark added or
/// removed, a favorite toggled), as Apple's HIG asks: one tap for the
/// change, never on every page turn. iPhone only in practice (iPads and
/// Apple TV have no Taptic Engine, and the call does nothing there).
/// docs/HIG_AUDIT.md D5.
enum Haptics {
    @MainActor
    static func stateChanged() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    /// A light tick as an item is picked or unpicked while selecting
    /// several (`SelectionSession`), like Photos.
    @MainActor
    static func selectionChanged() {
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
}
