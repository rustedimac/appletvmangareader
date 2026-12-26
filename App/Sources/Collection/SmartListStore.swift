import Foundation
import Observation
import MangaCore

/// What smart lists with Only Favorites off last matched
/// (`SmartListMatches`): one file per list in Caches, so a list opens with
/// its series and refreshes behind them. Never part of the saved state.
/// UI tests keep nothing on disk.
@MainActor
@Observable
final class SmartListStore {
    private(set) var lists: [UUID: SmartListMatches] = [:]
    @ObservationIgnored let listings = SmartListLibrary.Listings()
    @ObservationIgnored private let folder: URL?
    @ObservationIgnored private var restored: Set<UUID> = []

    init(onDisk: Bool) {
        folder = onDisk ? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("SmartLists", isDirectory: true) : nil
    }

    private func file(_ id: UUID) -> URL? { folder?.appendingPathComponent("\(id.uuidString).json") }

    /// Reads a list's saved matches, the first time it's asked for.
    func restore(_ id: UUID) async {
        guard let url = file(id), restored.insert(id).inserted else { return }
        let saved = await Task.detached { () -> SmartListMatches? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(SmartListMatches.self, from: data)
        }.value
        if lists[id] == nil { lists[id] = saved }
    }

    /// `kept` false (a guest) holds them in memory only.
    func save(_ matches: SmartListMatches, for id: UUID, kept: Bool) {
        lists[id] = matches
        guard kept, let url = file(id) else { return }
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(matches).write(to: url, options: .atomic)
        }
    }

    func delete(_ id: UUID) {
        lists[id] = nil
        if let url = file(id) { try? FileManager.default.removeItem(at: url) }
    }

    /// Forgets every list of a profile, or that asked a server: the profile
    /// was removed, or another login can see other series. Both are in the
    /// list's key, so files not read yet are searched for it.
    func forget(_ owner: UUID) {
        let text = owner.uuidString
        lists = lists.filter { !$0.value.key.contains(text) }
        guard let folder else { return }
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where (try? Data(contentsOf: url))?.range(of: Data(text.utf8)) != nil {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Something on a server was read: lists ask again when next shown.
    func progressChanged(on server: UUID) async {
        for id in lists.keys { lists[id]?.savedAt = .distantPast }
        await listings.forget(server: server)
    }
}

extension AppModel {
    /// What a smart list's matches depend on: the profile, its rules and
    /// sort (the limit cuts after the sort), and each server's libraries
    /// and content filter. Not the logins (`credentialRevision` goes up with
    /// every sync, and a server that's off would lose its series): a changed
    /// login forgets the list. Nil for a list that isn't from the whole
    /// library.
    func smartListKey(_ id: UUID) -> String? {
        guard let rules = readingList(id)?.rules, !rules.onlyFavorites else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let sort = listSort(id)
        return ([activeProfile.id.uuidString, String(decoding: (try? encoder.encode(rules)) ?? Data(), as: UTF8.self),
                 "\(sort.key.rawValue) \(sort.ascending) \(sort.seed ?? 0)"] + servers.map(clientKey(for:)))
            .joined(separator: "|")
    }

    /// The `.task(id:)` around `loadSmartList`.
    func smartListTaskID(_ id: UUID) -> String? { smartListKey(id).map { "\($0)|\(credentialRevision)" } }

    /// The profile's last matches for a list, also while newer ones load.
    func smartListMatches(_ id: UUID) -> SmartListMatches? {
        smartLists.lists[id].flatMap { $0.key.hasPrefix(activeProfile.id.uuidString) ? $0 : nil }
    }

    /// Whether the list's matches are still being found for its rules as
    /// they are now.
    func smartListIsCounting(_ id: UUID) -> Bool {
        smartListKey(id).map { $0 != smartListMatches(id)?.key } ?? false
    }

    /// Asks the servers which series a list from the whole library holds,
    /// unless that was done in the last few minutes. `delay` lets quick
    /// changes on the Rules page settle first. `recounts` false also leaves
    /// a recent estimate alone, where many lists load at once.
    func loadSmartList(_ id: UUID, after delay: Duration = .zero, recounts: Bool = true) async {
        guard let key = smartListKey(id), let task = smartListTaskID(id), let rules = readingList(id)?.rules else { return }
        await smartLists.restore(id)
        let kept = smartListMatches(id)
        if let kept, kept.key == key, recounts ? kept.isFresh() : kept.isRecent() { return }
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
        let sources = servers.map {
            SmartListLibrary.Source(server: client(for: $0), key: "\(clientKey(for: $0))|\(credentialRevision)")
        }
        let found = await SmartListLibrary.run(
            rules, sort: listSort(id), on: sources, key: key, previous: kept,
            local: .init(counts: seriesCounts.counts, lastRead: seriesLastRead,
                         saveCounts: { [seriesCounts] in seriesCounts.save($0) }),
            listings: smartLists.listings)
        // The rules or a login changed meanwhile, or the page closed: a newer run answers.
        guard !Task.isCancelled, task == smartListTaskID(id) else { return }
        smartLists.save(found, for: id, kept: !isGuest)
    }

    /// The Rules page's Matches row: exact for Favorites, else what the
    /// servers said, "About" when they couldn't say for every series.
    func smartListCountLabel(_ id: UUID) -> String {
        guard let rules = readingList(id)?.rules else { return "" }
        if rules.onlyFavorites { return SmartListMatches.label(total: listEntries(id).count, limit: rules.limit) }
        guard !smartListIsCounting(id), let found = smartListMatches(id) else { return "Counting\u{2026}" }
        return SmartListMatches.label(total: found.total, limit: rules.limit, isEstimate: found.isEstimate)
    }

    /// "Not included: Attic (didn't answer)."
    func smartListLeftOut(_ id: UUID) -> String? {
        guard readingList(id)?.rules?.onlyFavorites == false, !smartListIsCounting(id) else { return nil }
        return smartListMatches(id)?.leftOutLine(servers: servers)
    }

    /// The value picker's names for a list from the whole library, by name:
    /// what the servers list, without the genres and people Hidden for the
    /// profile.
    func smartListLibrarySuggestions(_ field: SmartListField) async -> [SmartListSuggestion] {
        let names: [String]
        switch field {
        case .genre: names = await browseFacets().filter { $0.kind != .tag }.map(\.name)
        case .tag: names = await browseFacets().filter { $0.kind == .tag }.map(\.name)
        case .author: names = await browsePeople().filter { $0.roles.isEmpty || $0.roles.contains(.writer) }.map(\.name)
        case .language: names = LibraryFilter.genreList(await browseLanguages().values.joined().compactMap(SeriesFacts.languageName))
        case .status: names = ["Ongoing", "Completed", "Hiatus", "Cancelled"]
        case .format: names = ContentFormat.allCases.map(\.browseTitle)
        case .server: names = servers.map(\.name)
        default: names = []
        }
        return names.map { SmartListSuggestion(value: $0, count: 0) }
    }

    /// When the profile last read each series.
    var seriesLastRead: [SeriesRef: Date] {
        let progress = state.profileData[activeProfile.id.uuidString]?.progress ?? [:]
        return Dictionary(progress.values.compactMap { p in
            p.updatedAt == .distantPast ? nil : p.series.map { ($0.ref, p.updatedAt) }
        }, uniquingKeysWith: max)
    }
}
