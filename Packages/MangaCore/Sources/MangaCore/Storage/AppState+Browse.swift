import Foundation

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
    /// PDF, EPUB and text books read left to right unless their library has
    /// a reading style (John, 2026-12-03): the profile default is set for
    /// manga, which mostly reads right to left. A series' own settings
    /// still win (`readerSettings(for:profile:)`).
    func defaultReaderSettings(for series: SeriesSummary, profile: UUID) -> ReaderSettings {
        var base = (profileData[profile.uuidString]?.defaultReaderSettings ?? .default).normalizedPairing
        guard let style = browse(profile: profile).readingStyle(for: series) else {
            if series.format?.readsLeftToRightByDefault == true { base.direction = .leftToRight }
            return base
        }
        return style.apply(to: base)
    }

    /// The series' own settings on top of its library default: settings
    /// the series never changed follow the profile default live.
    func readerSettings(for series: SeriesSummary, profile: UUID) -> ReaderSettings {
        let base = defaultReaderSettings(for: series, profile: profile)
        guard let override = profileData[profile.uuidString]?.readerOverrides[series.ref.storageKey] else { return base }
        return override.applied(to: base).normalizedPairing
    }

    /// Saves an edit made in the reader: only the settings that changed
    /// between `old` and `new` become the series' own, measured against
    /// its library default (`recordReaderSettingsChange(from:to:base:for:profile:)`).
    mutating func recordReaderSettingsChange(from old: ReaderSettings, to new: ReaderSettings,
                                             for series: SeriesSummary, profile: UUID) {
        recordReaderSettingsChange(from: old, to: new, base: defaultReaderSettings(for: series, profile: profile),
                                   for: series.ref, profile: profile)
    }

    // MARK: Continue Reading

    /// Continue Reading without finished series and those the profile
    /// removed from it (until it reads them again). A server's own counts
    /// say a series is finished only where the profile syncs its progress.
    func filterContinueReading(_ series: [SeriesSummary], profile: UUID) -> [SeriesSummary] {
        browse(profile: profile).filterContinueReading(
            series,
            lastRead: { progress($0, profile: profile)?.updatedAt },
            listingIsOwn: { serverSettings(profile: profile, server: $0.serverID).syncProgressToServer })
    }

    // MARK: Up to Date

    /// Up to Date series from libraries/categories the profile imports,
    /// newest first.
    func visibleCaughtUp(profile: UUID) -> [CaughtUpEntry] {
        browse(profile: profile).caughtUp.filter {
            serverSettings(profile: profile, server: $0.series.ref.serverID).includes($0.series)
                && server($0.series.ref.serverID) != nil
        }
    }
}
