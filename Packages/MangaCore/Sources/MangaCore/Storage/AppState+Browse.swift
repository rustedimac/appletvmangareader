import Foundation

/// A profile's default for manga, and for PDFs once it has its own.
public struct ReaderDefaults: Equatable, Sendable {
    public var main: ReaderSettings
    public var pdf: ReaderSettings?

    public init(main: ReaderSettings = ReaderSettings.default.normalizedPairing, pdf: ReaderSettings? = nil) {
        self.main = main
        self.pdf = pdf
    }
}

/// Per-profile browsing preferences (`BrowsePreferences`): Home layout,
/// per-library sort / reading style / grid order, poster size, Continue
/// Reading dismissals and the Up to Date row.
public extension AppState {
    func browse(profile: UUID) -> BrowsePreferences {
        profileData[profile.uuidString]?.browse ?? BrowsePreferences()
    }

    mutating func updateBrowse(profile: UUID, _ body: (inout BrowsePreferences) -> Void) {
        mutateData(profile) { data in
            var prefs = data.browse ?? BrowsePreferences()
            body(&prefs)
            data.browse = prefs.isDefault ? nil : prefs
        }
    }

    // MARK: Reader settings by library

    /// The settings a series opens with when it has none of its own: the
    /// profile default, with its library's reading style applied.
    ///
    /// PDFs start from their own default once the profile has one
    /// (`pdfReaderSettings(profile:)`). Until then they, like EPUB and text
    /// books, read left to right unless their library has a reading style
    /// (John, 2026-12-03): the profile default is set for manga, which
    /// mostly reads right to left. A series' own settings still win
    /// (`readerSettings(for:profile:)`).
    ///
    /// `layout`: the page layout of a device that keeps its own (the Mac), in
    /// place of the profile's. Not for PDFs.
    func defaultReaderSettings(for series: SeriesSummary, profile: UUID, layout: PageLayout? = nil) -> ReaderSettings {
        let data = profileData[profile.uuidString]
        let pdf = series.format == .pdf ? data?.pdfReaderSettings : nil
        var main = data?.defaultReaderSettings ?? .default
        if let layout, series.format != .pdf { main.layout = layout }
        var base = (pdf.map(main.withPages(of:)) ?? main).normalizedPairing
        guard let style = browse(profile: profile).readingStyle(for: series) else {
            if let serverStyle = ServerReadingStyle.style(for: series) {
                return ServerReadingStyle.apply(serverStyle, to: base,
                                                factoryDirection: pdf == nil ? .rightToLeft : .leftToRight)
            }
            if pdf == nil, series.format?.readsLeftToRightByDefault == true { base.direction = .leftToRight }
            return base
        }
        return style.apply(to: base)
    }

    /// The default for PDFs: the profile's own PDF settings, or until it
    /// changes one, its Default Reader Settings read left to right.
    func pdfReaderSettings(profile: UUID) -> ReaderSettings {
        let data = profileData[profile.uuidString]
        let main = data?.defaultReaderSettings ?? .default
        return (data?.pdfReaderSettings.map(main.withPages(of:)) ?? main.with(\.direction, .leftToRight)).normalizedPairing
    }

    /// From here on PDFs keep their own page settings, whatever happens to
    /// the profile default. The settings every page reader shares (taps,
    /// zoom, Look Up) still come from it.
    mutating func setPDFReaderSettings(_ settings: ReaderSettings, profile: UUID) {
        mutateData(profile) { $0.pdfReaderSettings = settings.normalizedPairing }
    }

    /// The profile's manga and PDF defaults, to put back or reset together.
    func readerDefaults(profile: UUID) -> ReaderDefaults {
        let data = profileData[profile.uuidString]
        return ReaderDefaults(main: (data?.defaultReaderSettings ?? .default).normalizedPairing, pdf: data?.pdfReaderSettings)
    }

    mutating func setReaderDefaults(_ defaults: ReaderDefaults, profile: UUID, keepsLayout: Bool = false) {
        setDefaultReaderSettings(defaults.main, profile: profile, keepsLayout: keepsLayout)
        mutateData(profile) { $0.pdfReaderSettings = defaults.pdf }
    }

    /// Set as Default in the reader: `settings` for every series of this
    /// one's kind. From a PDF, the page settings go to the PDF default and
    /// the shared ones to every reader; manga's pages stay as they are.
    mutating func setDefaultReaderSettings(_ settings: ReaderSettings, from series: SeriesSummary, profile: UUID,
                                           keepsLayout: Bool = false) {
        guard series.format == .pdf else { return setDefaultReaderSettings(settings, profile: profile, keepsLayout: keepsLayout) }
        let main = profileData[profile.uuidString]?.defaultReaderSettings ?? .default
        setPDFReaderSettings(settings, profile: profile)
        setDefaultReaderSettings(settings.withPages(of: main), profile: profile)
    }

    /// The series' own settings on top of its library default: settings
    /// the series never changed follow the profile default live.
    func readerSettings(for series: SeriesSummary, profile: UUID, layout: PageLayout? = nil) -> ReaderSettings {
        let base = defaultReaderSettings(for: series, profile: profile, layout: layout)
        guard let override = profileData[profile.uuidString]?.readerOverrides[series.ref.storageKey] else { return base }
        return override.applied(to: base).normalizedPairing
    }

    /// Saves an edit made in the reader: only the settings that changed
    /// between `old` and `new` become the series' own, measured against
    /// its library default (`recordReaderSettingsChange(from:to:base:for:profile:)`).
    /// Its page layout stays until an edit changes it: the Mac's default differs
    /// from the other devices' (`layout`), so what equals one may not equal the other.
    mutating func recordReaderSettingsChange(from old: ReaderSettings, to new: ReaderSettings,
                                             for series: SeriesSummary, profile: UUID, layout: PageLayout? = nil) {
        recordReaderSettingsChange(from: old, to: new, base: defaultReaderSettings(for: series, profile: profile, layout: layout),
                                   keepsLayout: series.format != .pdf,
                                   for: series.ref, profile: profile)
    }

    // MARK: Continue Reading

    /// Continue Reading without finished series and those the profile
    /// removed from it (until it reads them again), and without those with
    /// Hide Activity on. A server's own counts say a series is finished
    /// only where the profile syncs its progress.
    func filterContinueReading(_ series: [SeriesSummary], profile: UUID) -> [SeriesSummary] {
        browse(profile: profile).filterContinueReading(
            series.filter { !hidesActivity(of: $0.ref, profile: profile) },
            lastRead: { progress($0, profile: profile)?.updatedAt },
            listingIsOwn: { serverSettings(profile: profile, server: $0.serverID).syncProgressToServer })
    }

    // MARK: Pick Up Again

    /// Series and books the profile started and hasn't read for
    /// `PickUpAgain.days`, the most recently read first, at most
    /// `PickUpAgain.limit`. Left out: finished ones (the saved listing
    /// says so, or it's in Up to Date), ones removed from Continue Reading
    /// and not read since, anything from a server or library the profile
    /// doesn't show, series with Hide Activity on, and series that aren't
    /// Visible (`gates`: each server's `MangaServer.seriesGate(for:)`).
    func pickUpAgain(profile: UUID, gates: [UUID: SeriesGate], now: Date = Date(), calendar: Calendar = .current) -> [SeriesSummary] {
        guard let before = calendar.date(byAdding: .day, value: -PickUpAgain.days, to: now) else { return [] }
        let prefs = browse(profile: profile)
        let caughtUp = Set(prefs.caughtUp.map(\.series.ref))
        let waiting: [(series: SeriesSummary, readAt: Date)] = (profileData[profile.uuidString]?.progress ?? [:]).compactMap { key, p in
            guard let series = p.series, series.ref.storageKey == key, p.updatedAt != .distantPast, p.updatedAt <= before,
                  !p.chapterID.isEmpty || !p.readChapterIDs.isEmpty,
                  !series.isFinished, !caughtUp.contains(series.ref),
                  !hidesActivity(of: series.ref, profile: profile),
                  prefs.dismissedContinueReading[key].map({ p.updatedAt > $0 }) ?? true,
                  server(series.ref.serverID) != nil, !hidesServer(series.ref.serverID, from: profile),
                  imports(series, profile: profile) else { return nil }
            return (series, p.updatedAt)
        }
        let recentFirst = waiting.sorted { ($0.readAt, $0.series.title) > ($1.readAt, $1.series.title) }.map(\.series)
        return Array(ContentVisibility.visible(recentFirst, filter: { contentFilter(profile: profile, server: $0) },
                                               gates: gates, upTo: .visible).prefix(PickUpAgain.limit))
    }

    /// Puts this profile's own counts on the listing saved with a series'
    /// progress: that one is from before the reading. False when nothing
    /// changed.
    @discardableResult
    mutating func noteOwnCounts(of detail: SeriesDetail, profile: UUID) -> Bool {
        let key = detail.summary.ref.storageKey
        guard !detail.chapters.isEmpty, let saved = progress(detail.summary.ref, profile: profile)?.series else { return false }
        // A listing that reports pages (Kavita) leaves out its chapter count
        // and authors: both come from the detail, the count afresh each time.
        var count = SeriesCount(chapters: detail.chapters, seriesFormat: detail.summary.format ?? saved.format)
        count.authors = detail.authors.isEmpty ? nil : detail.authors
        var series = SeriesProgressOverride(detail: detail).applied(to: saved)
        if saved.pageCount != nil { series.chapterCount = nil }
        series = series.withCount(count)
        series.chaptersRead = nil // Never saved.
        guard series != saved else { return false }
        mutateData(profile) { $0.progress[key]?.series = series }
        return true
    }

    // MARK: Up to Date

    /// Up to Date series from libraries/categories the profile imports,
    /// newest first, without those with Hide Activity on.
    func visibleCaughtUp(profile: UUID) -> [CaughtUpEntry] {
        browse(profile: profile).caughtUp.filter {
            imports($0.series, profile: profile)
                && server($0.series.ref.serverID) != nil
                && !hidesActivity(of: $0.series.ref, profile: profile)
        }
    }
}

/// Home's Pick Up Again row (`AppState.pickUpAgain`).
public enum PickUpAgain {
    /// Days without reading before a started series or book is offered
    /// again (John, 2026-12-05: "reminding the user after a 60 days of not
    /// reading on a separate row on home").
    public static let days = 60
    public static let limit = 30
}
