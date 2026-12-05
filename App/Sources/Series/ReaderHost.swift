import SwiftUI
import MangaCore
#if os(iOS)
import UIKit
#endif

/// What series detail hands to the reader.
struct ReaderRoute: Identifiable {
    let id = UUID()
    let series: SeriesSummary
    let chapters: [Chapter]
    let start: Chapter
    /// Page to open at (a bookmark). Nil resumes saved progress.
    var startPage: Int? = nil
}

/// Presents the reader full screen from series detail.
struct ReaderHost: View {
    let route: ReaderRoute

    var body: some View {
        ReaderView(series: route.series, chapters: route.chapters, start: route.start, startPage: route.startPage)
            // The reader keeps its own page colors and dark menus, also on
            // iPhone and iPad in light mode (ReaderDarkAppearance).
            .readerDarkAppearance()
    }
}

extension View {
    /// Dark for a reader presented full screen, without touching the
    /// screens behind it.
    ///
    /// iPhone and iPad: `.preferredColorScheme(.dark)` here flipped the
    /// screen behind the cover (series page, Home) to dark for 135 to
    /// 255 ms in Light mode as the cover started to present, then back:
    /// the "blink" when opening a chapter (John, 2026-12-04; recorded on
    /// iOS 27.2). The SwiftUI content gets the dark scheme from the
    /// environment instead, and the cover's own view controller is dark
    /// for UIKit (menus, popovers and sheets the reader presents), so
    /// nothing outside the cover changes.
    ///
    /// tvOS is dark everywhere, so it keeps the preference.
    func readerDarkAppearance() -> some View {
        #if os(iOS)
        environment(\.colorScheme, .dark)
            .background(DarkPresentationAnchor().frame(width: 0, height: 0).accessibilityHidden(true))
        #else
        preferredColorScheme(.dark)
        #endif
    }
}

#if os(iOS)
/// Sets `overrideUserInterfaceStyle = .dark` on the view controller that
/// presents this view (the full-screen cover's), once it's in a window.
private struct DarkPresentationAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> AnchorView { AnchorView() }
    func updateUIView(_ uiView: AnchorView, context: Context) {}

    final class AnchorView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let presented = presentedController else { return }
            if presented.overrideUserInterfaceStyle != .dark {
                presented.overrideUserInterfaceStyle = .dark
            }
        }

        /// The cover's own controller: the first controller up the
        /// responder chain, then its parents to the top (a child reports
        /// its presented ancestor's `presentingViewController`, so stopping
        /// at the first one that has one left the override on an inner
        /// child, and Look Up's sheet came up light). Only a presented
        /// one, never the window's root, so the screens behind stay as
        /// they are.
        private var presentedController: UIViewController? {
            var responder: UIResponder? = next
            while let r = responder, !(r is UIViewController) { responder = r.next }
            guard var vc = responder as? UIViewController else { return nil }
            while let parent = vc.parent { vc = parent }
            guard vc.presentingViewController != nil, vc !== window?.rootViewController else { return nil }
            return vc
        }
    }
}
#endif
