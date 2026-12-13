import Foundation

/// Which profiles were opened with the parental PIN this session, and the
/// wrong-PIN throttle. The unlocked set lives in memory only: everything
/// locks again when the app goes to the background or the profile changes.
/// The throttle is also saved in the `PINStore` (the Keychain) on every
/// try, and read back before every try, so quitting and reopening the app
/// doesn't reset it.
///
/// There's one parental PIN (`ParentalPIN`) for every profile. Once it's
/// set, changing content settings, libraries, servers, profiles or sync asks
/// for it on every visit (`PINVisit`), on any profile. Opening a profile
/// asks too when `AppState.requiresPINToOpen` is on for it, so a parent can
/// lock settings without locking a child out of reading.
public struct ProfileLocks: Sendable {
    public enum Result: Equatable, Sendable {
        /// The parental PIN matched. Carries the profile it opened, or
        /// `ParentalPIN.id` for a settings screen.
        case unlocked(UUID)
        /// Wrong PIN. `triesLeft` before a lockout starts (0 when locked).
        case wrong(triesLeft: Int)
        /// Too many wrong PINs; try again in this many seconds.
        case lockedOut(seconds: Int)
    }

    public private(set) var unlocked: Set<UUID> = []
    /// Bumped every time profiles lock again (`lock`, `lockAll`), so a
    /// `PINVisit` opened before that closes too.
    public private(set) var generation = 0
    /// One throttle for every profile, so guessing can't be spread out.
    /// The saved copy in the `PINStore` is the one that counts: `attempt`
    /// reads it first, so a relaunch, another Apple TV user, or a new PIN
    /// (which clears it) is seen. This copy only fills in while the store
    /// can't be written.
    public private(set) var limiter = PINAttemptLimiter()
    /// True when the last save of `limiter` failed.
    private var unsaved = false

    public init() {}

    /// True when there's no parental PIN, or `profile` was opened with it
    /// this session.
    public func isUnlocked(_ profile: UUID, store: PINStore) -> Bool {
        unlocked.contains(profile) || !store.hasParentalPIN
    }

    /// Checks `pin` against the parental PIN. On a match, `profile` (when
    /// given) counts as opened for the rest of the session.
    public mutating func attempt(_ pin: String, opening profile: UUID? = nil, store: PINStore,
                                 now: Date = Date()) -> Result {
        let saved = store.attemptLimiter()
        limiter = unsaved ? limiter.merged(with: saved, now: now)
                          : PINAttemptLimiter().merged(with: saved, now: now)
        if let wait = limiter.lockoutRemaining(now: now) { return .lockedOut(seconds: Int(wait.rounded(.up))) }
        if store.verifyParental(pin) {
            limiter.recordSuccess()
            unsaved = !store.setAttemptLimiter(nil)
            if let profile { unlocked.insert(profile) }
            return .unlocked(profile ?? ParentalPIN.id)
        }
        limiter.recordFailure(now: now)
        // Saved before the answer goes back, so a force-quit right after a
        // wrong PIN still counts it.
        unsaved = !store.setAttemptLimiter(limiter)
        if let wait = limiter.lockoutRemaining(now: now) { return .lockedOut(seconds: Int(wait.rounded(.up))) }
        return .wrong(triesLeft: max(0, PINAttemptLimiter.freeAttempts - limiter.failures))
    }

    /// Marks a profile unlocked without a PIN, e.g. right after setting one.
    public mutating func markUnlocked(_ profile: UUID) {
        unlocked.insert(profile)
    }

    public mutating func lock(_ profile: UUID) {
        unlocked.remove(profile)
        generation += 1
    }

    public mutating func lockAll() {
        unlocked.removeAll()
        generation += 1
    }
}

/// One visit to a screen that asks for the PIN every time it's opened
/// (Content & PIN, choosing libraries), ignoring whether the profile was
/// unlocked earlier this session: entering the PIN to open a profile, or
/// having just set it, doesn't let the next person walk into its settings.
///
/// The visit stays open while the screen is showing, including while the PIN
/// is being set or changed there, and closes when profiles lock again (the
/// app went to the background).
public struct PINVisit: Equatable, Sendable {
    /// `ProfileLocks.generation` when this visit was opened.
    public private(set) var openedAt: Int?

    public init() {}

    /// Call when the screen appears and whenever the PIN is set or removed.
    /// While the profile has no PIN the visit counts as opened, so setting
    /// one there doesn't lock the screen in front of the person setting it.
    public mutating func refresh(hasPIN: Bool, generation: Int) {
        if !hasPIN { openedAt = generation }
    }

    /// The PIN was entered for this visit.
    public mutating func open(generation: Int) {
        openedAt = generation
    }

    public func isOpen(hasPIN: Bool, generation: Int) -> Bool {
        !hasPIN || openedAt == generation
    }
}
