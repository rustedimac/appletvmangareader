import Foundation

/// A hand-made group of Word List entries in the person's own order
/// (docs/WORD_LIST.md, "Playlists"). One entry can be in several.
public struct WordPlaylist: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Entry ids in the person's order. An id whose entry was removed is
    /// skipped when shown and comes back with Undo.
    public var entryIDs: [String]
    public var updatedAt: Date

    public init(id: UUID = UUID(), name: String, entryIDs: [String] = [], updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.entryIDs = entryIDs
        self.updatedAt = updatedAt
    }
}

extension WordList {
    public func playlist(_ id: UUID) -> WordPlaylist? { playlists?.first { $0.id == id } }

    /// A playlist's entries in its order.
    public func entries(in id: UUID) -> [WordListEntry] {
        guard let list = playlist(id) else { return [] }
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return list.entryIDs.compactMap { byID[$0] }
    }

    /// Adds an empty playlist at the end and returns its id.
    @discardableResult
    public mutating func addPlaylist(_ name: String, now: Date = Date()) -> UUID {
        let list = WordPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines), updatedAt: now)
        playlists = (playlists ?? []) + [list]
        return list.id
    }

    public mutating func renamePlaylist(_ id: UUID, to name: String, now: Date = Date()) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        editPlaylist(id, now) { $0.name = name }
    }

    public mutating func removePlaylist(_ id: UUID) {
        playlists?.removeAll { $0.id == id }
        if playlists?.isEmpty == true { playlists = nil }
    }

    /// Puts the entry at the end of the playlist, or takes it out.
    public mutating func setEntry(_ entryID: String, in id: UUID, _ on: Bool, now: Date = Date()) {
        editPlaylist(id, now) { list in
            list.entryIDs.removeAll { $0 == entryID }
            if on { list.entryIDs.append(entryID) }
        }
    }

    /// Undo for taking `removed` out of `old`: they're back where they were, and
    /// what changed since stays.
    public mutating func putBack(_ removed: Set<String>, in old: WordPlaylist, now: Date = Date()) {
        editPlaylist(old.id, now) { list in
            let kept = Set(list.entryIDs), before = Set(old.entryIDs)
            list.entryIDs = old.entryIDs.filter { kept.contains($0) || removed.contains($0) } + list.entryIDs.filter { !before.contains($0) }
        }
    }

    /// Moves the entry one place up (-1) or down (+1) among the shown ones.
    public mutating func move(_ entryID: String, in id: UUID, by step: Int, now: Date = Date()) {
        let shown = Set(entries(in: id).map(\.id))
        editPlaylist(id, now) { list in
            let ids = list.entryIDs.filter { shown.contains($0) }
            guard let at = ids.firstIndex(of: entryID), ids.indices.contains(at + step) else { return }
            let other = ids[at + step]
            guard let a = list.entryIDs.firstIndex(of: entryID), let b = list.entryIDs.firstIndex(of: other) else { return }
            list.entryIDs.swapAt(a, b)
        }
    }

    /// A backup's playlists: new ones join, the later copy of one wins.
    /// Returns how many changed.
    @discardableResult
    public mutating func mergePlaylists(_ incoming: [WordPlaylist]) -> Int {
        var changed = 0
        var lists = playlists ?? []
        for new in incoming {
            if let at = lists.firstIndex(where: { $0.id == new.id }) {
                guard new.updatedAt > lists[at].updatedAt else { continue }
                lists[at] = new
            } else {
                lists.append(new)
            }
            changed += 1
        }
        playlists = lists.isEmpty ? nil : lists
        return changed
    }

    private mutating func editPlaylist(_ id: UUID, _ now: Date, _ change: (inout WordPlaylist) -> Void) {
        guard let at = playlists?.firstIndex(where: { $0.id == id }) else { return }
        change(&playlists![at])
        playlists![at].updatedAt = now
    }
}
