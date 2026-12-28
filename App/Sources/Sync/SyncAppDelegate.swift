import UIKit
import MangaCore

/// Silent pushes from the iCloud zone subscription start a sync. Only
/// registers in builds with an iCloud container; without the Push
/// Notifications capability registration just fails and the app keeps
/// syncing on launch, on wake and after changes.
final class SyncAppDelegate: UIResponder, UIApplicationDelegate {
    @MainActor static weak var controller: CloudSyncController?

    #if targetEnvironment(macCatalyst)
    /// Without the system's items that never apply: its own Find (`MacCommands`
    /// has the app's, on the same key) and the ones for documents.
    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        for menu in [UIMenu.Identifier.find, .open, .openRecent, .document] { builder.remove(menu: menu) }
        // While there is a change to take back (`UndoCenter` builds the menus again).
        if ShortcutRouter.shared.model?.undoCenter.hasOffer == true {
            let undo = UIKeyCommand(title: "Undo", action: #selector(undoLast), input: "z", modifierFlags: .command)
            builder.replaceChildren(ofMenu: .undoRedo) { [undo] + $0.dropFirst() }
        }
    }

    /// While typing or drawing, ⌘Z is the text's or the ink's.
    private var typed: UndoManager? {
        let first = UIResponder.withTheKeys
        // PencilKit's canvas hands the question on to its overlay.
        if first is UITextField || first is UITextView || first is InkCanvasView || first is InkOverlayView { return first?.undoManager }
        // The reader keeps the keys while drawing.
        if first is ReaderKeyCatcher.CatcherView, let ink = ShortcutRouter.shared.annotations, ink.isAnnotating { return ink.undoManager }
        return nil
    }

    @objc private func undoLast() {
        if let typed { typed.undo() } else { ShortcutRouter.shared.model?.undoCenter.undo() }
    }

    /// "Undo Mark as Read", as the Edit menu opens; grey once it can't be.
    override func validate(_ command: UICommand) {
        super.validate(command)
        guard command.action == #selector(undoLast) else { return }
        let name = typed.map(\.undoActionName) ?? ShortcutRouter.shared.model?.undoCenter.name
        command.title = ["Undo", name ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        command.attributes = typed?.canUndo ?? (name != nil) ? [] : .disabled
    }
    #endif

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if CloudSyncAvailability.containerIdentifier() != nil,
           !ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            application.registerForRemoteNotifications()
        }
        #if os(iOS)
        // Background refresh for favorites' new chapters (docs/DOWNLOADS.md §6e).
        MainActor.assumeIsolated { NewChaptersRefresh.register() }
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
