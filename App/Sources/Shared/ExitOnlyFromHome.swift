import SwiftUI
import UIKit

#if os(tvOS)
/// The one way out of the app with Menu (Back) is from the Home tab in the
/// tab bar (John, 2026-12-09: "the only way to back out of the app should be
/// when the cursor is on Home"). The Home Screen button on the remote always
/// leaves, as everywhere on Apple TV.
///
/// tvOS leaves the app when a Menu press reaches it with nobody to take it:
/// with focus on a tab in the tab bar, or with nothing focused at all. Both
/// come here first:
///
/// - Focus in the tab bar with a page pushed in the open tab (a series
///   page, a Settings page; Home too): Menu goes back to the page before,
///   with focus in it, as it does from inside the page (John, 2026-12-22).
/// - Focus on Library, Collection, Search or Settings in the tab bar, at the
///   tab's top: Menu selects Home and puts focus on it. The next Menu leaves
///   the app.
/// - Nothing focused (a focused row went away, say) with no sheet, alert or
///   full-screen cover up: Menu selects Home and puts focus on it, on the
///   Home tab too, instead of leaving.
/// - Focus on Home in the tab bar, at its top: the press goes through and
///   the app closes (the system's rule).
///
/// Every other press is left alone: inside a tab's content Menu still goes
/// back a page, closes a drawer, scrolls to the top or moves to the tab bar
/// as before (docs/CONTROLS.md, "Closing and going back").
///
/// Put it in the main tab view's background. While it is in a window it adds
/// one Menu recognizer to that window, which only takes a press in the cases
/// above (`gestureRecognizer(_:shouldReceive:)`), so it sees the press
/// whichever view has focus and removes itself when the tabs go away (the
/// profile picker, the welcome).
struct ExitOnlyFromHome: UIViewRepresentable {
    /// Whether Home is the selected tab.
    var isHome: Bool
    /// Selects the Home tab.
    var goHome: () -> Void

    func makeUIView(context: Context) -> GateView {
        let view = GateView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: GateView, context: Context) {
        context.coordinator.gate = self
    }

    static func dismantleUIView(_ view: GateView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(gate: self) }

    final class GateView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { coordinator?.attach(to: window) } else { coordinator?.detach() }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var gate: ExitOnlyFromHome
        private weak var window: UIWindow?
        private var recognizer: UITapGestureRecognizer?

        init(gate: ExitOnlyFromHome) {
            self.gate = gate
        }

        func attach(to window: UIWindow) {
            guard self.window !== window else { return }
            detach()
            self.window = window
            // When it recognizes, the views get the press cancelled instead
            // of ended (`cancelsTouchesInView`, on by default, covers
            // presses), so the system never sees it end and doesn't leave.
            let menu = UITapGestureRecognizer(target: self, action: #selector(menuPressed(_:)))
            menu.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
            menu.allowedTouchTypes = []
            menu.delegate = self
            window.addGestureRecognizer(menu)
            recognizer = menu
        }

        func detach() {
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            window = nil
        }

        @objc private func menuPressed(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let window else { return }
            if focusIsInTabBar, let stack = Self.openStack(from: window.rootViewController, in: window) {
                goBack(in: stack, window: window)
                return
            }
            gate.goHome()
            // After SwiftUI has selected Home: focus the Home tab, so the
            // bar shows Home selected and focused, and the next Menu leaves.
            DispatchQueue.main.async { [weak self] in self?.focusHomeTab() }
        }

        /// Focus into the page first, so going back lands where Back from
        /// inside it does (the poster it was opened from), not on the tab bar.
        private func goBack(in stack: UINavigationController, window: UIWindow) {
            guard let page = stack.topViewController, let system = UIFocusSystem.focusSystem(for: window) else { return }
            if let item = Self.firstFocusItem(in: page.view) {
                system.requestFocusUpdate(to: item)
                system.updateFocusIfNeeded()
            }
            NSLog("GATE asked, in tab bar: %d", focusIsInTabBar ? 1 : 0)
            pop(page, from: stack, tries: 12)
        }

        /// Pops `page` once focus has left the tab bar, or after `tries`
        /// waits (0.4 s) anyway.
        private func pop(_ page: UIViewController, from stack: UINavigationController, tries: Int) {
            guard stack.topViewController === page else { return }
            guard tries == 0 || !focusIsInTabBar else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                    self?.pop(page, from: stack, tries: tries - 1)
                }
                return
            }
            NSLog("GATE pop, tries left %d, in tab bar: %d", tries, focusIsInTabBar ? 1 : 0)
            stack.popViewController(animated: !UIAccessibility.isReduceMotionEnabled)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, let window = self.window, let system = UIFocusSystem.focusSystem(for: window) else { return }
                NSLog("GATE 1 s after pop, in tab bar: %d, focused %@", self.focusIsInTabBar ? 1 : 0, String(describing: system.focusedItem))
                guard self.focusIsInTabBar, let top = stack.topViewController, let item = Self.firstFocusItem(in: top.view) else { return }
                system.requestFocusUpdate(to: item)
                system.updateFocusIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    NSLog("GATE asked again, in tab bar: %d, focused %@", self.focusIsInTabBar ? 1 : 0, String(describing: system.focusedItem))
                }
            }
        }

        private func focusHomeTab() {
            guard let window, let home = Self.homeTabButton(in: window) else { return }
            UIFocusSystem.focusSystem(for: window)?.requestFocusUpdate(to: home)
        }

        /// Whether this Menu press would otherwise leave the app.
        private func takes(_ press: UIPress) -> Bool {
            guard press.type == .menu, let window, !window.isHidden else { return false }
            let focused = UIFocusSystem.focusSystem(for: window)?.focusedItem
            if let view = focused as? UIView {
                // In the tab bar the system leaves the app: a pushed page goes
                // back instead, and off Home, go Home.
                return TabBarScrollReset.isInTabBar(view)
                    && (!gate.isHome || Self.openStack(from: window.rootViewController, in: window) != nil)
            }
            // Something other than a view has focus: leave it to its owner.
            if focused != nil { return false }
            // Nothing focused. A sheet, alert or full-screen cover closes on
            // Menu as usual; only with the tabs alone on screen does Menu
            // go to Home instead of leaving.
            return !Self.isPresenting(window.rootViewController)
        }

        private var focusIsInTabBar: Bool {
            guard let window, let view = UIFocusSystem.focusSystem(for: window)?.focusedItem as? UIView else { return false }
            return TabBarScrollReset.isInTabBar(view)
        }

        // MARK: Finding things

        private static func firstFocusItem(in container: UIFocusItemContainer) -> UIFocusItem? {
            for item in container.focusItems(in: container.coordinateSpace.bounds) {
                if item.canBecomeFocused { return item }
                if let inner = item.focusItemContainer, let found = firstFocusItem(in: inner) { return found }
            }
            return nil
        }

        /// The open tab's navigation stack, when it has a page pushed.
        private static func openStack(from controller: UIViewController?, in window: UIWindow) -> UINavigationController? {
            guard let controller, controller.viewIfLoaded?.window === window else { return nil }
            if let stack = controller as? UINavigationController, stack.viewControllers.count > 1 { return stack }
            if let tabs = controller as? UITabBarController { return openStack(from: tabs.selectedViewController, in: window) }
            return controller.children.lazy.compactMap { openStack(from: $0, in: window) }.first
        }

        /// Whether `controller`, or any controller inside it, has presented
        /// another one (a sheet, an alert, a full-screen cover).
        private static func isPresenting(_ controller: UIViewController?) -> Bool {
            guard let controller else { return false }
            if controller.presentedViewController != nil { return true }
            return controller.children.contains { isPresenting($0) }
        }

        /// The Home tab's button: the tab bar's leading focusable button
        /// (Home is the first tab, `RootView`).
        static func homeTabButton(in window: UIWindow) -> UIView? {
            guard let bar = tabBar(in: window) else { return nil }
            let buttons = focusableViews(in: bar)
            guard !buttons.isEmpty else { return nil }
            let rightToLeft = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let sorted = buttons.sorted {
                $0.convert($0.bounds, to: bar).minX < $1.convert($1.bounds, to: bar).minX
            }
            return rightToLeft ? sorted.last : sorted.first
        }

        /// The system tab bar: a `UITabBar`, or else a short view whose
        /// class is named like one (as `TabBarScrollReset.isInTabBar`).
        private static func tabBar(in window: UIWindow) -> UIView? {
            find(in: window) { $0 is UITabBar }
                ?? find(in: window) { String(describing: type(of: $0)).contains("TabBar") && $0.bounds.height < 240 }
        }

        private static func find(in view: UIView, where matches: (UIView) -> Bool) -> UIView? {
            guard !view.isHidden else { return nil }
            if matches(view) { return view }
            for subview in view.subviews {
                if let found = find(in: subview, where: matches) { return found }
            }
            return nil
        }

        private static func focusableViews(in view: UIView) -> [UIView] {
            guard !view.isHidden, view.alpha > 0.01 else { return [] }
            if view.canBecomeFocused { return [view] }
            return view.subviews.flatMap { focusableViews(in: $0) }
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            takes(press)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // A taken press is this gate's alone.
            false
        }
    }
}
#endif
