import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Why a server's series aren't showing, for the "!" badge on the Library
/// tab and the notes on its Library and Settings rows. Home itself only
/// shows the rows of servers that work (John 2026-11-29: no error block per
/// server on Home).
public struct ServerIssue: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        /// Nothing answered, or it answered with something unexpected.
        case connection
        /// The server turned the login down, or this profile has none.
        case signIn
        /// Content filters are on and this server can't apply them, so it
        /// shows nothing on purpose (fail closed). Not a connection problem.
        case hiddenByFilters
    }

    public var kind: Kind
    /// The full sentence: what happened and what to do.
    public var message: String
    /// The request was cancelled under it (the app went to the background,
    /// or the system dropped the connection while waking up), so it says
    /// nothing about the server. `ServerHealth` never counts it.
    public var interrupted: Bool

    public init(kind: Kind, message: String, interrupted: Bool = false) {
        self.kind = kind
        self.message = message
        self.interrupted = interrupted
    }

    /// Errors that mean the request was cut off, not that the server
    /// didn't answer.
    public static func isInterruption(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled || urlError.code == .networkConnectionLost
        }
        return false
    }

    public init(error: Error) {
        if Self.isInterruption(error) {
            self.init(kind: .connection, message: ConnectionErrorText.message(for: error), interrupted: true)
            return
        }
        switch error as? MangaError {
        case .contentFilterUnsupported?:
            self.init(kind: .hiddenByFilters, message: MangaError.contentFilterUnsupported.errorDescription ?? "")
        case .missingCredential?:
            self.init(kind: .signIn, message: "This profile has no login for this server yet. Add one in Settings → Servers.")
        case .unauthorized?:
            self.init(kind: .signIn, message: "The server rejected the login. Check it in Settings → Servers.")
        case .http(let status, _)? where status == 401 || status == 403:
            self.init(kind: .signIn, message: "The server rejected the login. Check it in Settings → Servers.")
        default:
            self.init(kind: .connection, message: ConnectionErrorText.message(for: error))
        }
    }

    /// A server that didn't answer before Home stopped waiting for it
    /// (`HomeLoader.serverTimeout`).
    public static func timedOut(after timeout: Duration) -> ServerIssue {
        let seconds = Int(timeout.components.seconds) + (timeout.components.attoseconds > 0 ? 1 : 0)
        return ServerIssue(kind: .connection,
                           message: "The server didn't answer within \(seconds) seconds. Check that it's running and reachable, then try again.")
    }

    /// The short label on a row: "Can't connect", "Sign-in needed",
    /// "Hidden by Content Filters".
    public var title: String {
        switch kind {
        case .connection: return "Can't connect"
        case .signIn: return "Sign-in needed"
        case .hiddenByFilters: return "Hidden by Content Filters"
        }
    }

    public var systemImage: String {
        switch kind {
        case .connection: return "wifi.exclamationmark"
        case .signIn: return "person.crop.circle.badge.exclamationmark"
        case .hiddenByFilters: return "eye.slash"
        }
    }

    /// Trying again can help (the server may be back); a missing login or
    /// a filter needs a change in Settings first.
    public var canRetry: Bool { kind == .connection }
}
