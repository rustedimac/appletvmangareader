import Foundation
import MangaCore

extension AppModel {
    /// Adds two offline demo servers ("Demo Kavita" and "Demo Suwayomi")
    /// backed by `SampleLibraryServer`. Used by UI tests launched with
    /// `-uiTesting -demoServers`, so browsing screens have content.
    /// With `-demoProgress`, every series starts with chapters 1 and 2 read
    /// and chapter 3 at page 6. With `-demoContinueReading`, the first six
    /// series of each server are on Continue Reading at different places
    /// (`SampleLibraryServer.seedContinueReading`). With `-demoSignedOut`, Demo Kavita answers
    /// every call with "needs a login": Home shows only Demo Suwayomi's rows
    /// and the Library tab gets its "!" badge (`ServerIssue`). `-demoLatency 4000` makes every
    /// demo call take that many milliseconds (a slow LAN server).
    func installDemoServers() {
        var demos: [String: SampleLibraryServer] = [:]
        // `-demoOwnProgress`: each profile has an account of its own on the
        // demo servers, as on Kavita. Without it they share one.
        let ownProgress = ProcessInfo.processInfo.arguments.contains("-demoOwnProgress")
        let seedsProgress = ProcessInfo.processInfo.arguments.contains("-demoProgress")
        let seedsContinueReading = ProcessInfo.processInfo.arguments.contains("-demoContinueReading")
        let signedOut = ProcessInfo.processInfo.arguments.contains("-demoSignedOut")
        let manyCategories = ProcessInfo.processInfo.arguments.contains("-demoManyCategories")
        // `-demoReleases`: Demo Suwayomi's series 1 has two release groups.
        let releases = ProcessInfo.processInfo.arguments.contains("-demoReleases")
        let longText = ProcessInfo.processInfo.arguments.contains("-demoLongText")
        // `-demoVolumes`: Demo Kavita's chapters come in volumes of two.
        let volumes = ProcessInfo.processInfo.arguments.contains("-demoVolumes")
        let updates = ProcessInfo.processInfo.arguments.contains("-demoUpdates")
        let weekly = ProcessInfo.processInfo.arguments.contains("-demoUpcoming")
        let latency = UITestingSeed.value(after: "-demoLatency").flatMap { Int($0) }.map { Duration.milliseconds($0) }
        // `-demoSeriesCount <n>` and `-demoCoverBase <url>`: a bigger library
        // with covers served from the Mac (GridScrollSpeedUITests).
        let seriesCount = UITestingSeed.value(after: "-demoSeriesCount").flatMap { Int($0) } ?? 90
        SampleLibraryServer.coverBase = UITestingSeed.value(after: "-demoCoverBase").flatMap(URL.init(string:))
        // `-demoPageCounts`: listings count pages, not chapters, as Kavita's do.
        SampleLibraryServer.listsPages = ProcessInfo.processInfo.arguments.contains("-demoPageCounts")
        makeClient = { [unowned self] config, _, scope, _ in
            // Scoped copies of one instance per server share its progress.
            let account = ownProgress ? "\(config.id)|\(self.loginProfileID)" : "\(config.id)"
            let base = demos[account] ?? {
                let failure: MangaError? = signedOut && config.kind == .kavita ? .missingCredential : nil
                let server = SampleLibraryServer(config: config, seriesCount: seriesCount, latency: latency ?? .milliseconds(150), failure: failure)
                if seedsProgress { server.seedProgress(read: 2, inProgressPage: 5) }
                if seedsContinueReading { server.seedContinueReading() }
                // `-demoManyCategories` gives Demo Kavita more categories
                // than fit on one row.
                if manyCategories && config.kind == .kavita { server.extraCategories = 8 }
                if releases && config.kind == .suwayomi { server.mixesReleases = true }
                // `-demoLongText`: those chapters get titles and team
                // names too long for a row (FullTextUITests).
                if longText && config.kind == .suwayomi { server.usesLongText = true }
                if volumes && config.kind == .kavita { server.groupsVolumes = true }
                // `-demoUpdates`: new chapters for `-demoFavorites`.
                if updates && config.kind == .kavita { server.hasNewChapters = true }
                // `-demoUpcoming`: a chapter a week.
                if weekly && config.kind == .kavita { server.hasWeeklyChapters = true }
                return server
            }()
            demos[account] = base
            return base.scoped(to: scope)
        }
        // Kavita sign-in accepts reader / secret.
        kavitaSignIn = { _, username, password, _ in
            if let latency { try await Task.sleep(for: latency) }
            guard username.lowercased() == "reader", password == "secret" else { throw MangaError.unauthorized }
            return ServerCredential(apiKey: "demo-key", username: "reader")
        }
        let base = URL(string: "https://demo.invalid")!
        // `-demoKavitaName <name>` names the demo Kavita server (long-name
        // layout tests).
        let kavitaName = UITestingSeed.value(after: "-demoKavitaName") ?? "Demo Kavita"
        // `-demoOneServer` adds Demo Kavita only, so the Library tab opens
        // its library directly (no server list).
        let oneServer = ProcessInfo.processInfo.arguments.contains("-demoOneServer")
        let demoServers: [(ServerKind, String)] = oneServer
            ? [(.kavita, kavitaName)]
            : [(.kavita, kavitaName), (.suwayomi, "Demo Suwayomi")]
        for (kind, name) in demoServers
        where !servers.contains(where: { $0.name == name }) {
            try? saveServer(ServerConfig(kind: kind, name: name, baseURL: base), credential: nil)
        }
        // `-demoFinished 1` marks Demo Kavita's series 1 fully read.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-demoFinished"), i + 1 < args.count,
           let server = servers.first(where: { $0.name == kavitaName }) {
            (client(for: server).unfiltered as? SampleLibraryServer)?.markAllRead(seriesID: args[i + 1])
        }
        // `-demoOnDeck` puts Demo Kavita's series 1 (or the number after it), chapter 3, On Deck
        // (iPhone/iPad); `-demoOnDeck epub` as an EPUB, for the Read Aloud
        // controls (`-demoReadAloud`).
        if let i = args.firstIndex(of: "-demoOnDeck"), let server = servers.first(where: { $0.name == kavitaName }) {
            let asBook = i + 1 < args.count && args[i + 1] == "epub"
            // `-demoOnDeck 2`: series 2 instead of 1.
            let seriesID = i + 1 < args.count && Int(args[i + 1]) != nil ? args[i + 1] : "1"
            Task { await seedDemoOnDeck(server: server, seriesID: seriesID, asBook: asBook) }
        }
        // `-demoReleaseBookmark` (with `-demoReleases`): a bookmark on Demo
        // Suwayomi's series 1, so its page has both the Bookmarks strip and
        // the Release menu (series page focus tests).
        if args.contains("-demoReleaseBookmark"), let server = servers.first(where: { $0.name == "Demo Suwayomi" }) {
            var summary = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: "1"),
                                        title: SampleLibraryServer.title(for: 1), coverURL: nil, libraryID: "all")
            summary.authors = SampleLibraryServer.authors(for: 1)
            let profile = activeProfile.id
            update { s in
                s.setBookmark(Bookmark(series: summary, chapterID: "1-2L", chapterTitle: "Chapter 2", chapterNumber: 2,
                                       page: 4, createdAt: Date(timeIntervalSince1970: 1_750_000_000)), true, profile: profile)
            }
        }
        // `-demoManyTags`: every series has a dozen genres, so the series
        // page's tags wrap to more than one row.
        if args.contains("-demoManyTags") { SampleLibraryServer.manyTags = true }
        // `-demoReadingStyleWait <ms>`: the demo servers take this long to
        // say how a series reads, which the reader asks as it opens.
        if let wait = UITestingSeed.value(after: "-demoReadingStyleWait").flatMap({ Int($0) }) {
            SampleLibraryServer.readingStyleWait = .milliseconds(wait)
        }
        // `-demoChapterGrid`: series pages start with their chapters as a
        // grid of covers (Chapter Layout: Grid).
        if args.contains("-demoChapterGrid") { updateBrowse { $0.chapterLayout = .grid } }
    }

    private func seedDemoOnDeck(server: ServerConfig, seriesID: String, asBook: Bool) async {
        let ref = SeriesRef(serverID: server.id, seriesID: seriesID)
        guard let detail = try? await seriesDetail(ref), detail.chapters.count > 2 else { return }
        var summary = detail.summary
        summary.authors = detail.authors
        var chapter = detail.chapters[2]
        if asBook { chapter.format = .epub }
        noteReaderClosed(series: summary, chapter: chapter, chapterCount: detail.chapters.count, isLastChapter: false,
                         chapterFinished: false, page: 5, pageCount: chapter.pageCount)
    }
}
