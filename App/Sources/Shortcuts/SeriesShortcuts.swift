import AppIntents
import MangaCore

// A series by name (docs/SHORTCUTS.md): "Read <series> in Ato Reader".
// English Siri hears Japanese titles loosely, so a series answers to every
// name the app knows for it (the server's title, and the titles of its
// AniList / MyAnimeList links, usually romaji or English), matched
// forgivingly (`SpokenNameMatcher`). Siri knows the recent and favorite
// series ahead of time; any other one is found when asked, locally first,
// then by the servers' own search (which also matches their alternate
// titles). When nothing is sure, Siri lists the matches to pick from, and
// "Read a series" asks which, by voice or typing. Names are automatic only
// (John, 2026-12-04: no one sets a name by hand).

struct SeriesEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Series"
    static let defaultQuery = SeriesEntityQuery()

    /// `SeriesRef.storageKey`: server id, "|", series id.
    let id: String
    let title: String
    let serverName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(serverName)")
    }

    var ref: SeriesRef? { Self.ref(from: id) }

    static func ref(from id: String) -> SeriesRef? {
        guard let bar = id.firstIndex(of: "|"), let server = UUID(uuidString: String(id[..<bar])) else { return nil }
        let seriesID = String(id[id.index(after: bar)...])
        return seriesID.isEmpty ? nil : SeriesRef(serverID: server, seriesID: seriesID)
    }

    @MainActor
    init(_ series: SeriesSummary, model: AppModel) {
        id = "\(series.ref.serverID.uuidString)|\(series.ref.seriesID)"
        title = series.title
        serverName = model.state.server(series.ref.serverID)?.name ?? ""
    }
}

struct SeriesEntityQuery: EntityStringQuery {
    /// At most this many matches go back to Siri.
    static let limit = 10

    func entities(for identifiers: [String]) async throws -> [SeriesEntity] {
        await MainActor.run {
            guard let model = ShortcutRouter.shared.model, !model.shortcutsLocked else { return [] }
            let known = Dictionary(model.shortcutSeries.map { (SeriesEntity($0, model: model).id, $0) },
                                   uniquingKeysWith: { a, _ in a })
            // A shortcut saved with a series that's no longer recent still
            // runs: its title from what the profile last saw of it.
            return identifiers.compactMap { id in
                if let series = known[id] { return SeriesEntity(series, model: model) }
                guard let ref = SeriesEntity.ref(from: id), model.state.server(ref.serverID) != nil else { return nil }
                let summary = model.state.knownSummary(ref, profile: model.activeProfile.id)
                    ?? SeriesSummary(ref: ref, title: "Series", coverURL: nil)
                // Blurred since the shortcut was saved: Siri never says it.
                guard !model.isBlurred(summary) else { return nil }
                return SeriesEntity(summary, model: model)
            }
        }
    }

    func suggestedEntities() async throws -> [SeriesEntity] {
        await MainActor.run {
            guard let model = ShortcutRouter.shared.model, !model.shortcutsLocked else { return [] }
            return model.shortcutSeries.prefix(SeriesShortcutsLimits.suggested).map { SeriesEntity($0, model: model) }
        }
    }

    func entities(matching string: String) async throws -> [SeriesEntity] {
        try await ShortcutRouter.shared.findSeries(named: string)
    }
}

enum SeriesShortcutsLimits {
    /// Series Siri learns ahead of time (recent first, then favorites).
    static let suggested = 50
}

extension AppModel {
    /// Series the profile already knows, most recent first: History, then
    /// favorites. Both already leave out what the content filter hides;
    /// Blurred ones are left out too, so Siri never says their titles.
    var shortcutSeries: [SeriesSummary] {
        var seen = Set<SeriesRef>()
        let all = state.history(profile: activeProfile.id, gates: contentGates).map(\.series) + favorites.map(\.series)
        return all.filter { seen.insert($0.ref).inserted && !isBlurred($0) }
    }

    /// Every name a series answers to: its title and its tracker links'.
    func spokenNames(_ series: SeriesSummary) -> [String] {
        [series.title] + trackerLinks(series.ref).values.map(\.title)
    }
}

extension ShortcutRouter {
    /// Series matching a spoken or typed name: known ones first (forgiving
    /// match on every name), then the servers' search.
    func findSeries(named query: String) async throws -> [SeriesEntity] {
        let model = try await readyModel()
        guard let q = CrossServerSearch.normalize(query) else { return [] }
        var found = SpokenNameMatcher.rank(model.shortcutSeries, query: q) { model.spokenNames($0) }
        if found.count < SeriesEntityQuery.limit {
            let servers = model.servers.map { model.client(for: $0) }
            let searched = await CrossServerSearch.run(q, on: servers).flatMap(\.series)
            let known = Set(found.map(\.ref))
            found += searched.filter { !known.contains($0.ref) && !model.isBlurred($0) }
        }
        return found.prefix(SeriesEntityQuery.limit).map { SeriesEntity($0, model: model) }
    }
}

struct ReadSeriesIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Series"
    static let description: IntentDescription? = IntentDescription("Opens a series in the reader where you left off, or at its first unread chapter.")
    static let openAppWhenRun = true

    @Parameter(title: "Series", requestValueDialog: "Which series?")
    var series: SeriesEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Read \(\.$series)")
    }

    init() {}

    init(series: SeriesEntity) {
        self.series = series
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await ShortcutRouter.shared.readyModel()
        guard let ref = series.ref, model.state.server(ref.serverID) != nil else {
            return .result(dialog: "That series isn't on your servers any more.")
        }
        let progress = model.state.progress(ref, profile: model.activeProfile.id)
        let finished = progress.map { $0.readChapterIDs.contains($0.chapterID) } ?? true
        let chapter = (progress?.chapterID).flatMap { finished || $0.isEmpty ? nil : $0 }
        ShortcutRouter.shared.send(.link(.read(ref, chapterID: chapter ?? "", page: chapter == nil ? nil : progress?.page,
                                              profile: model.activeProfile.id)))
        return .result(dialog: "Opening \(series.title).")
    }
}
