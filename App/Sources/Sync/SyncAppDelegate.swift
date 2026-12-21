import UIKit
import UserNotifications
import MangaCore

/// Silent pushes from the iCloud zone subscription start a sync. Only
/// registers in builds with an iCloud container; without the Push
/// Notifications capability registration just fails and the app keeps
/// syncing on launch, on wake and after changes.
final class SyncAppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static weak var controller: CloudSyncController?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if CloudSyncAvailability.containerIdentifier() != nil,
           !ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            application.registerForRemoteNotifications()
        }
        #if os(iOS)
        // Background refresh for favorites' new chapters (docs/DOWNLOADS.md §6e).
        MainActor.assumeIsolated {
            NewChaptersRefresh.register()
            UNUserNotificationCenter.current().delegate = ChapterNotifier.shared
        }
        #endif
        return true
    }

    #if os(iOS)
    /// Offline downloads finished while the app was suspended or not
    /// running (docs/DOWNLOADS.md §4): iOS waits for this handler until the
    /// background session has delivered them.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == BackgroundFetcher.identifier else {
            completionHandler()
            return
        }
        BackgroundFetcher.shared.systemCompletion = completionHandler
        BackgroundFetcher.shared.activate()
    }

    /// The reader's Orientation setting (OrientationGate).
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { OrientationGate.mask }
    }
    #endif

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            Self.controller?.syncNow()
            completionHandler(.newData)
        }
    }
}
