import SwiftUI
import UIKit

/// The Look update's rules for the bottom of pushed iPhone and iPad pages
/// (mockup sheet, "Tab screens", John 2026-12-07). Every tab root has its
/// name in the bar row (`browseBar`; Home has the ato。 mark), John
/// 2026-12-20.
///
/// - Tapping the selected tab goes back to the tab's first screen, then to
///   the top: the iPhone tab bar does that itself; the iPad menu does it
///   through `NavigationReset.reselect` (PR #295).
/// - A pushed page has the small title in the bar beside Back
///   (`PageTitleAppearance`, John 2026-12-08) and ends in a soft
///   fade above the tab bar (`pushedPageEndFade`).
extension View {
    /// The soft fade at the end of a pushed page: rows fade out over
    /// `TabScreenMetrics.endFade` above the bottom bar instead of running
    /// under it.
    func pushedPageEndFade() -> some View {
        modifier(PushedPageEndFade())
    }
}

enum TabScreenMetrics {
    /// The fade at the end of a pushed page (mockup: 26 pt).
    static let endFade: CGFloat = 26
}

private struct PushedPageEndFade: ViewModifier {
    func body(content: Content) -> some View {
        content
            // The page ends above the fade, so its last line (usually a
            // footer) is never left half faded when scrolled to the end.
            .safeAreaPadding(.bottom, TabScreenMetrics.endFade)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [PageGround.grouped.opacity(0), PageGround.grouped],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: TabScreenMetrics.endFade)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// The grouped page ground (Apple's, in Light and Dark).
enum PageGround {
    static let grouped = Color(uiColor: .systemGroupedBackground)
}

/// Large titles of pushed pages in the title face (DM Serif Display, from
/// the Fonts PR), following Dynamic Type. Until that font is in the app the
/// system's own large title stays.
enum PageTitleAppearance {
    /// The title face's PostScript name (large titles).
    static let fontName = "DMSerifDisplay-Regular"

    static func install() {
        let bar = UINavigationBar.appearance()
        if let base = UIFont(name: fontName, size: 34) {
            var attributes = bar.largeTitleTextAttributes ?? [:]
            attributes[.font] = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base)
            bar.largeTitleTextAttributes = attributes
        }
        // The small bar title beside Back on every pushed page (John
        // 2026-12-08): the UI face, semibold, as the system draws it.
        var attributes = bar.titleTextAttributes ?? [:]
        attributes[.font] = AppFont.uiFont(.headline, weight: .semibold, family: .pretendard)
        bar.titleTextAttributes = attributes
        #if targetEnvironment(macCatalyst)
        // In the page, as on iPad. In the window's toolbar, titles can't
        // find their content line, and a corner drag to a small window
        // drops the bar into the page for good (docs/MAC.md).
        bar.preferredBehavioralStyle = .pad
        #endif
    }
}
