import Foundation

/// How wide the Mac's details beside the covers are, and what fits in them.
public enum DetailsBeside {
    public static let range = 280.0...600.0
    public static let start = 400.0
    /// The covers always keep this much, and the line beside them.
    static let covers = 441.0

    /// The width dragged to, or less while the page is narrower.
    public static func width(wanted: Double, page: Double) -> Double {
        max(range.lowerBound, min(wanted, range.upperBound, page - covers))
    }

    /// 96 pt at the narrowest, 150 from 480 on.
    public static func cover(width: Double) -> Double {
        (96 + 54 * min(1, max(0, (width - range.lowerBound) / 200))).rounded()
    }

    /// Lines of the description over a list of `rows` that keeps six in `height`,
    /// the room under the buttons. A short list leaves it more.
    public static func descriptionLines(height: Double, rows: Int = 6) -> Int {
        let least = height >= 350 ? 4 : height >= 315 ? 2 : 0
        // The tabs, the genres and the gaps; a row; a line.
        return least == 0 ? 0 : max(least, Int((height - 118 - Double(rows) * 28) / 16))
    }
}
