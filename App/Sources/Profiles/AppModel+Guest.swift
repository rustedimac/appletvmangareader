import Foundation
import MangaCore

/// Guest sessions: a visitor reads from this Apple TV's servers without a
/// profile of their own. See `GuestSession` and docs/ARCHITECTURE.md
/// ("Guest").
///
/// While a guest reads, `state` is the guest's in-memory state and the
/// saved state waits in `ownerState`. `update` doesn't save, sync or
/// publish anything then, and `syncsProgress` is false for every server,
/// so the owner's progress, favorites, bookmarks, settings and servers stay
/// exactly as they were. Ending the session (or quitting the app) throws
/// the guest's reading away.
extension AppModel {
    var isGuest: Bool { guestSession != nil }

    /// Ending the session would throw something away.
    var guestHasRead: Bool {
        guard let guestSession, let ownerState else { return false }
        return state.profileData != guestSession.makeState(from: ownerState).profileData
    }

    /// Starts a guest session that reads with the active profile's logins.
    func startGuestSession() {
        guard guestSession == nil else { return }
        // Before the state is set aside, so the last saves are in it.
        finishReading()
        let session = GuestSession(hostProfileID: activeProfile.id)
        let owner = state
        ownerState = owner
        setGuestSession(session)
        // Not saved: `update` skips saving once the session is set.
        update { $0 = session.makeState(from: owner) }
        guestBookPositions = BookPositionStore(backing: InMemoryKeyValueStore())
        onDeck.resetGuest()
        resetClients()
        isPickingProfile = false
        canCancelProfilePicker = false
    }

    /// Ends the guest session and brings back the saved state. "Who's
    /// reading?" shows next with in-app profiles (and more than one of
    /// them), and always when the profile asks for its PIN.
    func endGuestSession(showPicker: Bool = true) {
        guard isGuest, let owner = ownerState else { return }
        finishReading()
        setGuestSession(nil)
        ownerState = nil
        guestBookPositions = BookPositionStore(backing: InMemoryKeyValueStore())
        onDeck.resetGuest()
        update { $0 = owner }
        resetClients()
        // A profile that asks for the PIN never opens straight away.
        isPickingProfile = needsPINToOpen(activeProfile.id)
            || (showPicker && showsProfiles && !perAppleTVUser && state.profiles.count > 1)
        canCancelProfilePicker = false
        // The owner's queued pushes waited while the guest read.
        Task { await retryPendingProgressNow() }
    }

    /// The state saved on this device, whoever is reading. iCloud sync,
    /// backups and the Top Shelf use it, never a guest's state.
    var savedState: AppState { ownerState ?? state }
}
