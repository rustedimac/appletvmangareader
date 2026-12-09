import MangaCore
import SwiftUI

/// The iPad shell: iPad in a regular-width window (every iPad size and
/// orientation; not Split View or Slide Over, which keep the iPhone
/// layout). One place for its numbers, so every screen reads the same ones
/// (docs/DESIGN_GUIDE.md "The iPad shell"). The arithmetic lives in
/// MangaCore `IPadShellLayout`.
///
/// - Reading column: `iPadReadingFormColumn()` / `iPadReadingScrollColumn()`
///   center a column of `columnWidth(available:)`: 700 pt, or the window
///   less 80 pt on an iPad mini in portrait (664 pt).
/// - Grids and shelves keep the 20 pt content margins (`screenMargins()`).
/// - Page-end room: `pageEndRoom`, added inside every scroll view by the
///   margin rules, so a page scrolled to its end stops above the menu.
/// - Shelves end in half a poster: `shelfFit(available:spacing:preferred:)`.
enum IPadShell {
    /// The reading column's width in `available` points (inside the safe
    /// area).
    static func columnWidth(available: CGFloat) -> CGFloat {
        CGFloat(IPadShellLayout.columnWidth(available: Double(available)))
    }

    /// The room a page leaves at its end for the floating menu: the menu's
    /// height, its gap to the edge and 24 pt of air (108 pt).
    static let pageEndRoom: CGFloat = IPadTabMenuMetrics.clearance

    /// The preferred width of a Home shelf poster on iPad (mockup: 148 pt);
    /// `shelfFit` moves it a little per window so the row ends in half a
    /// poster.
    static let shelfPoster: CGFloat = 148

    /// How a sideways shelf starting at the content margin fills `available`
    /// points.
    static func shelfFit(available: CGFloat, spacing: CGFloat, preferred: CGFloat = shelfPoster,
                         minimum: CGFloat = 0) -> IPadShellLayout.ShelfFit {
        IPadShellLayout.shelfFit(available: Double(available), leadingMargin: IPadShellLayout.gridMargin,
                                 spacing: Double(spacing), preferred: Double(preferred), minimum: Double(minimum))
    }

    /// A large canvas's default posters are never narrower than this
    /// (`LargeCanvas.gridPosterWidth` 180 pt, less a little for the peek;
    /// TESTING_GUIDE IOS-31).
    static let largeCanvasMinPoster: CGFloat = 175
}
