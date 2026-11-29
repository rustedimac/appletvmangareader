import Foundation
import MangaCore

extension AppModel {
    /// Why `server`'s series aren't showing, from the last Home load for
    /// this profile and these settings. Home loads every server, so this
    /// covers them all. Nil while it loads or when it works.
    func serverIssue(for server: ServerConfig) -> ServerIssue? {
        home.sections(for: contentKey).first { $0.id == server.id }?.issue
    }

    /// Servers with a problem, for the "!" badge on the Library tab.
    var serversWithIssues: [ServerConfig] {
        servers.filter { serverIssue(for: $0) != nil }
    }

    /// Loads every server in parallel and shows each one's rows as soon
    /// as they arrive, so a slow or offline server doesn't hold up the
    /// others. Until a server answers, its rows from the last load stay
    /// (same servers, libraries and logins only).
    func reloadHome() async {
        let key = contentKey
        let servers = self.servers
        var reload = home.beginReload(key: key, order: servers.map(\.id))
        // Queued progress goes up first so Continue Reading is current.
        await syncPendingProgress()
        guard !Task.isCancelled, home.isCurrent(reload) else { return }
        // Filtered clients cache the hidden ids, so the feeds reuse them.
        await refreshHiddenSeries()
        guard !Task.isCancelled, home.isCurrent(reload) else { return }
        let sources = servers.map { server in
            let syncs = syncsProgress(to: server.id)
            return HomeSource(server: client(for: server), includeContinueReading: syncs,
                              localContinueReading: syncs ? [] : localContinueReading(for: server))
        }
        for await (_, section) in HomeLoader.each(sources) {
            guard !Task.isCancelled, home.isCurrent(reload) else { return }
            home.receive(section, in: &reload)
        }
        guard !Task.isCancelled, home.isCurrent(reload) else { return }
        home.finish(reload)
        // The Top Shelf's Continue Reading includes the servers' rows.
        scheduleTopShelf()
        // A Caught Up series that shows up with unread chapters isn't anymore.
        pruneCaughtUp(seenIn: home.sections.flatMap { $0.rows.flatMap(\.series) })
    }
}
