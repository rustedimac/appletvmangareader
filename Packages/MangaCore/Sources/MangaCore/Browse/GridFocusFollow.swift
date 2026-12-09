import Foundation

/// Apple TV poster grid: where to scroll when focus moves down one row, so
/// the rows below it are on screen, and so built, before the next press.
///
/// The grid is lazy: it builds only the rows near the screen. Apple TV
/// moves focus only to a poster that exists, and its own scroll stops with
/// the focused row at the bottom edge, so each Down waited for the slide to
/// bring the next row in, about 0.6 s, even with Down held (Grid Focus log,
/// 2026-12-09: 0 rows built below on every Down move). Up never waited,
/// because the rows above stay built. Centring the focused row, as Fast
/// Scroll does, keeps the rows below it built.
public enum GridFocusFollow {
    public enum Target: Equatable, Sendable {
        /// Centre the row of the poster at `index`.
        case center(index: Int)
        /// Bring the poster at `index`, in the row below, to the bottom
        /// edge: near the end, where centring would ask for a spot past the
        /// end of the grid.
        case bottom(index: Int)
    }

    /// Where to scroll after focus moved from `previous` to `index` in a
    /// grid of `count` posters, `columns` wide; nil when nothing needs to
    /// move: a move across, up, or more than one row (a jump), or onto the
    /// last row, which has nothing below it to build.
    public static func target(from previous: Int?, to index: Int, columns: Int, count: Int) -> Target? {
        guard let previous, columns > 0, (0..<count).contains(index), (0..<count).contains(previous) else {
            return nil
        }
        let row = index / columns
        guard row == previous / columns + 1 else { return nil }
        let rowsBelow = (count - 1) / columns - row
        if rowsBelow >= 2 { return .center(index: index) }
        if rowsBelow == 1 { return .bottom(index: min(index + columns, count - 1)) }
        return nil
    }
}
