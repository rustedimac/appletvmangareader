import Foundation
import MangaCore

extension AppModel {
    // MARK: Look-Ahead Cache (docs/DOWNLOADS.md §6f)

    /// Settings > Downloads > Look-Ahead Cache: Off or how many chapters ahead.
    var lookAheadCacheCount: Int { downloads?.settings.lookAheadCache ?? LookAheadCache.off }

    /// Turning it off empties the cache (`DownloadManager.settings`);
    /// turning it on fills it for the series last opened in the reader.
    func setLookAheadCache(_ count: Int) {
        guard let downloads else { return }
        downloads.settings.lookAheadCache = LookAheadCache.nearest(count)
        if downloads.settings.lookAheadCache != LookAheadCache.off { Task { await topUpLookAheadCache() } }
    }

    /// A reader opened on `ref`: from now on loading the series keeps its
    /// next chapters cached, and it's loaded once now to start.
    func noteReadingForLookAhead(_ ref: SeriesRef) {
        guard let downloads, downloads.canDownload else { return }
        downloads.noteReading(ref)
        guard lookAheadCacheCount != LookAheadCache.off, downloads.network.allowsLookAheadCache else { return }
        Task { _ = try? await seriesDetail(ref) }
    }

    /// For a series just loaded from its server: when it's one the
    /// Look-Ahead Cache follows (in the reader now, or already cached), holds its next
    /// chapters and lets go of the ones read past. Any series, favorite,
    /// downloaded or not; content filters apply as for downloads.
    func lookAheadCache(in detail: SeriesDetail) {
        guard let downloads, downloads.canDownload, lookAheadCacheCount != LookAheadCache.off else { return }
        let ref = detail.summary.ref
        let profile = activeProfile.id
        let follows = downloads.readingSeries == ref
            || downloads.index.lookAheadCache(for: profile).contains { $0.key.seriesRef == ref }
        guard follows, showsDownload(of: detail.summary) else { return }
        let plan = LookAheadCache.plan(detail, count: lookAheadCacheCount, index: downloads.index, profile: profile)
        downloads.applyLookAheadCache(plan, of: detail)
    }

    /// A chapter was finished in the reader: the window moves on by one.
    /// Only while the network is there to fill it; otherwise the next stop
    /// (`syncAfterReconnect`) does.
    func lookAheadCacheAfterFinishing(_ ref: SeriesRef) {
        guard let downloads, downloads.canDownload, lookAheadCacheCount != LookAheadCache.off,
              downloads.network.allowsLookAheadCache else { return }
        Task {
            // The finished chapter is saved first, so Continue has moved on.
            await waitForProgressSaves(ref)
            _ = try? await seriesDetail(ref)
        }
    }

    /// Back online (a stop on the ride) and at foreground: reloads the
    /// series in the reader and the others in the cache, newest first, so
    /// each tops up (`lookAheadCache(in:)` through `seriesDetail`). Queued
    /// progress was pushed first, so the window starts where the person is.
    func topUpLookAheadCache() async {
        guard let downloads, downloads.canDownload, lookAheadCacheCount != LookAheadCache.off else { return }
        let profile = activeProfile.id
        let refs = LookAheadCache.seriesToTopUp(reading: downloads.readingSeries, index: downloads.index, profile: profile)
        for ref in refs {
            guard activeProfile.id == profile, !Task.isCancelled else { return }
            _ = try? await seriesDetail(ref)
        }
    }
}
