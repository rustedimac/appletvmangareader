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
