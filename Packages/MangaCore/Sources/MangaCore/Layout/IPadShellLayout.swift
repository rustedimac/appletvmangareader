import Foundation

/// The iPad shell's numbers (iPad in a regular-width window: the floating
/// tab menu in the bottom trailing corner, no tab bar). Pure arithmetic in
/// points, so the app (`IPadShell`) and tests share one source.
///
/// - The reading column: pages that read as one column (Settings, the
///   series page, Search, Collection's row sections, sheets such as
///   Downloads) are at most 700 pt wide and centered, with at least 40 pt
///   on each side. On an iPad mini in portrait (744 pt) the column is
///   664 pt; on every larger iPad it is 700 pt.
/// - Grids and shelves keep the 20 pt content margins.
/// - Page-end room: a page scrolled to its end stops above the menu.
/// - Shelf peek: a sideways shelf of posters ends in half a poster at the
///   trailing edge, never a sliver.
public enum IPadShellLayout {
    /// The reading column's widest.
    public static let columnMax: Double = 700
    /// At least this much on each side of the reading column.
    public static let columnSide: Double = 40
    /// The content margin of grids and shelves.
    public static let gridMargin: Double = 20

    /// The reading column's width in a window `available` points wide
    /// (inside the safe area).
    public static func columnWidth(available: Double, columnMax: Double = IPadShellLayout.columnMax) -> Double {
        max(0, min(columnMax, available - 2 * columnSide))
    }

    /// The inset on each side that centers the reading column, whole points.
    public static func columnInset(available: Double, columnMax: Double = IPadShellLayout.columnMax) -> Double {
        ((available - columnWidth(available: available, columnMax: columnMax)) / 2).rounded(.down)
    }

    /// A shelf peek narrower than this reads as a clipped poster, not as a
    /// hint that the row scrolls (design council, 2026-12-07).
    public static let minPeek: Double = 40

    /// How a sideways shelf of posters fills a window: `visible` whole
    /// posters, then half of the next one at the trailing edge.
    public struct ShelfFit: Equatable, Sendable {
        /// Whole posters on screen.
        public let visible: Int
        /// The poster width, whole points.
        public let posterWidth: Double
        /// How much of the next poster shows at the trailing edge.
        public let peek: Double
    }

    /// The poster width for a shelf `available` points wide (the window
    /// inside the safe area) that starts at `leadingMargin` and runs to the
    /// window's trailing edge, `spacing` between posters: the count of
    /// whole posters whose width comes closest to `preferred`, then that
    /// width so the row ends in half a poster. iPad 11-inch landscape
    /// (1,194 pt): 7 posters of 145 pt and a 72 pt peek; iPad mini portrait
    /// (744 pt): 4 of 150 pt and a 75 pt peek.
    /// `minimum`: posters never narrower than this (a large canvas keeps
    /// its larger posters); the row then ends in a little less than half a
    /// poster, still never under `minPeek`.
    public static func shelfFit(available: Double, leadingMargin: Double = gridMargin,
                                spacing: Double, preferred: Double, minimum: Double = 0) -> ShelfFit {
        let run = available - leadingMargin
        guard run > 0, preferred > 0 else {
            return ShelfFit(visible: 1, posterWidth: preferred, peek: 0)
        }
        func width(_ count: Int) -> Double {
            // count posters and their gaps, then half a poster.
            ((run - Double(count) * spacing) / (Double(count) + 0.5)).rounded(.down)
        }
        var best = 1
        for count in 1...64 {
            let candidate = width(count)
            if candidate <= 0 { break }
            if abs(candidate - preferred) < abs(width(best) - preferred) { best = count }
        }
        var posterWidth = width(best)
        if posterWidth < minimum {
            posterWidth = minimum
            // Fewer whole posters until the next one shows at least minPeek.
            while best > 1, run - Double(best) * (posterWidth + spacing) < minPeek { best -= 1 }
        }
        let peek = run - Double(best) * (posterWidth + spacing)
        return ShelfFit(visible: best, posterWidth: posterWidth, peek: peek)
    }
}
