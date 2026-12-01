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
struct TVTabBadge: UIViewControllerRepresentable {
    /// The tab's position in the TabView, from 0.
    var index: Int
    /// The badge text, or nil for none.
    var value: String?

    func makeUIViewController(context: Context) -> Controller { Controller() }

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
            // The tab bar may not exist on the first pass; try again soon.
            guard let items = tabBarController()?.tabBar.items else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.applyOnce() }
                return
            }
            set(items)
        }

        private func applyOnce() {
            if let items = tabBarController()?.tabBar.items { set(items) }
        }

        private func set(_ items: [UITabBarItem]) {
            guard items.indices.contains(badge.index) else { return }
            let item = items[badge.index]
            if plainTitle == nil { plainTitle = item.title }
            guard item.badgeValue != badge.value else { return }
            item.badgeValue = badge.value
            item.badgeColor = .systemRed
            // tvOS pins the badge to the title's top right corner, where it
            // covered the last letter of a text-only tab. Trying two ways
            // to move it clear (`-tvBadgeStyle pad|offset|plain`, pad by
            // default) until one is picked from screenshots.
            let style = UserDefaults.standard.string(forKey: "tvBadgeStyle") ?? "pad"
            switch style {
            case "offset":
                let appearance = UITabBarAppearance()
                appearance.configureWithDefaultBackground()
                for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                               appearance.compactInlineLayoutAppearance] {
                    layout.normal.badgePositionAdjustment = UIOffset(horizontal: 26, vertical: 0)
                }
                item.standardAppearance = badge.value == nil ? nil : appearance
            case "pad":
                // Room after the title for the badge (no-break spaces,
                // which UIKit doesn't trim).
                if let plainTitle {
                    item.title = badge.value == nil ? plainTitle : plainTitle + "\u{00A0}\u{00A0}\u{00A0}"
                    item.accessibilityLabel = plainTitle
                }
            default:
                break
            }
            item.accessibilityValue = badge.value == nil ? nil : "Server problem"
        }

        /// The tab's title without the room made for the badge.
        private var plainTitle: String?

        private func tabBarController() -> UITabBarController? {
            guard let root = view.window?.rootViewController else { return nil }
            return Self.find(in: root)
        }

        private static func find(in controller: UIViewController) -> UITabBarController? {
            if let tabs = controller as? UITabBarController { return tabs }
            for child in controller.children {
                if let tabs = find(in: child) { return tabs }
            }
            return nil
        }
    }
}
#endif
