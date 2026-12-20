import Foundation
import CoreGraphics

/// One 4-koma strip on a page: four panels stacked top to bottom.
/// All values are fractions of the page's width (`left`, `right`) or
/// height (`edges`), so they apply to the full image whatever size the
/// detector looked at.
public struct KomaStrip: Hashable, Sendable {
    public var left: Double
    public var right: Double
    /// Five lines: the strip's top, the three cuts between panels (each in
    /// the middle of its gutter), and the strip's bottom.
    public var edges: [Double]

    public init(left: Double, right: Double, edges: [Double]) {
        self.left = left
        self.right = right
        self.edges = edges
    }

    /// The part of the page holding panels `first...last` (0-based), as the
    /// margins to crop away around it.
    public func crop(panels first: Int, _ last: Int) -> CropInsets {
        CropInsets(top: edges[first], left: left, bottom: 1 - edges[last + 1], right: 1 - right)
    }
}

/// Finds the panels of a 4-koma page (John, 2026-12-19: read a 4-koma two
/// panels at a time). The reader is told the book is 4-koma, so this does
/// not have to discover the layout, only fit a known one:
///
/// - A page holds one strip, or two side by side split by an empty column
///   near the middle (printed volumes). Two strips read in the book's
///   direction: right strip first for right-to-left.
/// - A strip is four panels, so each strip needs exactly three cuts, each
///   the emptiest row near a quarter line. A bubble crossing one gutter
///   can't push a cut far, because each cut only looks near its own line.
/// - A title box above a strip stays with the first panel.
///
/// It is cheap (a few milliseconds on a 512-pixel grayscale thumbnail) and
/// gives the same answer every time. When the page doesn't fit (a cover, a
/// colour splash, an afterword), it returns nil and the reader shows the
/// whole page.
public enum KomaStripDetector {
    /// Longest side of the thumbnail it looks at. Gutters are 1-2% of a
    /// page's height, so this keeps them several pixels tall.
    public static let sampleSize = 512

    /// How far below the paper's brightness a pixel must be to count as ink.
    static let inkContrast = 45
    /// Share of ink a row or column may have and still count as empty.
    static let emptyLine = 0.03
    /// Each cut is looked for within this share of the strip's height of
    /// its quarter line.
    static let cutWindow = 0.1
    /// A cut row with more ink than this isn't a gutter.
    static let maxCutInk = 0.06
    /// The tallest panel may be at most this many times the shortest.
    static let maxPanelRatio = 1.6

    /// The strips of a page in reading order, or nil when the page doesn't
    /// look like 4-koma. `luma` is row-major grayscale, `width × height`.
    public static func detect(luma: [UInt8], width: Int, height: Int,
                              direction: ReadingDirection) -> [KomaStrip]? {
        guard width >= 16, height >= 32, luma.count >= width * height else { return nil }
        // Paper is the brightest common tone; dark pages aren't 4-koma.
        var histogram = [Int](repeating: 0, count: 256)
        for v in luma.prefix(width * height) { histogram[Int(v)] += 1 }
        var paper = 255, seen = 0
        while paper > 0 {
            seen += histogram[paper]
            if seen >= width * height / 10 { break }
            paper -= 1
        }
        guard paper >= 150 else { return nil }
        let inkBelow = UInt8(paper - inkContrast)

        // Ink per column and per row.
        var columnInk = [Double](repeating: 0, count: width)
        var rowInk = [Double](repeating: 0, count: height)
        var ink = [Bool](repeating: false, count: width * height)
        for y in 0..<height {
            for x in 0..<width where luma[y * width + x] < inkBelow {
                ink[y * width + x] = true
                columnInk[x] += 1
                rowInk[y] += 1
            }
        }
        // Outer edges of the art.
        let cols = columnInk.indices.filter { columnInk[$0] / Double(height) > 0.02 }
        let rows = rowInk.indices.filter { rowInk[$0] / Double(width) > 0.02 }
        guard let x0 = cols.first, let x1 = cols.last, let y0 = rows.first, let y1 = rows.last,
              x1 - x0 > width / 4, y1 - y0 > height / 2 else { return nil }

        // Two strips if an empty column runs down the middle.
        var strips = [(x0, x1)]
        let span = x1 - x0
        let midFrom = x0 + span * 3 / 10, midTo = x0 + span * 7 / 10
        if let gutter = emptiestRun(columnInk, from: midFrom, to: midTo, length: Double(y1 - y0 + 1)) {
            strips = [(x0, gutter - 1), (gutter + 1, x1)]
            if direction == .rightToLeft { strips.reverse() }
        }

        var result: [KomaStrip] = []
        for (a, b) in strips {
            guard let edges = cuts(ink: ink, width: width, columns: throughColumnsRemoved(ink: ink, width: width, x0: a, x1: b, y0: y0, y1: y1),
                                   y0: y0, y1: y1) else { return nil }
            // A strip of four panels is tall and narrow.
            guard Double(y1 - y0) > Double(b - a) * 1.2 else { return nil }
            result.append(KomaStrip(left: Double(a) / Double(width), right: Double(b + 1) / Double(width),
                                    edges: edges.map { Double($0) / Double(height) }))
        }
        return result
    }

    /// The five edges of one strip in thumbnail rows, or nil if three clean
    /// gutters aren't there.
    static func cuts(ink: [Bool], width: Int, columns: [Int], y0: Int, y1: Int) -> [Int]? {
        guard !columns.isEmpty else { return nil }
        let w = Double(columns.count)
        var profile = [Double](repeating: 0, count: y1 - y0 + 1)
        for y in y0...y1 {
            var n = 0
            for x in columns where ink[y * width + x] { n += 1 }
            profile[y - y0] = Double(n) / w
        }
        // Trim the strip's own empty top and bottom.
        guard let first = profile.firstIndex(where: { $0 > 0.02 }),
              let last = profile.lastIndex(where: { $0 > 0.02 }) else { return nil }
        let top = first, length = Double(last - first)
        var edges = [y0 + first]
        for k in 1...3 {
            let target = Double(top) + length * Double(k) / 4
            let from = max(top + 1, Int(target - length * cutWindow))
            let to = min(last - 1, Int(target + length * cutWindow))
            guard from < to else { return nil }
            // The emptiest row, nearest the quarter line on a tie, then the
            // middle of the gutter it belongs to.
            var best = from
            for y in from...to where profile[y] < profile[best] - 1e-9
                || (abs(profile[y] - profile[best]) < 1e-9 && abs(Double(y) - target) < abs(Double(best) - target)) {
                best = y
            }
            guard profile[best] <= maxCutInk else { return nil }
            var lo = best, hi = best
            while lo > from, profile[lo - 1] <= profile[best] + 0.01 { lo -= 1 }
            while hi < to, profile[hi + 1] <= profile[best] + 0.01 { hi += 1 }
            edges.append(y0 + (lo + hi) / 2)
        }
        edges.append(y0 + last + 1)
        let heights = zip(edges.dropFirst(), edges).map { Double($0 - $1) }
        guard let low = heights.min(), let high = heights.max(), low > 0,
              high / low <= maxPanelRatio else { return nil }
        return edges
    }

    /// The strip's columns without those inked even across its emptiest
    /// row: a binding shadow or scanner edge runs through every gutter and
    /// says nothing about where they are. Panel sides break at gutters, so
    /// they stay.
    static func throughColumnsRemoved(ink: [Bool], width: Int, x0: Int, x1: Int, y0: Int, y1: Int) -> [Int] {
        let from = y0 + (y1 - y0) / 5, to = y1 - (y1 - y0) / 5
        guard from < to else { return Array(x0...x1) }
        var emptiest = from, least = Int.max
        for y in from...to {
            var n = 0
            for x in x0...x1 where ink[y * width + x] { n += 1 }
            if n < least { least = n; emptiest = y }
        }
        return (x0...x1).filter { x in
            !(max(y0, emptiest - 1)...min(y1, emptiest + 1)).allSatisfy { ink[$0 * width + x] }
        }
    }

    /// Middle of the emptiest run of columns between `from` and `to`, if it
    /// is empty enough to be the gap between two strips.
    static func emptiestRun(_ columnInk: [Double], from: Int, to: Int, length: Double) -> Int? {
        guard from < to else { return nil }
        var best = from
        for x in from...to where columnInk[x] < columnInk[best] { best = x }
        guard columnInk[best] / length < emptyLine else { return nil }
        var lo = best, hi = best
        while lo > from, columnInk[lo - 1] / length < emptyLine { lo -= 1 }
        while hi < to, columnInk[hi + 1] / length < emptyLine { hi += 1 }
        return (lo + hi) / 2
    }

    /// The panel pairs of a decoded page (see `pairs`), or none when the
    /// page doesn't look like 4-koma.
    public static func pairs(in image: CGImage, direction: ReadingDirection) -> [CropInsets] {
        guard let (luma, w, h) = BorderCropDetector.grayscaleThumbnail(image, size: sampleSize),
              let strips = detect(luma: luma, width: w, height: h, direction: direction) else { return [] }
        return pairs(strips)
    }

    /// The two-panel views of a page in reading order: each strip's top
    /// pair, then its bottom pair, as crops of the page.
    public static func pairs(_ strips: [KomaStrip]) -> [CropInsets] {
        strips.flatMap { [$0.crop(panels: 0, 1), $0.crop(panels: 2, 3)] }
    }
}
