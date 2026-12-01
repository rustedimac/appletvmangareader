import Foundation

/// Decides when a server that failed to load really counts as down, so the
/// "!" on the Library tab and the "Can't connect" notes don't flash for a
/// slow answer, a network that is still waking up, or a request the system
/// cut off while the app was in the background (John 2026-12-01: "way too
/// sensitive").
///
/// - Any answer from the server clears it at once (`noteAnswered`): Home,
///   the Library page, a series, a page image, Try Again.
/// - A connection failure only shows after `failuresToConfirm` failed
///   checks in a row. The first one asks for a quiet recheck instead.
/// - Right after launch and after coming back to the foreground the
///   network gets `settleDuration` to settle: failures in that time don't
///   count, they only ask for a recheck once it's over.
/// - A request cancelled under it (`ServerIssue.interrupted`) never counts.
/// - Sign-in and content-filter issues aren't guesses about the network,
///   so they show as they are.
public struct ServerHealth: Sendable, Equatable {
    /// Failed checks in a row before a server shows as unreachable.
    public static let failuresToConfirm = 2
    /// How long after launch or the foreground failures don't count.
    public static let settleDuration: TimeInterval = 8
    /// The wait before the quiet recheck after a failure that didn't count.
    public static let recheckDelay: TimeInterval = 3

    /// What the caller should do next for the server.
    public enum Next: Equatable, Sendable {
        case nothing
        /// Check the server again quietly after this many seconds.
        case recheck(after: TimeInterval)
    }

    private var failures: [UUID: Int] = [:]
    private var confirmed: Set<UUID> = []
    /// Until when failures don't count.
    public private(set) var settleUntil: Date?

    public init() {}

    /// Launch or back in the foreground: failures until `now + duration`
    /// don't count. Servers already shown as down stay so until they answer.
    public mutating func beginSettling(at now: Date, for duration: TimeInterval = settleDuration) {
        settleUntil = now.addingTimeInterval(duration)
    }

    public func isSettling(at now: Date) -> Bool {
        settleUntil.map { now < $0 } ?? false
    }

    /// Whether the server's connection failures are confirmed.
    public func isConfirmedDown(_ server: UUID) -> Bool { confirmed.contains(server) }

    /// Whether `noteAnswered` would change anything, so an answer that
    /// changes nothing doesn't touch observed state.
    public func hasFailures(_ server: UUID) -> Bool {
        failures[server] != nil || confirmed.contains(server)
    }

    /// The server answered: whatever failed before is forgotten.
    public mutating func noteAnswered(_ server: UUID) {
        failures[server] = nil
        confirmed.remove(server)
    }

    /// A check of the server failed with `issue`. Returns whether to
    /// recheck it quietly.
    public mutating func noteFailure(_ server: UUID, issue: ServerIssue, at now: Date) -> Next {
        guard issue.kind == .connection else { return .nothing }
        if issue.interrupted { return .recheck(after: Self.recheckDelay) }
        if let until = settleUntil, now < until {
            return .recheck(after: until.timeIntervalSince(now) + Self.recheckDelay)
        }
        let count = (failures[server] ?? 0) + 1
        failures[server] = count
        if count >= Self.failuresToConfirm {
            confirmed.insert(server)
            return .nothing
        }
        return .recheck(after: Self.recheckDelay)
    }

    /// The issue to show for a server whose last load reported `issue`:
    /// connection issues only once confirmed.
    public func visibleIssue(_ issue: ServerIssue?, for server: UUID) -> ServerIssue? {
        guard let issue else { return nil }
        if issue.kind != .connection { return issue }
        return confirmed.contains(server) && !issue.interrupted ? issue : nil
    }

    /// Forget everything (another profile, servers changed).
    public mutating func reset() {
        failures = [:]
        confirmed = []
    }
}
