import SwiftUI
import UIKit

extension View {
    /// Apple TV: while the page is scrolled down, Back (Menu) first scrolls
    /// it all the way up and puts focus on the top left item, instead of
    /// going to the tab bar or leaving the page. At the top, Back does what
    /// it always did. It stands in for tapping the status bar on iPhone and
    /// iPad, which Apple TV has no equivalent of (John, 2026-12-02).
    ///
    /// Put it on the vertical `ScrollView`'s content (the stack directly
    /// inside it), not on the scroll view: it finds the scroll view from
    /// inside, and Back is only taken while focus is inside the content.
    /// iPhone and iPad: nothing.
    @ViewBuilder func backScrollsToTop() -> some View {
        #if os(tvOS)
        modifier(BackScrollsToTop())
        #else
        self
        #endif
    }

    /// Marks the item Back puts focus on after scrolling to the top, for
    /// a page whose top left item isn't the one tvOS would pick by itself
    /// (Library: the first library chip, not the icons at the top right).
    /// Only inside a page with `backScrollsToTop()`.
    @ViewBuilder func backToTopFocus(_ isTarget: Bool = true) -> some View {
        #if os(tvOS)
        modifier(BackToTopFocus(isTarget: isTarget))
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct BackToTopScopeKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

private extension EnvironmentValues {
    var backToTopScope: Namespace.ID? {
        get { self[BackToTopScopeKey.self] }
        set { self[BackToTopScopeKey.self] = newValue }
    }
}

private struct BackToTopFocus: ViewModifier {
    let isTarget: Bool
    @Environment(\.backToTopScope) private var scope

    func body(content: Content) -> some View {
        if let scope {
            content.prefersDefaultFocus(isTarget, in: scope)
        } else {
            content
        }
    }
}

private struct BackScrollsToTop: ViewModifier {
    @Namespace private var scope
    @Environment(\.resetFocus) private var resetFocus
    @State private var tracker = ScrollTopTracker()

    func body(content: Content) -> some View {
        content
            .background(ScrollViewFinder(tracker: tracker))
            .environment(\.backToTopScope, scope)
            .focusScope(scope)
            // Nil at the top, so Back goes on to the tab bar or the page
            // before, as it always did.
            .onExitCommand(perform: tracker.isScrolledDown ? scrollToTop : nil)
    }

    private func scrollToTop() {
        tracker.scrollToTop { [resetFocus, scope] in
            // Focus starts again from the top: the top left item, as when
            // the page first opened.
            resetFocus(in: scope)
        }
    }
}

/// Watches one vertical scroll view's offset and says whether it's scrolled
/// down from the top.
@MainActor @Observable
final class ScrollTopTracker {
    /// Scrolled further down than `tolerance` from the top.
    private(set) var isScrolledDown = false
    @ObservationIgnored private weak var scrollView: UIScrollView?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// Within this of the top counts as at the top (points).
    static let tolerance: CGFloat = 4

    func attach(_ scrollView: UIScrollView?) {
        guard scrollView !== self.scrollView else { return }
        self.scrollView = scrollView
        observation = scrollView?.observe(\.contentOffset, options: [.initial, .new]) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.update(view) }
        }
        if scrollView == nil { isScrolledDown = false }
    }

    private func update(_ scrollView: UIScrollView) {
        let down = scrollView.contentOffset.y > Self.topOffset(scrollView) + Self.tolerance
        if down != isScrolledDown { isScrolledDown = down }
    }

    private static func topOffset(_ scrollView: UIScrollView) -> CGFloat {
        -scrollView.adjustedContentInset.top
    }

    /// Scrolls to the top, then calls `done` once the top is on screen.
    func scrollToTop(then done: @escaping () -> Void) {
        guard let scrollView else { done(); return }
        let animated = !UIAccessibility.isReduceMotionEnabled
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: Self.topOffset(scrollView)),
                                    animated: animated)
        // UIKit's animated content-offset scroll takes about 0.3 s. Moving
        // focus during it would scroll back toward the old item.
        if animated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: done)
        } else {
            DispatchQueue.main.async(execute: done)
        }
    }
}

/// A zero-size view inside the scroll content that hands the enclosing
/// `UIScrollView` to the tracker.
private struct ScrollViewFinder: UIViewRepresentable {
    let tracker: ScrollTopTracker

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.tracker = tracker
        return view
    }

    func updateUIView(_ view: FinderView, context: Context) {
        view.tracker = tracker
    }

    final class FinderView: UIView {
        weak var tracker: ScrollTopTracker?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // The scroll view is set up by the time this is in a window.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.tracker?.attach(self.window == nil ? nil : self.enclosingScrollView)
            }
        }

        /// The nearest vertical scroll view above this one.
        private var enclosingScrollView: UIScrollView? {
            var current = superview
            while let view = current {
                if let scrollView = view as? UIScrollView { return scrollView }
                current = view.superview
            }
            return nil
        }
    }
}
#endif
