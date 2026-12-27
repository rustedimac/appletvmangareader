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
    /// sidebar hidden the page's bar starts clear of them (`MacBarPlace`).
    func sharesTitleBar(sidebarShown: Bool = true) -> some View { modifier(SharedTitleBar(sidebarShown: sidebarShown)) }
}

/// Keeps a page's navigation bar clear of the window's buttons while the
/// sidebar is hidden. UIKit has no margin for that: one on the bar doesn't move
/// the sidebar button, and one on its controller moves the page as well. In the
/// first page of a stack; the bar is every page's.
struct MacBarPlace: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Placer() }
    func updateUIView(_ view: UIView, context: Context) {}

    @MainActor static var inset: CGFloat = 0 {
        didSet { if inset != oldValue { NotificationCenter.default.post(name: changed, object: nil) } }
    }
    private static let changed = Notification.Name("MacBarPlace.changed")

    /// The page slides with the sidebar as a picture of itself, and its new
    /// columns fade in at the end. The split view changes only the page's safe
    /// area, in its own animation; SwiftUI then moves each cover by itself, and
    /// they crossed each other. In the page's view, which passes its safe area on.
    private final class Slide: UIView {
        private var side: CGFloat?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if let superview { frame = superview.bounds }
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            let now = safeAreaInsets.left, before = side ?? now
            side = now
            guard now != before, UIView.inheritedAnimationDuration > 0, let page = superview else { return }
            let cover = UIView(frame: page.bounds)
            let picture = UIImageView(image: UIGraphicsImageRenderer(bounds: page.bounds).image { _ in
                page.drawHierarchy(in: page.bounds, afterScreenUpdates: false)
            })
            UIView.performWithoutAnimation {
                cover.backgroundColor = .systemBackground
                cover.isUserInteractionEnabled = false
                cover.clipsToBounds = true
                cover.addSubview(picture)
                page.addSubview(cover)
            }
            let moves = !UIAccessibility.isReduceMotionEnabled
            if moves { picture.transform = CGAffineTransform(translationX: now - before, y: 0) }
            // The system's slide is a spring: it's there well before its end.
            DispatchQueue.main.asyncAfter(deadline: .now() + min(UIView.inheritedAnimationDuration, 0.35)) {
                guard moves else { return cover.removeFromSuperview() }
                UIView.animate(withDuration: 0.15, animations: { cover.alpha = 0 }, completion: { _ in cover.removeFromSuperview() })
            }
        }
    }

    private final class Placer: UIView {
        private weak var bar: UINavigationBar?
        private var watches: [NSKeyValueObservation] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            NotificationCenter.default.addObserver(self, selector: #selector(follow), name: MacBarPlace.changed, object: nil)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard bar == nil, let stack = sequence(first: self as UIResponder, next: \.next).first(where: { $0 is UINavigationController }) as? UINavigationController
            else { return place() }
            bar = stack.navigationBar
            // The controller puts it back at every layout.
            let layer = stack.navigationBar.layer
            watches = [layer.observe(\.position) { [weak self] _, _ in MainActor.assumeIsolated { self?.place() } },
                       layer.observe(\.bounds) { [weak self] _, _ in MainActor.assumeIsolated { self?.place() } }]
            let page = sequence(first: self as UIResponder, next: \.next).first { $0 is UIViewController } as? UIViewController
            if let page = page?.view, !page.subviews.contains(where: { $0 is Slide }) { page.insertSubview(Slide(), at: 0) }
            place()
        }

        private func place() {
            guard let bar, let room = bar.superview?.bounds.width, room > 0,
                  bar.window?.windowScene === MacCommands.mainScene else { return }
            let frame = CGRect(x: MacBarPlace.inset, y: bar.frame.minY, width: room - MacBarPlace.inset, height: bar.frame.height)
            if bar.frame != frame { bar.frame = frame }
        }

        /// With the sidebar.
        @objc private func follow() {
            guard !UIAccessibility.isReduceMotionEnabled else { return place() }
            UIView.animate(withDuration: 0.25) {
                self.place()
                self.bar?.layoutIfNeeded()
            }
        }
    }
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
    let sidebarShown: Bool
    /// The title bar's height; 0 in full screen, which has none.
    @State private var height = MacWindowMetrics.titleBar
    @State private var window: NSObject?

    func body(content: Content) -> some View {
        content
            // The system puts the sidebar's card a title bar's height under the
            // split view's top, wherever that is: this leaves it the margin it
            // has on its other sides.
            .padding(.top, height > 0 ? Space.s - 2 * height : 0)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { height = $0 }
            .background {
                MacSceneReader { scene in
                    scene.titlebar?.separatorStyle = .none
                    Task { window = await MacBridge.window(of: scene) }
                }
            }
            // Full screen has no window buttons.
            .onChange(of: sidebarShown || height == 0) { _, clear in MacBarPlace.inset = clear ? 0 : MacWindowMetrics.windowButtons }
            .onChange(of: window) {
                if let window { MacBridge.shared?.setButtons(window, hidden: false, middle: MacWindowMetrics.barMiddle) }
            }
    }
}

private extension View {
    /// A link or a file opened with the app is for the main window, which
    /// comes back for it. Without this an open one takes it and does nothing.
    func leavesLinksToMain() -> some View { handlesExternalEvents(preferring: [], allowing: []) }
}
#endif
