import Foundation
import MangaCore

/// Home's last rows per profile and set of servers, kept between launches
/// (`HomeRowsCache`) so a cold launch shows them at once and replaces them
/// in place as the servers answer (John, 2026-12-09). Read once at launch;
/// written after each finished Home reload, off the main thread. Guests'
/// rows are never kept, and UI tests keep nothing on disk.
@MainActor
final class HomeRowsStore {
    typealias Entry = HomeRowsCache.Entry

    private(set) var entries: [String: Entry] = [:]
    /// Where rows are kept between launches; nil keeps them in memory.
    private let fileURL: URL?
    private var pendingSave: Task<Void, Never>?
    var now: () -> Date = Date.init

    init(fileURL: URL? = HomeRowsCache.defaultURL) {
        self.fileURL = fileURL
        // Read once, so the first frame of Home has rows.
        if let fileURL { entries = HomeRowsCache.load(from: fileURL) }
    }

    func entry(forKey key: String) -> Entry? { entries[key] }

    /// Keeps `sections` as the rows for `key`.
    func save(_ sections: [HomeServerSection], forKey key: String) {
        let entry = Entry(sections: sections, savedAt: now())
        guard !entry.rows.isEmpty else { return }
        entries[key] = entry
        scheduleSave()
    }

    /// Forgets every saved Home that includes the server, e.g. after its
    /// login changed or it was removed: another account can see other
    /// series.
    func forget(server id: UUID) {
        let keys = entries.filter { $0.value.serverIDs.contains(id) }.map(\.key)
        guard !keys.isEmpty else { return }
        for key in keys { entries[key] = nil }
        scheduleSave()
    }

    /// Writes once a burst of reloads settles, off the main thread.
    private func scheduleSave() {
        guard let fileURL else { return }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            let snapshot = self.entries
            await Task.detached(priority: .utility) {
                try? HomeRowsCache.save(snapshot, to: fileURL)
            }.value
        }
    }
}

extension AppModel {
    /// The `HomeRowsStore` key for what Home shows now: the profile, and for
    /// each server the client key (addresses, picked libraries, content
    /// filter) and whether progress syncs to it. Unlike `contentKey` it
    /// holds no hash values, so it's the same on the next launch. Nil for a
    /// guest, whose rows are never kept.
    var homeRowsKey: String? {
        guard !isGuest else { return nil }
        return ([activeProfile.id.uuidString]
                + servers.map { "\(clientKey(for: $0))|\(syncsProgress(to: $0.id))" })
            .joined(separator: ",")
    }

    /// Before Home's first load for what's on screen: the rows saved at an
    /// earlier launch, shown as if loaded (the splash ends, no spinner),
    /// for the reload to replace in place.
    func restoreSavedHomeRows() {
        guard let rowsKey = homeRowsKey, let entry = homeRows.entry(forKey: rowsKey) else { return }
        home.restore(entry.sections(for: servers), key: contentKey)
    }

    /// After a reload: keeps the rows for the next launch.
    func saveHomeRows() {
        guard let rowsKey = homeRowsKey else { return }
        homeRows.save(home.sections(for: contentKey), forKey: rowsKey)
    }
}
