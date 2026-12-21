import Foundation
import CoreGraphics

/// One 4-koma strip on a page: four panels stacked top to bottom (two
/// under a chapter opener's splash, where a strip is split over pages).
/// All values are fractions of the page's width (`left`, `right`) or
/// height (`edges`), so they apply to the full image whatever size the
/// detector looked at.
public struct KomaStrip: Hashable, Sendable {
    public var left: Double
    public var right: Double
    /// The strip's top, the cuts between panels (each in the middle of its
    /// gutter), and the strip's bottom: five lines, or three for two panels.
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

/// The 4-koma strips found on a page.
public struct KomaPage: Hashable, Sendable {
    /// The strips in reading order.
    public var strips: [KomaStrip]
    /// The page has other art beside the strips (a chapter opener's splash),
    /// so the reader shows the whole page before the panel pairs.
    public var partial: Bool

    public init(strips: [KomaStrip], partial: Bool) {
        self.strips = strips
        self.partial = partial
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
/// - A title box above a strip stays with the first panel, even when it is
///   about as tall as a panel.
/// - A chapter opener may set one strip beside a splash illustration, or
///   strips (often of two panels) under one: then only the strips are cut,
///   and the page is marked partial.
///
/// It is cheap (a few milliseconds on a 512-pixel grayscale thumbnail) and
/// gives the same answer every time. When the page doesn't fit (a cover, a
/// colour splash, an afterword), it returns nil and the reader shows the
/// whole page.
public enum KomaStripDetector {
    /// Longest side of the thumbnail it looks at. Gutters are 1-2% of a
    /// page's height, so this keeps them several pixels tall.
    public static let sampleSize = 512
    /// A second, larger look when nothing fits: some old scans have gutters
    /// too thin to survive at `sampleSize`.
    public static let retrySize = 768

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
    /// A title block above a strip may take up to this share of its height:
    /// about one panel. More, and it is likely a real panel, not a title.
    static let maxTitle = 0.2
    /// A strip beside other art, or under a title, is at least this many
    /// times taller than wide.
    static let minSideStripRatio = 1.8

    /// The strips of a page in reading order, or nil when the page doesn't
    /// look like 4-koma. `luma` is row-major grayscale, `width × height`.
    public static func detect(luma: [UInt8], width: Int, height: Int,
                              direction: ReadingDirection) -> KomaPage? {
        detect(luma: luma, width: width, height: height, direction: direction, panels: 4, splash: true)
    }

    /// `panels` per strip; `splash`: also look for strips under a splash.
    static func detect(luma: [UInt8], width: Int, height: Int, direction: ReadingDirection,
                       panels: Int, splash: Bool) -> KomaPage? {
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

        func strip(_ a: Int, _ b: Int) -> KomaStrip? {
            guard let edges = cuts(ink: ink, width: width, columns: throughColumnsRemoved(ink: ink, width: width, x0: a, x1: b, y0: y0, y1: y1),
                                   y0: y0, y1: y1, panels: panels),
                  // A strip of four panels is tall and narrow.
                  Double(y1 - y0) > Double(b - a) * 1.2,
                  // Panels side by side make a row layout, not a strip.
                  !zip(edges, edges.dropFirst()).contains(where: { splitsSideways(ink: ink, width: width, x0: a, x1: b, y0: $0, y1: $1) })
            else { return nil }
            return KomaStrip(left: Double(a) / Double(width), right: Double(b + 1) / Double(width),
                             edges: edges.map { Double($0) / Double(height) })
        }
        let whole = strips.compactMap { strip($0.0, $0.1) }
        if whole.count == strips.count { return KomaPage(strips: whole, partial: false) }

        // A chapter opener: tall strips beside other art, split off by empty columns.
        var sides = columnSpans(columnInk, from: x0, to: x1, length: Double(y1 - y0 + 1))
            .filter { $0.1 - $0.0 > span / 4 && Double(y1 - y0) >= Double($0.1 - $0.0) * minSideStripRatio }
        if direction == .rightToLeft { sides.reverse() }
        let found = sides.compactMap { strip($0.0, $0.1) }
        if !found.isEmpty { return KomaPage(strips: found, partial: true) }

        // A chapter opener: two strips under a splash or colour title, past
        // an empty band across the page in its top two thirds (a splash often
        // takes just over half). Look at what's below as a page of its own.
        guard splash else { return nil }
        var top = y0
        while top < y0 + (y1 - y0) * 2 / 3, let gap = rowInk[top...(y0 + (y1 - y0) * 2 / 3)].firstIndex(where: { $0 / Double(width) < emptyLine }),
              let below = rowInk[gap...y1].firstIndex(where: { $0 / Double(width) >= emptyLine }) {
            let h = height - below
            for n in [4, 2] {
                guard let page = detect(luma: Array(luma[(below * width)..<(height * width)]), width: width, height: h,
                                        direction: direction, panels: n, splash: false),
                      page.strips.count == 2, !page.partial else { continue }
                // Matching strips under art at least a panel tall whose lower
                // half spans their gutter: a row of panels, a cover or a
                // credits page don't fit that.
                let xs = page.strips.map { (Int($0.left * Double(width)), Int($0.right * Double(width))) }.sorted { $0.0 < $1.0 }
                let w0 = Double(xs[0].1 - xs[0].0), w1 = Double(xs[1].1 - xs[1].0)
                guard max(w0, w1) / min(w0, w1) <= 1.25, xs[0].1 <= xs[1].0,
                      Double(gap - y0) >= (page.strips[0].edges[1] - page.strips[0].edges[0]) * Double(h),
                      (xs[0].1...min(xs[1].0, width - 1)).allSatisfy({ x in
                          Double(((y0 + gap) / 2..<gap).filter { ink[$0 * width + x] }.count) >= Double(gap - y0) / 2 * emptyLine
                      }) else { break }
                return KomaPage(strips: page.strips.map {
                    KomaStrip(left: $0.left, right: $0.right, edges: $0.edges.map { (Double(below) + $0 * Double(h)) / Double(height) })
                }, partial: true)
            }
            top = below
        }
        return nil
    }

    /// Whether an empty column runs down the middle of a panel's band, so
    /// it's two panels side by side (A Channel, Birdwatching rows). A real
    /// panel's top and bottom borders ink every column across it.
    static func splitsSideways(ink: [Bool], width: Int, x0: Int, x1: Int, y0: Int, y1: Int) -> Bool {
        let from = x0 + (x1 - x0) * 3 / 10, to = x0 + (x1 - x0) * 7 / 10
        guard to > from, y1 > y0 else { return false }
        return (from...to).contains { x in !(y0..<y1).contains { ink[$0 * width + x] } }
    }

    /// Runs of inked columns between `from` and `to`, split by empty ones.
    static func columnSpans(_ columnInk: [Double], from: Int, to: Int, length: Double) -> [(Int, Int)] {
        var spans: [(Int, Int)] = [], start: Int?
        for x in from...to {
            let inked = columnInk[x] / length >= emptyLine
            if inked, start == nil { start = x }
            if !inked || x == to, let s = start { spans.append((s, inked ? x : x - 1)); start = nil }
        }
        return spans
    }

    /// The edges of one strip of `panels` in thumbnail rows, or nil if its
    /// clean gutters aren't there.
    static func cuts(ink: [Bool], width: Int, columns: [Int], y0: Int, y1: Int, panels: Int = 4) -> [Int]? {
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
        if let edges = fit(profile, top: first, last: last, panels: panels) { return edges.map { y0 + $0 } }
        // A tall title block: fit the panels below it, then give it to panel 1.
        // Only on a narrow strip: on a wide page this swallows a real row.
        guard Double(last - first) >= w * minSideStripRatio else { return nil }
        var top = first
        while let gap = profile[(top + 1)...last].firstIndex(where: { $0 <= maxCutInk }),
              let below = profile[gap...last].firstIndex(where: { $0 > maxCutInk }),
              Double(below - first) <= Double(last - first) * maxTitle {
            if var edges = fit(profile, top: below, last: last, panels: panels) {
                edges[0] = first
                return edges.map { y0 + $0 }
            }
            top = below
        }
        return nil
    }

    /// The edges of `panels` panels between `top` and `last` of a strip's
    /// ink profile, or nil if their clean gutters aren't there.
    static func fit(_ profile: [Double], top: Int, last: Int, panels: Int = 4) -> [Int]? {
        let length = Double(last - top)
        var edges = [top]
        for k in 1..<panels {
            let target = Double(top) + length * Double(k) / Double(panels)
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
            edges.append((lo + hi) / 2)
        }
        edges.append(last + 1)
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

    /// The views of a decoded page (see `pairs`), or none when the page
    /// doesn't look like 4-koma.
    public static func pairs(in image: CGImage, direction: ReadingDirection) -> [CropInsets] {
        detect(image, direction: direction).map(pairs) ?? []
    }

    /// The strips of a decoded page, or nil when it doesn't look like 4-koma.
    public static func detect(_ image: CGImage, direction: ReadingDirection) -> KomaPage? {
        if let (luma, w, h) = BorderCropDetector.grayscaleThumbnail(image, size: sampleSize),
           let page = detect(luma: luma, width: w, height: h, direction: direction) { return page }
        // The larger look only takes one whole strip: at that size thin text
        // reads as empty columns and rows.
        guard let (luma, w, h) = BorderCropDetector.grayscaleThumbnail(image, size: retrySize),
              let page = detect(luma: luma, width: w, height: h, direction: direction),
              page.strips.count == 1, !page.partial else { return nil }
        return page
    }

    /// The views of a page in reading order: the whole page first when it
    /// has other art (a partial page), then each strip's panels two at a
    /// time, as crops of the page.
    public static func pairs(_ page: KomaPage) -> [CropInsets] {
        (page.partial ? [.zero] : []) + page.strips.flatMap { s in
            stride(from: 0, to: s.edges.count - 1, by: 2).map { s.crop(panels: $0, $0 + 1) }
        }
    }

    /// The same views (see `pairs`) for the other reading direction: the
    /// strips swap order, each strip's own views stay top to bottom.
    public static func flipped(_ views: [CropInsets]) -> [CropInsets] {
        var strips: [[CropInsets]] = []
        for v in views where v != .zero {
            if strips.last?.last?.left == v.left { strips[strips.count - 1].append(v) } else { strips.append([v]) }
        }
        return views.filter { $0 == .zero } + strips.reversed().flatMap { $0 }
    }
}

/// 4-koma reading as a zoom (John, 2026-12-20): the page stays whole and
/// zoomable, each view (`KomaStripDetector.pairs`) is a place the zoom
/// steps to and settles on.
public enum KomaZoom {
    /// As far as a pinch goes, so a settled view is one a pinch can reach.
    public static let zoomRange: ClosedRange<Double> = 1...ReaderTouch.maxZoom

    /// The views of a page drawn at `frame`, in content coordinates.
    public static func regions(_ views: [CropInsets], frame: PageFrame,
                               origin: (x: Double, y: Double)) -> [ZoomRegion] {
        views.map { v in
            ZoomRegion(x: frame.x - origin.x + v.left * frame.width,
                       y: frame.y - origin.y + v.top * frame.height,
                       width: frame.width * (1 - v.left - v.right),
                       height: frame.height * (1 - v.top - v.bottom))
        }
    }

    /// Apple TV Side by Side (experimental, John 2026-12-20): each strip's
    /// pairs, one per column, strips in reading order. A pair shows two
    /// panels stacked, so a strip's two pairs side by side read down one
    /// column, then the next. Two columns always beat a row of four on a
    /// 16:9 screen: a strip would have to be nine times taller than wide.
    public static func columns(_ views: [CropInsets]) -> [[CropInsets]] {
        var strips: [[CropInsets]] = []
        for v in views where v != .zero {
            if let last = strips.last?.last, last.left == v.left, last.right == v.right {
                strips[strips.count - 1].append(v)
            } else {
                strips.append([v])
            }
        }
        return strips
    }

    /// The same page as one view per strip (all four panels), for a big
    /// screen. A whole-page view stays first.
    public static func wholeStrips(_ views: [CropInsets]) -> [CropInsets] {
        var result: [CropInsets] = []
        for v in views {
            if v != .zero, let last = result.last, last != .zero, last.left == v.left, last.right == v.right {
                result[result.count - 1] = CropInsets(top: min(last.top, v.top), left: v.left,
                                                      bottom: min(last.bottom, v.bottom), right: v.right)
            } else {
                result.append(v)
            }
        }
        return result
    }

    /// The corner map (John, 2026-12-20: show where on the page you are):
    /// one column per strip in reading order, two cells per pair, each
    /// true when `view` shows it. A whole-page view shows them all.
    public static func mapCells(pairs: [CropInsets], view: CropInsets) -> [[Bool]] {
        var columns: [(left: Double, right: Double, cells: [Bool])] = []
        for p in pairs where p != .zero {
            let shown = view == .zero
                || (view.left == p.left && view.right == p.right && view.top <= p.top && view.bottom <= p.bottom)
            if let i = columns.firstIndex(where: { $0.left == p.left && $0.right == p.right }) {
                columns[i].cells += [shown, shown]
            } else {
                columns.append((p.left, p.right, [shown, shown]))
            }
        }
        return columns.map(\.cells)
    }

    /// The view a pan or pinch that just ended settles on: the nearest,
    /// when the screen shows about it (center within 30% of the screen,
    /// zoom within a third of its own). Nil leaves the view where it is.
    public static func snapIndex(_ viewport: PagedViewport, regions: [ZoomRegion],
                                 canvas: Extent, screen: Extent) -> Int? {
        guard let i = HalfPageZoom.nearestIndex(to: viewport, regions: regions, canvas: canvas, screen: screen)
        else { return nil }
        let target = HalfPageZoom.viewport(for: regions[i], canvas: canvas, screen: screen, range: zoomRange)
        let o = viewport.offset(canvas: canvas, screen: screen)
        let dx = regions[i].midX * viewport.zoom - o.x - screen.width / 2
        let dy = regions[i].midY * viewport.zoom - o.y - screen.height / 2
        let ratio = viewport.zoom / target.zoom
        guard abs(dx) < screen.width * 0.3, abs(dy) < screen.height * 0.3,
              ratio > 0.75, ratio < 1.33 else { return nil }
        return i
    }
}
