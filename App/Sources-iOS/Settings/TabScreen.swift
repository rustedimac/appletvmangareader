import SwiftUI
import UIKit

/// The Look update's rules for the top and bottom of iPhone and iPad screens
/// (mockup sheet, "Tab screens", John 2026-12-07):
///
/// - A tab's root never repeats the tab's name: Settings and Collection have
///   no title, their first card or row is the top of the screen. The name
///   stays the page's `navigationTitle` (Back buttons) and a VoiceOver
///   heading, so the screen is still announced and found by the rotor.
/// - Rows scrolled up fade out under the status bar (the scroll-edge
///   effect), since there is no bar to carry it.
/// - Tapping the selected tab goes back to the tab's first screen, then to
///   the top: the iPhone tab bar does that itself; the iPad menu does it
///   through `NavigationReset.reselect` (PR #295).
/// - A pushed page has the small title in the bar beside Back
///   (`PageTitleAppearance`, John 2026-12-08) and ends in a soft
///   fade above the tab bar (`pushedPageEndFade`).
extension View {
    /// A tab's root with no title of its own. `title` names the screen for
    /// VoiceOver and Back. `scrollsUnderStatusBar` false: the screen's top
    /// row stays put (Collection's sections), so no top margin or fade.
    func untitledTabRoot(_ title: String, scrollsUnderStatusBar: Bool = true) -> some View {
        modifier(UntitledTabRoot(title: title, scrolls: scrollsUnderStatusBar))
    }

    /// The soft fade at the end of a pushed page: rows fade out over
    /// `TabScreenMetrics.endFade` above the bottom bar instead of running
    /// under it.
    func pushedPageEndFade() -> some View {
        modifier(PushedPageEndFade())
    }
}

enum TabScreenMetrics {
    /// The fade under the status bar on a tab root, below the status bar
    /// itself (mockup: the first card starts 10 pt under the status bar).
    static let topFade: CGFloat = 12
    /// The fade at the end of a pushed page (mockup: 26 pt).
    static let endFade: CGFloat = 26
    /// Room between the status bar and a tab root's first card.
    static let rootTopMargin: CGFloat = 10
}

private struct UntitledTabRoot: ViewModifier {
    let title: String
    let scrolls: Bool

    /// Rows that scroll under the status bar get a top margin and fade out
    /// there; a fixed top row (Collection's) needs neither.
    @ViewBuilder private func rows(_ content: Content) -> some View {
        if scrolls {
            content
                .contentMargins(.top, TabScreenMetrics.rootTopMargin, for: .scrollContent)
                .overlay(alignment: .top) { StatusBarFade() }
        } else {
            content
        }
    }

    func body(content: Content) -> some View {
        rows(content)
            .navigationTitle(title)
            .toolbar(.hidden, for: .navigationBar)
            // The screen's heading: nothing visible says "Settings", so
            // VoiceOver gets it here, first in reading order.
            .overlay(alignment: .topLeading) {
                // Real text in a 1 pt clipped frame and 1 % ink, so it can't be seen:
                // SwiftUI leaves clear (or fully transparent) views out of
                // the accessibility tree, so `.clear` text and an empty
                // `Color.clear` element were both missing from it.
                Text(title)
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(Color.primary.opacity(0.01))
                    .frame(width: 1, height: 1)
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("tabScreen.heading")
            }
    }
}

/// The page colour fading out from the status bar down, over the rows that
/// scroll under it.
private struct StatusBarFade: View {
    var body: some View {
        GeometryReader { proxy in
            let top = proxy.safeAreaInsets.top
            LinearGradient(stops: [.init(color: PageGround.grouped, location: 0),
                                   .init(color: PageGround.grouped, location: top / (top + TabScreenMetrics.topFade)),
                                   .init(color: PageGround.grouped.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: top + TabScreenMetrics.topFade)
                .ignoresSafeArea(edges: .top)
        }
        .frame(height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PushedPageEndFade: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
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
    /// The small bar title beside Back on every pushed page (John
    /// 2026-12-08): the UI face, semibold, as the system draws it.
    static let barFontName = "Pretendard-SemiBold"

    static func install() {
        let bar = UINavigationBar.appearance()
        if let base = UIFont(name: fontName, size: 34) {
            var attributes = bar.largeTitleTextAttributes ?? [:]
            attributes[.font] = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base)
            bar.largeTitleTextAttributes = attributes
        }
        if let base = UIFont(name: barFontName, size: 17) {
            var attributes = bar.titleTextAttributes ?? [:]
            attributes[.font] = UIFontMetrics(forTextStyle: .headline).scaledFont(for: base)
            bar.titleTextAttributes = attributes
        }
    }
}
