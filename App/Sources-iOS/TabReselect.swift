import UIKit

/// The selected tab tapped again in the iPad menu, done the way the
/// iPhone's system tab bar does it: a pushed page pops back to the tab's
/// first screen; on the first screen, the page scrolls to the top (John
/// 2026-12-04). `NavigationReset.reselect(_:)` triggers it.
@MainActor
enum TabReselect {
    static func popToRootOrScrollToTop() {
        guard let window = keyWindow, let root = window.rootViewController,
              // A sheet or cover is up: the tab underneath stays as it is.
              root.presentedViewController == nil
        else { return }
        let animated = !UIAccessibility.isReduceMotionEnabled
        if let stack = visibleNavigationController(from: root, in: window), stack.viewControllers.count > 1 {
            stack.popToRootViewController(animated: animated)
        } else {
            TabBarScrollReset.scrollToTop(in: window)
        }
    }

    private static var keyWindow: UIWindow? {
        #if targetEnvironment(macCatalyst)
        MacCommands.mainScene?.keyWindow
        #else
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        #endif
    }

    /// The on-screen navigation controller of the selected tab: the first
    /// one found under the tab bar controller's selected tab, skipping
    /// controllers whose views are hidden or off the window (other tabs).
    private static func visibleNavigationController(from controller: UIViewController,
                                                    in window: UIWindow) -> UINavigationController? {
        guard controller.isViewLoaded, let view = controller.view, view.window === window, !view.isHidden else {
            return nil
        }
        if let stack = controller as? UINavigationController { return stack }
        if let tabs = controller as? UITabBarController {
            return tabs.selectedViewController.flatMap { visibleNavigationController(from: $0, in: window) }
        }
        for child in controller.children {
            if let stack = visibleNavigationController(from: child, in: window) { return stack }
        }
        return nil
    }
}
