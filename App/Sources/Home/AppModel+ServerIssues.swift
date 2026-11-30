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
}
