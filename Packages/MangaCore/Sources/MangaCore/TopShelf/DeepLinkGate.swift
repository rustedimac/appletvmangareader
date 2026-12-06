import Foundation

/// What opening a Top Shelf link (`DeepLink`) may do, decided before
/// anything changes: which profile it opens in, and what has to happen
/// first. The app follows it in `AppModel.route(for:)`.
///
/// - The link's server must still exist and must not be hidden from the
///   profile the link opens in (not for it, or turned off): a link with no
///   profile falls back to the active one, and a child must not reach a
///   server that is hidden from them that way.
/// - A profile that asks for the parental PIN to open, and isn't open this
///   session, asks for it first.
/// - Switching from the profile on screen (or a guest session) into another
///   profile asks to confirm, so a link made for someone else's profile
///   doesn't move a child into it without a word. At "Who's reading?" no
///   profile is on screen yet, so opening the link is the pick.
///
/// Nothing here ends a guest session: the app does that only once the
/// profile actually opens (after the PIN or the confirmation), so backing
/// out leaves the guest where they were.
public enum DeepLinkGate {
    public enum Decision: Equatable, Sendable {
        /// The link can't open: its server is gone or hidden from the profile.
        case reject
        /// Open the link in this profile now.
        case open(UUID)
        /// Ask for the parental PIN, then open in this profile.
        case unlock(UUID)
        /// Ask to switch to this profile, then open in it.
        case confirm(UUID)
    }

    /// - Parameters:
    ///   - state: the saved state (the owner's, never a guest's).
    ///   - onScreen: the profile on screen (the owner's active profile while
    ///     a guest reads).
    ///   - isPickingProfile: "Who's reading?" is up.
    ///   - isGuest: a guest session is running.
    ///   - isLocked: whether a profile hasn't been opened with the PIN this
    ///     session (`ProfileLocks`).
    public static func decide(_ link: DeepLink, state: AppState, onScreen: UUID, isPickingProfile: Bool,
                              isGuest: Bool, isLocked: (UUID) -> Bool) -> Decision {
        guard state.server(link.ref.serverID) != nil else { return .reject }
        var target = onScreen
        if let profile = link.profile, state.profiles.contains(where: { $0.id == profile }) {
            target = profile
        }
        if state.hidesServer(link.ref.serverID, from: target) { return .reject }
        if state.requiresPINToOpen(profile: target) && isLocked(target) { return .unlock(target) }
        let switches = isGuest || (target != onScreen && !isPickingProfile)
        return switches ? .confirm(target) : .open(target)
    }
}
