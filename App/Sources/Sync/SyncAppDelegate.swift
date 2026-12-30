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
        // Named as the menu opens (`validate`).
        let recents = UIMenu(title: "Open Recent", children: (0..<RecentTitles.limit).map {
            UICommand(title: "Recent \($0 + 1)", action: #selector(openRecent), propertyList: $0)
        })
        let reading = UICommand(title: "Continue Reading", action: #selector(openRecent), propertyList: "last")
        builder.insertSibling(UIMenu(options: .displayInline, children: [recents, reading]), beforeMenu: .close)
        // With Option held: what only matters when something is slow.
        builder.replaceChildren(ofMenu: .help) { $0 + [
            UICommand(title: "Keyboard Shortcuts", action: #selector(showShortcuts),
                      alternates: [UICommandAlternate(title: "Diagnostics…", action: #selector(showDiagnostics), modifierFlags: .alternate)])
        ] }
        // While there is a change to take back (`UndoCenter` builds the menus again).
        if ShortcutRouter.shared.model?.undoCenter.hasOffer == true {
            let undo = UIKeyCommand(title: "Undo", action: #selector(undoLast), input: "z", modifierFlags: .command)
            undo.image = UIImage(systemName: "arrow.uturn.backward") // system-symbol: beside the system's own Redo
            builder.replaceChildren(ofMenu: .undoRedo) { [undo] + $0.dropFirst() }
        }
        if ShortcutRouter.shared.model?.undoCenter.hasRedo == true {
            let redo = UIKeyCommand(title: "Redo", action: #selector(redoLast), input: "z", modifierFlags: [.command, .shift])
            redo.image = UIImage(systemName: "arrow.uturn.forward") // system-symbol: beside the system's own Undo
            builder.replaceChildren(ofMenu: .undoRedo) { $0.dropLast() + [redo] }
        }
    }

    @objc private func showShortcuts() { MacRecents.openWindow?(id: MacWindow.shortcuts, value: MacWindow.shortcuts) }

    @objc private func showDiagnostics() {
        // It names the servers: first who's reading, in the main window.
        guard model != nil else { MacRecents.openWindow?(id: MacWindow.main, value: MacWindow.main); return }
        MacServerSettings.shared.asksDiagnostics = true
        MacRecents.openWindow?(id: MacWindow.settings, value: MacWindow.settings)
    }

    /// Nil while it asks who's reading, or for a PIN: the menus name and
    /// change nothing then.
    private var model: AppModel? {
        ShortcutRouter.shared.model.flatMap { $0.isPickingProfile ? nil : $0 }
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
        if let typed { typed.undo() } else { model?.undoCenter.undo() }
    }

    @objc private func redoLast() {
        if let typed { typed.redo() } else { model?.undoCenter.redo() }
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // From the Dock with no window open.
        if let item = options.shortcutItem { DispatchQueue.main.async { MacRecents.open(item, isLaunching: true) } }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = MacSceneDelegate.self
        return configuration
    }

    /// As the File menu last showed them.
    private var recents: [(target: ContinueTarget, label: String)] = []

    @objc private func openRecent(_ command: UICommand) {
        guard let model else { return }
        let index = command.propertyList as? Int ?? 0
        if recents.indices.contains(index) { MacRecents.open(recents[index].target, model) }
    }

    private func validateRecent(_ command: UICommand) {
        let index = command.propertyList as? Int ?? 0
        // The list's first item, or Continue Reading: the menu opened.
        if index == 0 {
            recents = model.map(MacRecents.targets) ?? []
        }
        let isThere = recents.indices.contains(index)
        if command.propertyList is Int { command.title = isThere ? recents[index].label : "Nothing Read Yet" }
        command.attributes = isThere ? [] : index == 0 ? .disabled : [.disabled, .hidden]
    }

    /// "Undo Mark as Read", as the Edit menu opens; grey once it can't be.
    override func validate(_ command: UICommand) {
        super.validate(command)
        if command.action == #selector(openRecent) { return validateRecent(command) }
        let isRedo = command.action == #selector(redoLast)
        guard isRedo || command.action == #selector(undoLast) else { return }
        let name = isRedo ? typed.map(\.redoActionName) ?? model?.undoCenter.redoName : typed.map(\.undoActionName) ?? model?.undoCenter.name
        command.title = [isRedo ? "Redo" : "Undo", name ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        command.attributes = MacFront.shared.questions == 0 && (isRedo ? typed?.canRedo : typed?.canUndo) ?? (name != nil) ? [] : .disabled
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
