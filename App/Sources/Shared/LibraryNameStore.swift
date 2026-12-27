import Foundation
import Observation
import MangaCore

/// Library and category names by server, for the line under Home posters
/// ("Kavita · Manga"). A series carries only its library's id, so each
/// server's `categories()` is loaded once, the first time a Home poster
/// from it appears, and kept for the session. Until it loads, or when it
/// fails, the poster shows the server's name alone.
@MainActor
@Observable
final class LibraryNameStore {
    private(set) var names: [UUID: [String: String]] = [:]
    @ObservationIgnored private var inFlight: Set<UUID> = []
    /// The Mac's sidebar: a server's libraries in their order, and what they
    /// were loaded with (`AppModel.clientKey(for:)`: a sync doesn't change it,
    /// and another login forgets them).
    private var libraries: [UUID: (key: String, list: [MangaCategory])] = [:]

    func forget(_ server: UUID) { (libraries[server], lists[server]) = (nil, nil) }

    /// None that were loaded with another pick or content filter.
    func libraries(of server: UUID, key: String) -> [MangaCategory] {
        libraries[server].map { $0.key == key ? $0.list : [] } ?? []
    }

    func keep(_ list: [MangaCategory], of server: UUID, key: String) {
        libraries[server] = (key, list)
        issues[server] = nil
    }

    /// The Mac's sidebar: which of reading lists, collections and smart filters
    /// a server has any of; nil until it was asked.
    private var lists: [UUID: (key: String, kinds: [ServerCollectionKind])] = [:]
    func lists(of server: UUID, key: String) -> [ServerCollectionKind]? { lists[server].flatMap { $0.key == key ? $0.kinds : nil } }
    func keep(_ kinds: [ServerCollectionKind], of server: UUID, key: String) { lists[server] = (key, kinds) }

    /// Why a server's libraries didn't load the last time they were asked for.
    private var issues: [UUID: ServerIssue] = [:]
    func issue(of server: UUID) -> ServerIssue? { issues[server] }
    func failed(_ server: UUID, _ issue: ServerIssue) { if !issue.interrupted { issues[server] = issue } }

    func name(server: UUID, library: String?) -> String? {
        guard let library else { return nil }
        return names[server]?[library]
    }

    /// Loads the server's library names unless they're saved or loading.
    /// A failed load isn't retried this session.
    func request(server: UUID, client: MangaServer) {
        guard names[server] == nil, inFlight.insert(server).inserted else { return }
        Task { [weak self] in
            let list = (try? await client.categories()) ?? []
            guard let self else { return }
            self.names[server] = Dictionary(list.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            self.inFlight.remove(server)
        }
    }
}
