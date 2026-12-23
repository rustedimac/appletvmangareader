import Foundation

extension AppState {
    /// Whether `profile` imports the library or section `series` is in. An OPDS section may have been picked while
    /// another address answered than when the series was listed.
    public func imports(_ series: SeriesSummary, profile: UUID) -> Bool {
        let settings = serverSettings(profile: profile, server: series.ref.serverID)
        if settings.includes(series) { return true }
        guard let ids = series.memberCategoryIDs, let server = server(series.ref.serverID), server.kind == .opds,
              server.hasAlternateAddresses else { return false }
        return settings.includes(categories: ids.flatMap { id in
            server.addresses.map { ServerAddressRouter.rewrite(id, for: server, to: $0) }
        })
    }

    /// The section and series ids `profile` has something saved under on an OPDS server, the ones a listing takes
    /// first (`OPDSClient.savedIDs`): the series read last, and the section with the strictest level.
    public func savedIDs(server: UUID, profile: UUID) -> [String] {
        let data = profileData[profile.uuidString] ?? ProfileData()
        let prefix = server.uuidString + "|"
        func ids(_ keys: [String]) -> [String] { keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) } }

        let read = data.progress.filter { $0.key.hasPrefix(prefix) }
            .sorted { ($0.value.updatedAt, $0.key) > ($1.value.updatedAt, $1.key) }
        var series = data.favorites.map(\.series.ref)
        series += (data.readingLists?.lists ?? []).flatMap { $0.items.map(\.ref) }
        series += data.bookmarks.map(\.series.ref) + data.bookHighlights.map(\.series.ref)

        // An Adult section has its level through the profile's age limit.
        var sections = rules.levels(server: server, under: contentFilter(profile: profile, server: server))
            .sorted { ($0.value, $0.key) > ($1.value, $1.key) }.map(\.key)
        sections += rules.adultCategoryIDs(server: server).sorted() + rules.untrackedCategoryIDs(server: server).sorted()
        sections += (selectedCategories(profile: profile, server: server) ?? []).sorted()
        sections += ids(data.browse?.libraries.keys.sorted() ?? [])
        // Where the saved series were listed, so that a level or a choice made later reaches them; the main address first.
        let main = self.server(server)?.baseURL
        func isAtMain(_ id: String) -> Bool { main.flatMap { URL(string: id)?.isSameOrigin(as: $0) } ?? false }
        let listedIn = Set((data.favorites.map(\.series) + read.compactMap(\.value.series))
            .filter { $0.ref.serverID == server }.compactMap(\.libraryID))
        sections += listedIn.filter(isAtMain).sorted() + listedIn.sorted()

        return ids(read.map(\.key)) + series.filter { $0.serverID == server }.map(\.seriesID)
            + ids(data.readerOverrides.keys.sorted()) + sections
    }

    /// The chapter ids saved under one series, the one being read first.
    public func savedChapterIDs(_ series: SeriesRef, profile: UUID) -> [String] {
        let data = profileData[profile.uuidString] ?? ProfileData()
        var ids: [String] = []
        if let progress = data.progress[series.storageKey] {
            ids = [progress.chapterID] + progress.readChapterIDs.sorted() + progress.unreadChapterIDs.sorted()
        }
        ids += data.bookmarks.filter { $0.series.ref == series }.map(\.chapterID)
        ids += data.bookHighlights.filter { $0.series.ref == series }.map(\.chapterID)
        // New chapters already announced (`FavoriteUpdates`).
        ids += data.favorites.first { $0.series.ref == series }?.updates?.chapters.map(\.id) ?? []
        return ids
    }
}
