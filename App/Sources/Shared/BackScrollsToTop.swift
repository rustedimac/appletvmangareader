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
    ///
    /// `focusTop` puts focus on the page's top left item itself, for a page
    /// whose top left item isn't the one tvOS picks on its own (Library:
    /// the first library chip, not the icons at the top right). Without
    /// it, focus starts again from the top, as when the page opened.
    ///
    /// `enabled` false leaves Back alone, for a page that handles Back
    /// itself while it can (the series page, when it has Continue).
    @ViewBuilder func backScrollsToTop(enabled: Bool = true, focusTop: (() -> Void)? = nil) -> some View {
        #if os(tvOS)
        modifier(BackScrollsToTop(enabled: enabled, focusTop: focusTop))
        #else
        self
        #endif
    }

    /// Apple TV: Back (Menu) from anywhere in this content first puts focus
    /// on the selected button of the screen's section or category row above
    /// it (Collection: the open section, such as Favorites; Library: the open
    /// library), scrolling the page up first when it's scrolled down. Not the
    /// first poster and not the tab bar. Back from the row then does what it
    /// always did: the tab bar, then leaving (John, 2026-12-07).
    ///
    /// Put it on the content under the row (the grid or list), not on the
    /// stack that holds the row: Back is taken only while focus is inside
    /// the content, so on the row itself it goes on as before. Nil
    /// `focusRow` (no row to go to): nothing. iPhone and iPad: nothing.
    @ViewBuilder func backFocusesSectionRow(_ focusRow: (() -> Void)?) -> some View {
        #if os(tvOS)
        if let focusRow {
            modifier(BackFocusesSectionRow(focusRow: focusRow))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct BackFocusesSectionRow: ViewModifier {
    let focusRow: () -> Void
    @State private var tracker = ScrollTopTracker()

    func body(content: Content) -> some View {
        content
            .background(ScrollViewFinder(tracker: tracker))
            .onExitCommand { tracker.scrollToTop(then: focusRow) }
    }
}

private struct BackScrollsToTop: ViewModifier {
    let enabled: Bool
    let focusTop: (() -> Void)?
    @Namespace private var scope
    @Environment(\.resetFocus) private var resetFocus
    @State private var tracker = ScrollTopTracker()

    func body(content: Content) -> some View {
        content
            .background(ScrollViewFinder(tracker: tracker))
            .focusScope(scope)
            // Nil at the top, so Back goes on to the tab bar or the page
            // before, as it always did.
            .onExitCommand(perform: enabled && tracker.isScrolledDown ? scrollToTop : nil)
    }

    private func scrollToTop() {
        tracker.scrollToTop { [resetFocus, scope, focusTop] in
            if let focusTop {
                focusTop()
            } else {
                // Focus starts again from the top: the top left item, as
                // when the page first opened.
                resetFocus(in: scope)
            }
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
    /// Already at the top: just `done`, on the next turn of the run loop.
    ///
    /// With `isCurrent`, a page already at the top is held there too when
    /// focus moves in `done` (tvOS scrolls down to the newly focused item),
    /// unless it says focus has moved on since.
    func scrollToTop(while isCurrent: (() -> Bool)? = nil, then done: @escaping () -> Void) {
        guard let scrollView, isScrolledDown || isCurrent != nil else { DispatchQueue.main.async(execute: done); return }
        let animated = !UIAccessibility.isReduceMotionEnabled
        let wasScrolledDown = isScrolledDown
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: Self.topOffset(scrollView)),
                                    animated: animated)
        // Moving focus in `done` starts tvOS's own scroll, which replaces
        // ours and stops once the newly focused item shows: on the Library,
        // whose chip sits under the server's row, about 110 pt short of the
        // top with the tab bar hidden (2026-12-21). Finish the way up after
        // it, unless the page has moved on since (a Down right after Back).
        let finish = { [weak scrollView] in
            done()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak scrollView] in
                guard let scrollView, isCurrent?() ?? true else { return }
                let top = Self.topOffset(scrollView)
                guard scrollView.contentOffset.y > top + Self.tolerance, scrollView.contentOffset.y < top + 250 else { return }
                scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: top), animated: animated)
            }
        }
        // UIKit's animated content-offset scroll takes about 0.3 s. Moving
        // focus during it would scroll back toward the old item.
        if animated, wasScrolledDown {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: finish)
        } else {
            DispatchQueue.main.async(execute: finish)
        }
    }
}

/// A zero-size view inside the scroll content that hands the enclosing
/// `UIScrollView` to the tracker.
struct ScrollViewFinder: UIViewRepresentable {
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
