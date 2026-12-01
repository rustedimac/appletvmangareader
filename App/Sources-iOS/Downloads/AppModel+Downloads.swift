import Foundation
import MangaCore

extension AppModel {
    /// Sets up `downloads`. UI tests get an empty store of their own each
    /// launch (`-uiTesting` keeps nothing between launches), and with
    /// `-downloadsDemo` pages drawn on the device (`DownloadsDemo`).
    func installDownloads(uiTesting: Bool) {
        guard downloads == nil else { return }
        guard uiTesting else {
            downloads = DownloadManager(model: self, store: DownloadStore())
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("UITestDownloads", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let store = DownloadStore(directory: folder)
        let manager = DownloadManager(model: self, store: store,
                                      pipeline: DownloadsDemo.isEnabled ? DownloadsDemo.pipeline : .shared,
                                      settings: DownloadSettings(), fixedNetwork: DownloadNetwork(isOnline: true))
        manager.holdsQueue = DownloadsDemo.seedsStates
        downloads = manager
        DownloadsDemo.seedLibrary(model: self)
    }

    /// The series page saved with its downloads, when `error` says the
    /// server couldn't be reached (docs/DOWNLOADS.md §5). The profile's
    /// own progress goes on top: queued pushes for a server it syncs to
    /// (`ProgressSync.reconcile`, latest wins), or its local progress.
    /// Nil when there is no saved copy, the server answered (a deleted or
    /// hidden series keeps its error), or the content filter hides the
    /// series; with a filter on and no gate loaded for the server yet,
    /// that is every series (fail closed).
    func savedSeriesDetail(_ ref: SeriesRef, after error: Error) -> SeriesDetail? {
        guard let downloads, OfflineFallback.allowsSavedCopy(after: error),
              let saved = downloads.savedSeries(ref),
              !state.hidesServer(ref.serverID, from: activeProfile.id),
              contentLevel(of: saved.summary) != .hidden else { return nil }
        let profile = activeProfile.id
        let resolved: SeriesDetail
        if syncsProgress(to: ref.serverID) {
            resolved = ProgressSync.reconcile(saved, pending: state.pending(ref, profile: profile)).detail
        } else {
            let base = guestSession == nil ? saved : GuestSession.withoutServerProgress(saved)
            resolved = state.applyingLocalProgress(to: base, profile: profile)
        }
        downloads.noteSavedCopy(ref, shown: true)
        return resolved
    }

    /// The server answered: keep the saved copy current for later offline
    /// visits, and the page no longer shows the saved copy.
    func noteServerSeriesDetail(_ detail: SeriesDetail) {
        guard let downloads else { return }
        downloads.noteSavedCopy(detail.summary.ref, shown: false)
        if !downloads.entries(of: detail.summary.ref).isEmpty { downloads.store.saveSeries(detail) }
    }

    /// `-downloadsDemo`: the demo servers stop answering, as if switched
    /// off, so a UI test can open a downloaded chapter offline.
    func setDemoServersUnreachable(_ unreachable: Bool) {
        DownloadsDemo.isUnreachable = unreachable
        for server in servers {
            (client(for: server).unfiltered as? SampleLibraryServer)?.isUnreachable = unreachable
        }
    }
}

extension AppModel {
    // MARK: Remove After Reading (docs/DOWNLOADS.md §2)

    var removeAfterReadingDefault: RemoveAfterReading {
        state.removeAfterReadingDefault(profile: activeProfile.id)
    }

    func setRemoveAfterReadingDefault(_ value: RemoveAfterReading) {
        let profile = activeProfile.id
        update { $0.setRemoveAfterReadingDefault(value, profile: profile) }
        downloads?.removeFinished()
    }

    func removeAfterReading(for ref: SeriesRef) -> RemoveAfterReadingChoice {
        state.removeAfterReading(for: ref, profile: activeProfile.id)
    }

    /// Nil: Reset to Default.
    func setRemoveAfterReading(_ value: RemoveAfterReading?, for ref: SeriesRef) {
        let profile = activeProfile.id
        update { $0.setRemoveAfterReading(value, for: ref, profile: profile) }
        downloads?.removeFinished()
    }
}
