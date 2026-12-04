import Foundation

/// Which pixels of a picture are ink (dark). Row by row from the top-left.
public struct InkMap: Sendable {
    public let width: Int
    public let height: Int
    public var ink: [Bool]

    public init(width: Int, height: Int, ink: [Bool]) {
        precondition(ink.count == width * height)
        self.width = width; self.height = height; self.ink = ink
    }

    /// From 8-bit grey values (0 black, 255 white): ink below `threshold`.
    public init(width: Int, height: Int, gray: [UInt8], threshold: UInt8 = 140) {
        self.init(width: width, height: height, ink: gray.map { $0 < threshold })
    }

    /// Ink grown by one pixel, so a hairline gap in a drawn outline
    /// (anti-aliasing, a faint scan) doesn't let the inside leak out.
    public func thickened() -> InkMap {
        var out = ink
        for y in 0..<height {
            for x in 0..<width where ink[y * width + x] {
                if x > 0 { out[y * width + x - 1] = true }
                if x + 1 < width { out[y * width + x + 1] = true }
                if y > 0 { out[(y - 1) * width + x] = true }
                if y + 1 < height { out[(y + 1) * width + x] = true }
            }
        }
        return InkMap(width: width, height: height, ink: out)
    }
}

/// Finds the speech balloon each line of text sits in: the light region
/// around the line, closed in by the balloon's drawn outline (John,
/// 2026-12-03: text geometry alone split bubbles whose columns start at
/// different heights, and merged neighbours when loosened). Text outside a
/// closed outline (narration on art, an open balloon, a dark balloon) gets
/// none, and grouping falls back to the lines' positions.
public enum BalloonFinder {
    /// For each box (fractions of the picture, from the top-left), an id
    /// naming its balloon, or nil. Boxes in the same balloon get the same id.
    /// A region that reaches the picture's edge, or covers more than
    /// `maxAreaFraction` of it, isn't a balloon.
    public static func balloons(for boxes: [TextBox], in map: InkMap, maxAreaFraction: Double = 0.45) -> [Int?] {
        let w = map.width, h = map.height
        guard w > 2, h > 2 else { return boxes.map { _ in nil } }
        var label = [Int32](repeating: -1, count: w * h)
        var regions: [(area: Int, touchesEdge: Bool)] = []
        var queue: [Int] = []
        queue.reserveCapacity(4096)

        func fill(from start: Int) -> Int {
            let id = Int32(regions.count)
            var area = 0, edge = false
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            label[start] = id
            var head = 0
            while head < queue.count {
                let p = queue[head]; head += 1
                area += 1
                let x = p % w, y = p / w
                if x == 0 || y == 0 || x == w - 1 || y == h - 1 { edge = true }
                @inline(__always) func visit(_ q: Int) {
                    if label[q] < 0 && !map.ink[q] { label[q] = id; queue.append(q) }
                }
                if x > 0 { visit(p - 1) }
                if x < w - 1 { visit(p + 1) }
                if y > 0 { visit(p - w) }
                if y < h - 1 { visit(p + w) }
            }
            regions.append((area, edge))
            return Int(id)
        }

        return boxes.map { box in
            // Sample a ring just outside the line: the balloon's inside
            // surrounds the text, while loops inside glyphs (口) never reach it.
            let bx = box.x * Double(w), by = box.y * Double(h)
            let bw = box.width * Double(w), bh = box.height * Double(h)
            let pad = max(2, 0.3 * min(bw, bh))
            let x0 = Int((bx - pad).rounded()), x1 = Int((bx + bw + pad).rounded())
            let y0 = Int((by - pad).rounded()), y1 = Int((by + bh + pad).rounded())
            var votes: [Int: Int] = [:]
            func sample(_ x: Int, _ y: Int) {
                guard x >= 0, y >= 0, x < w, y < h else { return }
                let p = y * w + x
                guard !map.ink[p] else { return }
                let id = label[p] >= 0 ? Int(label[p]) : fill(from: p)
                votes[id, default: 0] += 1
            }
            let step = max(1, Int(pad / 2))
            for x in stride(from: x0, through: x1, by: step) { sample(x, y0); sample(x, y1) }
            for y in stride(from: y0, through: y1, by: step) { sample(x0, y); sample(x1, y) }
            guard let (id, _) = votes.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) })
            else { return nil }
            let region = regions[id]
            let lineArea = max(1, Int(bw * bh))
            guard !region.touchesEdge, Double(region.area) <= maxAreaFraction * Double(w * h),
                  region.area >= lineArea / 2 else { return nil }
            return id
        }
    }
}
