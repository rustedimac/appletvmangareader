import SwiftUI
import MangaCore

@main
struct MangaReaderApp: App {
    @UIApplicationDelegateAdaptor(SyncAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel
    @State private var cloudSync: CloudSyncController

    init() {
        FrameTimingLog.startIfAsked()
        AudioSessionSetup.configure()
        #if os(iOS)
        FolderBookmarks.install()
        AppFont.assertRegistered()
        #endif
        let model = AppModel.live()
        let cloudSync = CloudSyncController(model: model)
        model.onStateChange = { [weak cloudSync] in cloudSync?.stateDidChange() }
        SyncAppDelegate.controller = cloudSync
        #if os(iOS)
        NewChaptersRefresh.model = model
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
        _model = State(initialValue: model)
        _cloudSync = State(initialValue: cloudSync)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if BOOK_BENCH
                if BookBench.isEnabled {
                    BookBench.RootView().ignoresSafeArea()
                } else {
                    RootView()
                }
                #else
                if ReaderDemo.isEnabled {
                    ReaderDemo.RootView()
                } else {
                    #if os(iOS)
                    // TEMPORARY (SearchProbe): a bare search page instead of the app.
                    if SearchProbe.isBare {
                        SearchProbeBareView()
                    } else {
                        RootView()
                    }
                    #else
                    RootView()
                    #endif
                }
                #endif
            }
            .environment(model)
            .environment(cloudSync)
            // Settings > Display > Appearance: Automatic (the device's Light
            // or Dark setting), Light or Dark, on every platform.
            .followsAppAppearance()
            #if os(iOS)
            // TEMPORARY (SearchProbe): the probe's log on screen.
            .searchProbeChrome()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { cloudSync.syncNow() }
            // Saves run in the background; finish them before the app can
            // be suspended or quit.
            if phase != .active { model.stateStore.flush() }
            // Siri relearns the recent and favorite series by name.
            if phase == .background { MangaReaderShortcuts.updateAppShortcutParameters() }
            #if os(iOS)
            if phase == .background { NewChaptersRefresh.schedule(model: model) }
            #endif
        }
    }
}
