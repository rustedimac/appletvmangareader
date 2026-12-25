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
            LaunchRoot(launch: launch) { MacSettingsWindow() }
        }
        .handlesExternalEvents(matching: [])
        .defaultSize(MacWindowMetrics.settings)
        .windowResizability(.contentMinSize)
        WindowGroup(id: MacWindow.reading, for: MacReading.self) { $reading in
            if let reading {
                LaunchRoot(launch: launch) { MacReadingWindow(reading: reading) }
            }
        }
        .handlesExternalEvents(matching: [])
        // No default size: SwiftUI sets it a moment after the window has
        // taken its place, and the place is lost.
        WindowGroup(id: MacWindow.shortcuts, for: String.self) { _ in MacShortcutsWindow() }
            .handlesExternalEvents(matching: [])
            .defaultSize(MacWindowMetrics.shortcuts)
            .windowResizability(.contentMinSize)
    }
}
#endif
