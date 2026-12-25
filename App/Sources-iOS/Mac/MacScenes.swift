#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// The ids of the app's windows.
enum MacWindow {
    static let main = "main"
    static let settings = "settings"
    static let reading = "reading"
    static let shortcuts = "shortcuts"
}

/// The windows beside the main one.
struct MacScenes: Scene {
    let launch: AppLaunch

    var body: some Scene {
        // A value, always the same, so ⌘, brings the open one forward.
        WindowGroup(id: MacWindow.settings, for: String.self) { _ in
            LaunchRoot(launch: launch) { MacSettingsWindow() }.leavesLinksToMain()
        }
        .handlesExternalEvents(matching: [])
        .defaultSize(MacWindowMetrics.settings)
        WindowGroup(id: MacWindow.reading, for: MacReading.self) { $reading in
            if let reading {
                LaunchRoot(launch: launch) { MacReadingWindow(reading: reading) }.leavesLinksToMain()
            }
        }
        .handlesExternalEvents(matching: [])
        // No default size: SwiftUI sets it a moment after the window has
        // taken its place, and the place is lost.
        WindowGroup(id: MacWindow.shortcuts, for: String.self) { _ in MacShortcutsWindow().leavesLinksToMain() }
            .handlesExternalEvents(matching: [])
            .defaultSize(MacWindowMetrics.shortcuts)
    }
}

extension View {
    /// The smallest its window gets; it can be as large as the screen.
    /// `.defaultSize` makes that size the largest one too, a moment after the
    /// window is there, and `.windowResizability` doesn't change it.
    func windowMinimum(_ size: CGSize) -> some View {
        frame(minWidth: size.width, minHeight: size.height)
            .background {
                MacSceneReader { scene in
                    Task {
                        let endless = CGFloat.greatestFiniteMagnitude
                        scene.sizeRestrictions?.maximumSize = CGSize(width: endless, height: endless)
                        scene.sizeRestrictions?.minimumSize = CGSize(width: size.width,
                                                                     height: size.height + MacWindowMetrics.titleBar)
                    }
                }
            }
    }

    /// The main window opens at the size and place it was left at. The window
    /// an app starts with doesn't get its `.defaultSize` (it was 1024 × 768),
    /// and macOS forgets where it was unless it reopens windows itself.
    func keepsMainWindowPlace() -> some View {
        background {
            MacSceneReader { scene in
                Task {
                    guard !scene.isFullScreen, let window = await MacBridge.window(of: scene) else { return }
                    func withTitleBar(_ page: CGSize) -> CGSize {
                        CGSize(width: page.width, height: page.height + MacWindowMetrics.titleBar)
                    }
                    MacBridge.shared?.place(window, names: ["main"], usesSaved: true, size: withTitleBar(MacWindowMetrics.main),
                                            minimum: withTitleBar(MacWindowMetrics.mainMinimum), corner: 0)
                }
            }
        }
    }
}

private extension View {
    /// A link or a file opened with the app is for the main window, which
    /// comes back for it. Without this an open one takes it and does nothing.
    func leavesLinksToMain() -> some View { handlesExternalEvents(preferring: [], allowing: []) }
}
#endif
