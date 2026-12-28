import BackgroundTasks
import Foundation
import MangaCore

/// Background refresh for Auto-Download New Chapters (docs/DOWNLOADS.md
/// §6e) and new-chapter notifications (docs/COLLECTION.md). While either is
/// on, the app asks iOS for a
/// background app refresh about every hour; iOS decides when (often
/// overnight on Wi-Fi and power, and less for an app that's rarely
/// opened). The refresh checks the due favorites
/// (`refreshStaleFavorites` for notifications,
/// `AppModel.checkFavoritesForNewChapters` for downloads) and queues new
/// chapters to download; the background URLSession then downloads the pages while the
/// app stays suspended. The Background Fetch mode is an Info.plist key, so
/// this needs no entitlement and works with a free Personal Team.
@MainActor
enum NewChaptersRefresh {
    /// Listed under `BGTaskSchedulerPermittedIdentifiers` (project.yml).
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "MangaReader") + ".newChapters" }
    static let interval: TimeInterval = 60 * 60

    /// Set at launch (`MangaReaderApp`).
    static weak var model: AppModel?
    private static var registered = false

    /// Before the app finishes launching (`SyncAppDelegate`). Not for UI tests.
    static func register() {
        guard !registered, !ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            guard let task = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            MainActor.assumeIsolated { run(task) }
        }
    }

    /// Asks for the next refresh when some favorite auto-downloads or
    /// notifications are on, and cancels it otherwise. Called when the setting or a favorite
    /// changes and when the app goes to the background.
    static func schedule(model: AppModel) {
        guard registered else { return }
        guard model.hasAutoDownloadFavorites || ChapterNotifier.shared.settings.isOn else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func run(_ task: BGAppRefreshTask) {
        guard let model else {
            task.setTaskCompleted(success: false)
            return
        }
        schedule(model: model)
        let work = Task { @MainActor in
            if ChapterNotifier.shared.settings.isOn {
                // Together: a server out of reach holds up neither. The
                // favorites may be back before the levels are.
                async let levels: Void = model.refreshHiddenSeries()
                await model.refreshStaleFavorites(maxAge: interval / 2)
                await levels
            }
            let sending = ChapterNotifier.shared.update(from: model)
            await model.checkFavoritesForNewChapters()
            await sending?.value
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }
}
