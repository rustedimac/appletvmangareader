import Foundation
import MangaCore

/// When a server shows as unreachable: the "!" on the Library tab, the
/// "Can't connect" notes on its Library page and its Library and Settings
/// rows. `ServerHealth` holds the rules (John 2026-12-01: a slow or
/// briefly unreachable server mustn't be flagged, any working request
/// clears it, Try Again must really try again).
extension AppModel {
    /// Why `server`'s series aren't showing, from the last Home load for
    /// this profile and these settings. Home loads every server, so this
    /// covers them all. Nil while it loads, when it works, and while a
    /// connection failure isn't confirmed yet.
    /// With no network at all (iPhone, iPad) every server shows as down at
    /// once, as Home's "You're offline" note does (John 2026-12-21: the
    /// "!" came a minute after the note).
    func serverIssue(for server: ServerConfig) -> ServerIssue? {
        #if os(iOS)
        if hasNoNetwork, server.kind != .folder, server.kind != .freeLibrary {
            return ServerIssue(error: URLError(.notConnectedToInternet))
        }
        #endif
        return serverHealth.visibleIssue(home.sections(for: contentKey).first { $0.id == server.id }?.issue, for: server.id)
    }

    /// What the server's row in Settings > Servers says: whether it
    /// answered the last Home load, not who is signed in.
    func connectionStatus(for server: ServerConfig) -> ServerConnectionStatus {
        let section = home.sections(for: contentKey).first { $0.id == server.id }
        return .status(loaded: section != nil, lastIssue: section?.issue, visibleIssue: serverIssue(for: server),
                       needsSignIn: server.kind.requiresLogin && credential(for: server) == nil,
                       turnedOff: isServerTurnedOff(server))
    }

    /// The value of Settings' "Servers" row: "2 connected", "1 of 2
    /// reachable". The Free Library needs no connection, so it only counts
    /// when it's all there is; folders have their own row.
    var serversSummary: String {
        let remote = settingsServers.filter { $0.kind != .freeLibrary && $0.kind != .folder }
        if remote.isEmpty, settingsServers.contains(where: { $0.kind == .freeLibrary }) { return "Free Library" }
        return ServerConnectionStatus.summary(remote.map { connectionStatus(for: $0) })
    }

    /// Servers with a problem, for the "!" badge on the Library tab.
    var serversWithIssues: [ServerConfig] {
        servers.filter { serverIssue(for: $0) != nil }
    }

    /// The server answered a request: a failure before it no longer counts.
    /// When it was shown as down, its Home rows are fetched again, since
    /// the failed load left none (`refetch`).
    func noteServerAnswered(_ id: UUID, refetch: Bool = true) {
        guard serverHealth.hasFailures(id) else { return }
        let wasDown = serverHealth.isConfirmedDown(id)
        serverHealth.noteAnswered(id)
        if wasDown, refetch { scheduleServerRecheck(id, after: 0) }
    }

    /// A Home load or recheck of one server finished.
    func noteHomeResult(_ section: HomeServerSection) {
        guard let issue = section.issue, issue.kind == .connection else {
            // It answered (a sign-in or filter issue is an answer too).
            noteServerAnswered(section.id, refetch: false)
            return
        }
        if case .recheck(let delay) = serverHealth.noteFailure(section.id, issue: issue, at: Date()) {
            scheduleServerRecheck(section.id, after: delay)
        }
    }

    /// The section to put on Home: one whose connection failure doesn't
    /// count yet keeps the rows Home already had for that server.
    func keepingRows(_ section: HomeServerSection, previous: HomeServerSection?) -> HomeServerSection {
        guard section.issue?.kind == .connection, !serverHealth.isConfirmedDown(section.id),
              let previous, !previous.rows.isEmpty else { return section }
        var kept = previous
        kept.issue = section.issue
        return kept
    }

    /// Checks the server again quietly after `delay` seconds, unless a
    /// recheck is already waiting or running.
    func scheduleServerRecheck(_ id: UUID, after delay: TimeInterval) {
        guard serverRechecks[id] == nil else { return }
        serverRechecks[id] = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            await self?.recheckServer(id)
            // Try Again cancels and replaces it; only clear our own entry.
            if !Task.isCancelled { self?.serverRechecks[id] = nil }
        }
    }

    /// Try Again on a server's "Can't connect": checks it now, waiting
    /// longer than Home does, and puts its rows on Home when it answers.
    func retryServer(_ server: ServerConfig) async {
        serverRechecks[server.id]?.cancel()
        serverRechecks[server.id] = nil
        await recheckServer(server.id)
    }

    /// Loads one server's Home section (`HomeLoader.recheckTimeout`) and
    /// puts it in place of the one on Home.
    func recheckServer(_ id: UUID) async {
        guard let server = servers.first(where: { $0.id == id }) else { return }
        let key = contentKey
        let section = await HomeLoader.check(homeSource(for: server), timeout: homeRecheckTimeout,
                                              log: AppModel.homeLoadLog)
        guard !Task.isCancelled, key == contentKey else { return }
        noteHomeResult(section)
        let current = home.sections(for: key).first { $0.id == id }
        home.replace(keepingRows(section, previous: current), key: key)
    }

    /// How long a recheck waits. UI tests shorten it with
    /// `-homeServerTimeout <seconds>` too.
    var homeRecheckTimeout: Duration {
        let override = UserDefaults.standard.double(forKey: "homeServerTimeout")
        return override > 0 ? .milliseconds(Int(override * 1000)) : HomeLoader.recheckTimeout
    }

    /// Launch or back in the foreground: the network gets a moment before
    /// failures count.
    func settleServerHealth() {
        serverHealth.beginSettling(at: Date(), for: Self.serverSettleDuration)
    }

    /// `ServerHealth.settleDuration`; UI tests change it with
    /// `-serverSettleSeconds <n>` (0 turns it off).
    nonisolated static var serverSettleDuration: TimeInterval {
        UserDefaults.standard.object(forKey: "serverSettleSeconds") == nil
            ? ServerHealth.settleDuration
            : UserDefaults.standard.double(forKey: "serverSettleSeconds")
    }
}
