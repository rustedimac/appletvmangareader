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
    /// `fixesWidth`: only its height changes, as in System Settings.
    func windowMinimum(_ size: CGSize, fixesWidth: Bool = false) -> some View {
        frame(minWidth: size.width, minHeight: size.height)
            .background {
                MacSceneReader { scene in
                    Task {
                        let endless = CGFloat.greatestFiniteMagnitude
                        scene.sizeRestrictions?.maximumSize = CGSize(width: fixesWidth ? size.width : endless, height: endless)
                        scene.sizeRestrictions?.minimumSize = CGSize(width: size.width,
                                                                     height: size.height + MacWindowMetrics.titleBar)
                        // One left at another width.
                        var frame = scene.effectiveGeometry.systemFrame
                        if fixesWidth, frame.width != size.width {
                            frame.size.width = size.width
                            scene.requestGeometryUpdate(.Mac(systemFrame: frame))
                        }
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

extension View {
    /// One row at a split view's top: the window's buttons sit in its sidebar,
    /// level with the bars, and nothing is kept above for a title bar. With the
    /// sidebar hidden they keep their strip: the page's bar leaves them no room.
    func sharesTitleBar(sidebarShown: Bool = true) -> some View { modifier(SharedTitleBar(isShared: sidebarShown)) }
}

/// The system puts the bar of a sidebar 10 pt lower than the page's. In the sidebar.
struct SidebarBarLift: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Lift() }
    func updateUIView(_ view: UIView, context: Context) {}

    private final class Lift: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            let bar = sequence(first: self as UIResponder, next: \.next).first { $0 is UINavigationController }
            (bar as? UINavigationController)?.additionalSafeAreaInsets.top = -10
        }
    }
}

private struct SharedTitleBar: ViewModifier {
    let isShared: Bool
    /// The title bar's height; 0 in full screen, which has none.
    @State private var height = MacWindowMetrics.titleBar
    @State private var window: NSObject?

    func body(content: Content) -> some View {
        content
            // The system puts the sidebar's card a title bar's height under the
            // split view's top, wherever that is: this leaves it the margin it
            // has on its other sides.
            .padding(.top, isShared && height > 0 ? Space.s - 2 * height : 0)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { height = $0 }
            .background {
                MacSceneReader { scene in
                    scene.titlebar?.separatorStyle = .none
                    Task { window = await MacBridge.window(of: scene) }
                }
            }
            .onChange(of: isShared) { placeButtons() }
            .onChange(of: window) { placeButtons() }
    }

    private func placeButtons() {
        guard let window else { return }
        MacBridge.shared?.setButtons(window, hidden: false, middle: isShared ? MacWindowMetrics.barMiddle : 0)
    }
}

private extension View {
    /// A link or a file opened with the app is for the main window, which
    /// comes back for it. Without this an open one takes it and does nothing.
    func leavesLinksToMain() -> some View { handlesExternalEvents(preferring: [], allowing: []) }
}
#endif
