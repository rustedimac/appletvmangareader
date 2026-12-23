import UIKit

/// Where iOS will put the On Deck bar, read off the iPhone's tab bar, for
/// the first close of a reader: nothing was on deck, so there is no bar to
/// ask (`OnDeckZoom.landing`).
@MainActor
enum OnDeckTabBar {
    static func deckFrame(in window: UIWindow) -> CGRect? {
        guard let bar = tabs(under: window.rootViewController)?.tabBar, !bar.isHidden,
              // Up the side on an iPhone Duo: nothing along the bottom to go by.
              bar.bounds.width > bar.bounds.height else { return nil }
        let (buttons, glass) = frames(of: bar)
        guard let glass, let search = buttons.last else { return nil }
        let isLandscape = window.bounds.width > window.bounds.height
        // Folded: Search is a circle far from the one tab left, and the bar
        // goes between them. In landscape the two come in from the screen's
        // edges for it.
        if search.width <= OnDeckMetrics.phoneHeight, !buttons.dropLast().contains(where: { search.minX - $0.maxX < 100 }) {
            let mid = window.bounds.midX
            let outer = isLandscape ? OnDeckMetrics.phoneMaximumWidth : 2 * (search.maxX - mid)
            let width = outer - 2 * (search.width + OnDeckMetrics.phoneGapBesideTabs)
            return CGRect(x: mid - width / 2, y: search.minY, width: width, height: search.height)
        }
        let width = isLandscape ? max(glass.width, OnDeckMetrics.phoneMaximumWidth) : glass.width
        return CGRect(x: glass.midX - width / 2,
                      y: glass.minY - OnDeckMetrics.phoneGapAboveTabBar - OnDeckMetrics.phoneHeight,
                      width: width, height: OnDeckMetrics.phoneHeight)
    }

    private static func tabs(under controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        return controller.children.lazy.compactMap { tabs(under: $0) }.first
    }

    /// The tab bar's visible shape: its own frame runs the full width while
    /// its glass is inset from the sides. First the tab buttons (the views
    /// VoiceOver reads as buttons), left to right, then every view that
    /// stays within 12 pt of them, which adds the platter around them but
    /// not the wider containers (iPhone landscape has one 160 pt wider than
    /// the glass).
    private static func frames(of bar: UITabBar) -> (buttons: [CGRect], glass: CGRect?) {
        var all: [CGRect] = []
        var buttons: [CGRect] = []
        func walk(_ view: UIView, depth: Int) {
            guard depth < 10 else { return }
            for sub in view.subviews where !sub.isHidden && sub.alpha > 0.01 {
                let frame = sub.convert(sub.bounds, to: nil)
                if frame.width >= 30, frame.height >= 30 {
                    all.append(frame)
                    if sub.isAccessibilityElement, sub.accessibilityTraits.contains(.button) { buttons.append(frame) }
                }
                walk(sub, depth: depth + 1)
            }
        }
        walk(bar, depth: 0)
        let extent = buttons.reduce(CGRect.null) { $0.union($1) }
        guard !extent.isNull else { return ([], nil) }
        let reach = extent.insetBy(dx: -12, dy: -12)
        return (buttons.sorted { $0.minX < $1.minX }, all.filter { reach.contains($0) }.reduce(extent) { $0.union($1) })
    }
}
