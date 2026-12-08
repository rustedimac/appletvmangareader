import Foundation

/// What a server's row in Settings > Servers says about the server: whether
/// it answers, not who is signed in (John, 2026-12-04). Kept out of the UI
/// so the rules can be unit tested.
public enum ServerConnectionStatus: Hashable, Sendable {
    /// The last Home load got an answer from it.
    case connected
    /// Nothing is known yet: Home is still loading it, or a connection
    /// failure isn't confirmed (`ServerHealth`). The row says nothing.
    case checking
    /// A confirmed problem, with its own short label ("Can't connect",
    /// "Sign-in needed", "Hidden by Content Filters").
    case problem(ServerIssue)
    /// It needs a login and this profile has none.
    case notSignedIn
    /// This profile turned it off, so it isn't loaded at all.
    case turnedOff

    /// - Parameters:
    ///   - loaded: Home has a result for the server.
    ///   - lastIssue: that result's issue, confirmed or not.
    ///   - visibleIssue: the issue once `ServerHealth` lets it show.
    ///   - needsSignIn: the server wants a login and the profile has none.
    ///   - turnedOff: the profile turned the server off.
    public static func status(loaded: Bool, lastIssue: ServerIssue?, visibleIssue: ServerIssue?,
                              needsSignIn: Bool, turnedOff: Bool) -> ServerConnectionStatus {
        if turnedOff { return .turnedOff }
        if let visibleIssue { return .problem(visibleIssue) }
        if needsSignIn { return .notSignedIn }
        return loaded && lastIssue == nil ? .connected : .checking
    }

    /// Counts as reachable in the Settings summary.
    public var isConnected: Bool { self == .connected }

    /// Something the person has to look at.
    public var needsAttention: Bool {
        switch self {
        case .problem, .notSignedIn: return true
        case .connected, .checking, .turnedOff: return false
        }
    }

    /// A confirmed connection failure: the server may only be out of reach
    /// from where the device is (the Away from Home tip).
    public var cantConnect: Bool {
        if case .problem(let issue) = self { return issue.kind == .connection }
        return false
    }

    /// The value of Settings' one "Servers" row, from the statuses of the
    /// servers that are turned on (the Free Library left out: it needs no
    /// connection). "None", "Connected", "3 connected", "1 of 2 reachable",
    /// "1 needs attention" (answered, but a login or filter is in the way),
    /// or just the count while nothing is known yet.
    public static func summary(_ statuses: [ServerConnectionStatus]) -> String {
        let active = statuses.filter { $0 != .turnedOff }
        guard !active.isEmpty else { return statuses.isEmpty ? "None" : "Off" }
        let connected = active.filter(\.isConnected).count
        // "Reachable" only when a server really didn't answer; a server
        // that answered but wants a login or is filtered is a different
        // problem.
        if active.contains(where: \.cantConnect) {
            return "\(connected) of \(active.count) reachable"
        }
        let attention = active.filter(\.needsAttention).count
        if attention > 0 {
            return attention == 1 ? "1 needs attention" : "\(attention) need attention"
        }
        if connected == active.count {
            return active.count == 1 ? "Connected" : "\(connected) connected"
        }
        return active.count == 1 ? "1 server" : "\(active.count) servers"
    }
}
