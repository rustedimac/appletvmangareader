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
///   (`PageTitleAppearance`, John 2026-12-08). Its rows run under the glass
///   tab bar; a fade of its own above the bar was a dark band across them
///   (John, 2026-12-24).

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
        // Seven server types of equal width cut off "Suwayomi" in Settings.
        UISegmentedControl.appearance().apportionsSegmentWidthsByContent = true
        #endif
    }
}
