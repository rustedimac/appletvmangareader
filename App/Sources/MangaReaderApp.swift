import SwiftUI
import MangaCore
import UserNotifications

@main
struct MangaReaderApp: App {
    @UIApplicationDelegateAdaptor(SyncAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    #if targetEnvironment(macCatalyst)
    @Environment(\.featureAccess) private var featureAccess
    #endif
    @State private var launch: AppLaunch

    init() {
        FrameTimingLog.startIfAsked()
        AudioSessionSetup.configure()
        AppFont.assertRegistered()
        #if os(iOS)
        FolderBookmarks.install()
        PageTitleAppearance.install()
        #endif
        #if targetEnvironment(macCatalyst)
        MacGuestSwitches.putBack()
        #endif
        _launch = State(initialValue: AppLaunch())
    }

    private var mainWindow: some Scene {
        #if targetEnvironment(macCatalyst)
        // Always the same value, so "Main Window" brings the open one
        // forward, or a closed one back.
        WindowGroup(id: MacWindow.main, for: String.self) { _ in
            LaunchRoot(launch: launch) { RootView() }
                .windowMinimum(MacWindowMetrics.mainMinimum)
                .keepsMainWindowPlace()
        } defaultValue: {
            MacWindow.main
        }
        // No default size: SwiftUI sets it a moment after `keepsMainWindowPlace`.
        .commands { MacCommands(launch: launch) }
        #else
        WindowGroup { LaunchRoot(launch: launch) { RootView() } }
        #endif
    }

    var body: some Scene {
        mainWindow.onChange(of: scenePhase) { _, phase in
            guard let model = launch.model, let cloudSync = launch.cloudSync else { return }
            if phase == .active { cloudSync.syncNow() }
            if phase == .background { cloudSync.appWasLeft() }
            #if targetEnvironment(macCatalyst)
            // Every window is away.
            if phase == .background {
                model.stopReadingClock()
                model.publishStatsWidget(includesGoal: featureAccess.isUnlocked(.statsGoals))
                GoalNotifier.shared.update(from: model, isUnlocked: featureAccess.isUnlocked(.statsGoals))
                model.lockAll()
            }
            #endif
            // Saves run in the background; finish them before the app can
            // be suspended or quit.
            if phase != .active { model.stateStore.flush() }
            // Siri relearns the recent and favorite series by name.
            if phase == .background { MangaReaderShortcuts.updateAppShortcutParameters() }
            #if os(iOS)
            if phase == .background {
                NewChaptersRefresh.schedule(model: model)
                // Chapters read since the last check leave the waiting one.
                ChapterNotifier.shared.update(from: model, quietly: true)
            }
            #endif
        }
        #if targetEnvironment(macCatalyst)
        MacScenes(launch: launch)
        #endif
    }
}

/// The app once its model is made. A view of its own, so SwiftUI redraws it
/// when that happens after the first frame.
struct LaunchRoot<Content: View>: View {
    let launch: AppLaunch
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let model = launch.model, let cloudSync = launch.cloudSync {
            Group {
                #if BOOK_BENCH
                if BookBench.isEnabled {
                    BookBench.RootView().ignoresSafeArea()
                } else {
                    content()
                }
                #else
                if ReaderDemo.isEnabled {
                    ReaderDemo.RootView()
                } else {
                    content()
                }
                #endif
            }
            .environment(model)
            .environment(cloudSync)
            // Settings > Display > Appearance: Automatic (the device's Light
            // or Dark setting), Light or Dark, on every platform.
            .followsAppAppearance()
            .tracksFoldLine()
            #if targetEnvironment(macCatalyst)
            // As on iPad: the Mac puts a grey box behind a plain `Button`.
            .buttonStyle(.borderless)
            // And a `Menu` an arrow beside its label.
            .menuIndicator(.hidden)
            // The desktop shows the widget while the windows stay open.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                model.publishStatsWidget(includesGoal: AppFeatureAccess.current.isUnlocked(.statsGoals))
            }
            #endif
        } else {
            // The launch screen's picture, which `RootView`'s splash then takes over.
            #if os(iOS)
            LaunchMotionSplash()
            #else
            Color.launchBackground.ignoresSafeArea()
            #endif
        }
    }
}

/// The app's model and sync, made once saved data can be read. iOS can start
/// the app before the first unlock after a restart (a Live Activity does);
/// everything saved reads as empty then, and a model made from that would
/// save over it (docs/UPGRADE_SAFETY.md).
@MainActor
@Observable
final class AppLaunch {
    private(set) var model: AppModel?
    private(set) var cloudSync: CloudSyncController?

    init() {
        start()
        guard model == nil else { return }
        // Asked again instead of waiting for a notification, which a
        // suspended app can miss.
        Task {
            while model == nil {
                try? await Task.sleep(for: .milliseconds(100))
                start()
            }
            // The app may be on screen already, and a refresh iOS ran
            // meanwhile had no model.
            cloudSync?.syncNow()
            #if os(iOS)
            if let model { NewChaptersRefresh.schedule(model: model) }
            #endif
        }
    }

    private func start() {
        guard AppModel.canReadSavedData else { return }
        KavitaClient.identity = KavitaIdentity.current()
        let model = AppModel.live()
        let cloudSync = CloudSyncController(model: model)
        model.onStateChange = { [weak cloudSync] in cloudSync?.stateDidChange() }
        SyncAppDelegate.controller = cloudSync
        #if os(iOS)
        NewChaptersRefresh.model = model
        // Here, not earlier: it reads what it saved.
        ChapterNotifier.shared.model = model
        UNUserNotificationCenter.current().delegate = ChapterNotifier.shared
        UNUserNotificationCenter.current().setNotificationCategories([ChapterNotifier.category])
        #endif
        // Siri and Shortcuts commands run in this process (docs/SHORTCUTS.md).
        ShortcutRouter.shared.model = model
        // Siri learns the profile names for "Switch to <name>".
        model.stateObservers.append { old, new in
            if old.profiles != new.profiles { MangaReaderShortcuts.updateAppShortcutParameters() }
        }
        MangaReaderShortcuts.updateAppShortcutParameters()
        #if os(iOS)
        // A book web view made ahead, so books open into a warm one.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            await BookWebPool.shared.prewarm()
        }
        #endif
        self.cloudSync = cloudSync
        self.model = model
    }
}
