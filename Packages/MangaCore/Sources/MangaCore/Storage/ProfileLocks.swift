import Foundation

/// Which PIN-protected profiles are unlocked right now, and the wrong-PIN
/// throttle. Lives in memory only: everything locks again when the app goes
/// to the background or the profile changes.
///
/// A profile with a PIN asks for it to change its content settings, PIN,
/// profile details, and servers, on every visit to those screens
/// (`PINVisit`), whether or not the profile is unlocked. Opening it asks too when
/// `AppState.requiresPINToOpen` is on, so a parent can lock a child's
/// settings without locking the child out.
public struct ProfileLocks: Sendable {
    public enum Result: Equatable, Sendable {
        /// The PIN matched this profile, which is now unlocked.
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
    public private(set) var limiter = PINAttemptLimiter()

    public init() {}

    /// True when `profile` has no PIN or it was entered this session.
    public func isUnlocked(_ profile: UUID, store: PINStore) -> Bool {
        unlocked.contains(profile) || !store.hasPIN(profile: profile)
    }

    /// Checks `pin` against each of `candidates` (normally just the profile the
    /// gate or picker is for; there's no admin PIN that opens every profile).
    public mutating func attempt(_ pin: String, candidates: [UUID], store: PINStore,
                                 now: Date = Date()) -> Result {
        if let wait = limiter.lockoutRemaining(now: now) { return .lockedOut(seconds: Int(wait.rounded(.up))) }
        if let match = candidates.first(where: { store.verify(pin, profile: $0) }) {
            limiter.recordSuccess()
            unlocked.insert(match)
            return .unlocked(match)
        }
        limiter.recordFailure(now: now)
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
