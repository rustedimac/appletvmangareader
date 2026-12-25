#if os(tvOS)
import SwiftUI
import UIKit

/// A badge on an Apple TV tab, like the one iOS shows with `.badge(_:)`
/// (John 2026-12-01: "does apple tv not support a badge overlay?").
///
/// SwiftUI's `.badge(_:)` isn't available on tvOS 17, but the tab bar
/// SwiftUI uses underneath is a `UITabBarController`, whose items take a
/// `badgeValue` on tvOS too. This finds that controller from the window
/// and sets the badge on the tab at `index`, so it shows before the tab is
/// ever opened (tvOS builds a tab's screen only when it's first selected).
///
/// tvOS pins the badge to the title's top right corner, over its last
/// letter, so the tab's title gets room after it while badged
/// (`TVTabBadge.title(_:badged:)`). tvOS hides badges on the focused tab.
struct TVTabBadge: UIViewControllerRepresentable {
    /// The tab's position in the TabView, from 0.
    var index: Int
    /// The badge text, or nil for none.
    var value: String?

    func makeUIViewController(context: Context) -> Controller { Controller() }

    /// The tab's title, with room after it for the badge when there is
    /// one (no-break spaces, which UIKit doesn't trim).
    static func title(_ title: String, badged: Bool) -> String {
        badged ? title + "\u{00A0}\u{00A0}\u{00A0}" : title
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.badge = (index, value)
    }

    final class Controller: UIViewController {
        var badge: (index: Int, value: String?) = (0, nil) {
            didSet { apply() }
        }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isHidden = true
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        private func apply() {
            applyNow()
            // SwiftUI may still be building the tab bar, or rebuild an item
            // when its title changes: set it again once that has settled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.applyNow() }
        }

        private func applyNow() {
            let tabBar = tabBarController()?.tabBar
            // With these settings the system writes the other tabs in white
            // on its light bar in Light.
            let needsLabelColor = traitCollection.accessibilityContrast == .high || UIAccessibility.isReduceTransparencyEnabled
            tabBar?.unselectedItemTintColor = needsLabelColor ? .label : nil
            guard let items = tabBar?.items,
                  items.indices.contains(badge.index) else { return }
            let item = items[badge.index]
            guard item.badgeValue != badge.value else { return }
            item.badgeValue = badge.value
            item.badgeColor = .systemRed
        }

        private func tabBarController() -> UITabBarController? {
            guard let root = view.window?.rootViewController else { return nil }
            return Self.find(in: root)
        }

        static func find(in controller: UIViewController) -> UITabBarController? {
            if let tabs = controller as? UITabBarController { return tabs }
            for child in controller.children {
                if let tabs = find(in: child) { return tabs }
            }
            return nil
        }
    }
}
#endif
