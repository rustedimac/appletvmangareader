import SwiftUI
#if os(tvOS)
import UIKit
#endif

extension View {
    /// Apple TV: hides the index that Apple TV draws at the right edge of a
    /// long scroll view while it scrolls fast (a column of dots and a round
    /// marker), on a page with an index of its own. The Library's A–Z bar
    /// sits in the same place, and the two drew over each other (John
    /// 2026-12-09: "it's all jumbled and messed up"). Fast scrolling itself
    /// is unchanged.
    ///
    /// Put it on the vertical `ScrollView`'s content: it finds the scroll
    /// view from inside. iPhone and iPad: nothing.
    @ViewBuilder func hidesSystemScrollIndex(_ hidden: Bool) -> some View {
        #if os(tvOS)
        background(SystemScrollIndexSetter(hidden: hidden))
        #else
        self
        #endif
    }
}

#if os(tvOS)
/// Sets `indexDisplayMode` on the nearest scroll view above it.
private struct SystemScrollIndexSetter: UIViewRepresentable {
    let hidden: Bool

    func makeUIView(context: Context) -> SetterView { SetterView() }

    func updateUIView(_ view: SetterView, context: Context) {
        view.hidesIndex = hidden
    }

    final class SetterView: UIView {
        var hidesIndex = false {
            didSet { if hidesIndex != oldValue { apply() } }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // The scroll view is set up by the time this is in a window.
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        private func apply() {
            guard window != nil, let scrollView = enclosingScrollView else { return }
            scrollView.indexDisplayMode = hidesIndex ? .alwaysHidden : .automatic
        }

        /// The nearest scroll view above this one.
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
