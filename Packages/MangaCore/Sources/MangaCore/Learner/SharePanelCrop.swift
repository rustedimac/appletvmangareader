import Foundation

/// The geometry of Look Up's Share Panel (docs/LOOKUP.md, "Share Panel"):
/// which part of the page the crop screen shows, the first crop it offers
/// around the held bubble, and how the crop follows a dragged corner.
///
/// Everything is in page fractions (`TextBox`, 0…1 from the page's
/// top-left), like the bubble boxes Look Up reads; the page's size in
/// pixels turns widths into heights where a shape has to stay square.
/// The first crop is a padded box around the bubble, or the panel around it
/// where Vision found the panel's drawn border; dragged corners snap to
/// those borders.
public enum SharePanelCrop {
    public enum Corner: CaseIterable, Sendable { case topLeading, topTrailing, bottomLeading, bottomTrailing }

    /// A page taller than this many widths (a vertical-reader strip) shows
    /// only a window around the bubble on the crop screen.
    public static let tallPage = 2.0
    /// The window's height in page widths on such a page.
    public static let windowHeight = 1.5
    /// Space around the bubble in the first crop: this share of the
    /// bubble's shorter side, and at least `minPadding` of the page's width.
    /// (The longer side made a wide speech line's frame most of the page.)
    public static let padding = 0.5
    public static let minPadding = 0.08
    /// The first crop is at least this share of the window's width wide and tall.
    public static let minStart = 0.4
    /// A dragged crop never gets smaller than this share of the window's
    /// width on either side.
    public static let minSide = 0.12

    /// The part of the page the crop screen shows: the whole page, or on a
    /// tall strip a window `windowHeight` page widths tall around the
    /// bubble, kept on the page and always holding the whole bubble.
    public static func region(bubble: TextBox, pixelWidth: Double, pixelHeight: Double) -> TextBox {
        guard pixelWidth > 0, pixelHeight > 0, pixelHeight > tallPage * pixelWidth else {
            return TextBox(x: 0, y: 0, width: 1, height: 1)
        }
        let tall = min(1, max(windowHeight * pixelWidth / pixelHeight, bubble.height))
        let y = min(max(bubble.midY - tall / 2, 0), 1 - tall)
        return TextBox(x: 0, y: y, width: 1, height: tall)
    }

    /// The first crop: the bubble with room around it, at least `minStart`
    /// of the window wide and tall, kept inside the window.
    public static func initial(bubble: TextBox, region: TextBox, pixelWidth: Double, pixelHeight: Double) -> TextBox {
        guard pixelWidth > 0, pixelHeight > 0 else { return region }
        // In pixels, so the padding is the same across and down.
        let bw = bubble.width * pixelWidth, bh = bubble.height * pixelHeight
        let pad = max(padding * min(bw, bh), minPadding * pixelWidth)
        let least = minStart * region.width * pixelWidth
        let w = min(max(bw + 2 * pad, least), region.width * pixelWidth)
        let h = min(max(bh + 2 * pad, least), region.height * pixelHeight)
        let cx = bubble.midX * pixelWidth, cy = bubble.midY * pixelHeight
        return kept(TextBox(x: (cx - w / 2) / pixelWidth, y: (cy - h / 2) / pixelHeight,
                            width: w / pixelWidth, height: h / pixelHeight), in: region)
    }

    /// The crop with one corner dragged to a point (page fractions); the
    /// opposite corner stays put. A point within `snapDistance` of a border
    /// (`framed` panels) lands on it. Kept inside the window and never
    /// smaller than `minSide` of its width.
    public static func moving(_ crop: TextBox, corner: Corner, to x: Double, y: Double, region: TextBox,
                              pixelWidth: Double, pixelHeight: Double, borders: [TextBox] = []) -> TextBox {
        let least = minSide * region.width
        let toY = pixelHeight > 0 ? pixelWidth / pixelHeight : 1
        let leastY = least * toY
        let reach = snapDistance * region.width
        let sx = snapped(x, to: borders.flatMap { [$0.x, $0.maxX] }, within: reach)
        let sy = snapped(y, to: borders.flatMap { [$0.y, $0.maxY] }, within: reach * toY)
        let px = min(max(sx, region.x), region.maxX), py = min(max(sy, region.y), region.maxY)
        var x0 = crop.x, x1 = crop.maxX, y0 = crop.y, y1 = crop.maxY
        switch corner {
        case .topLeading, .bottomLeading: x0 = min(px, x1 - least)
        case .topTrailing, .bottomTrailing: x1 = max(px, x0 + least)
        }
        switch corner {
        case .topLeading, .topTrailing: y0 = min(py, y1 - leastY)
        case .bottomLeading, .bottomTrailing: y1 = max(py, y0 + leastY)
        }
        return kept(TextBox(x: x0, y: y0, width: x1 - x0, height: y1 - y0), in: region)
    }

    // MARK: Panel borders

    /// A rectangle Vision found counts as the bubble's panel when it holds
    /// at least this share of the bubble (bubbles often break the border)...
    public static let panelHoldsBubble = 0.8
    /// ...is at least this many times the bubble's area (Look Up's bubble is
    /// the text; its drawn balloon is often 2 to 3 times that, a panel more)...
    public static let panelOverBubble = 4.0
    /// ...and covers less than this share of the window (not the page's edge).
    public static let panelUnderWindow = 0.9
    /// Room outside a panel's border, as a share of the window's width, so
    /// the drawn line stays in the crop.
    public static let borderRoom = 0.01
    /// A dragged corner this close to a border (share of the window's width) lands on it.
    public static let snapDistance = 0.03

    /// The smallest of `rects` (page fractions) that is the bubble's panel,
    /// or nil. Vision finds both edges of a thick border line: of rectangles
    /// within `snapDistance` of it on every side, the outermost counts.
    public static func panel(around bubble: TextBox, among rects: [TextBox], region: TextBox) -> TextBox? {
        let panels = rects.filter { rect in
            (rect.intersection(bubble)?.area ?? 0) >= panelHoldsBubble * bubble.area
                && rect.area >= panelOverBubble * bubble.area
                && rect.area < panelUnderWindow * region.area
        }
        guard let inner = panels.min(by: { $0.area < $1.area }) else { return nil }
        let reach = snapDistance * region.width
        return panels.filter { rect in
            rect.x <= inner.x && rect.y <= inner.y && rect.maxX >= inner.maxX && rect.maxY >= inner.maxY
                && inner.x - rect.x <= reach && inner.y - rect.y <= reach
                && rect.maxX - inner.maxX <= reach && rect.maxY - inner.maxY <= reach
        }.max { $0.area < $1.area }
    }

    /// A panel with `borderRoom` around it, kept inside the window: the
    /// first crop when it holds the bubble's panel, and where corners snap.
    public static func framed(_ panel: TextBox, region: TextBox, pixelWidth: Double, pixelHeight: Double) -> TextBox {
        let dx = borderRoom * region.width
        let dy = pixelHeight > 0 ? dx * pixelWidth / pixelHeight : dx
        let x0 = max(panel.x - dx, region.x), y0 = max(panel.y - dy, region.y)
        let x1 = min(panel.maxX + dx, region.maxX), y1 = min(panel.maxY + dy, region.maxY)
        return TextBox(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// The nearest of `lines` within `reach` of `value`, else `value`.
    static func snapped(_ value: Double, to lines: [Double], within reach: Double) -> Double {
        guard let line = lines.min(by: { abs($0 - value) < abs($1 - value) }), abs(line - value) <= reach else { return value }
        return line
    }

    /// The crop slid by an offset (page fractions), its size unchanged,
    /// stopping at the window's edges.
    public static func moved(_ crop: TextBox, dx: Double, dy: Double, region: TextBox) -> TextBox {
        kept(TextBox(x: crop.x + dx, y: crop.y + dy, width: crop.width, height: crop.height), in: region)
    }

    /// A box slid inside the window, and cut to it where it's bigger.
    static func kept(_ box: TextBox, in region: TextBox) -> TextBox {
        let w = min(box.width, region.width), h = min(box.height, region.height)
        let x = min(max(box.x, region.x), region.maxX - w)
        let y = min(max(box.y, region.y), region.maxY - h)
        return TextBox(x: x, y: y, width: w, height: h)
    }

    /// A box as whole pixels of the page picture, inside it.
    public static func pixels(_ box: TextBox, pixelWidth: Int, pixelHeight: Int)
        -> (x: Int, y: Int, width: Int, height: Int) {
        let w = Double(pixelWidth), h = Double(pixelHeight)
        let x0 = max(0, min(pixelWidth, Int((box.x * w).rounded(.down))))
        let y0 = max(0, min(pixelHeight, Int((box.y * h).rounded(.down))))
        let x1 = max(x0, min(pixelWidth, Int((box.maxX * w).rounded(.up))))
        let y1 = max(y0, min(pixelHeight, Int((box.maxY * h).rounded(.up))))
        return (x0, y0, x1 - x0, y1 - y0)
    }
}

/// Vertical-reader pages joined top to bottom (docs/LOOKUP.md, "Share
/// Panel"), so a crop can cross the seam between two images of a strip.
/// Every page is scaled to the widest one's width, as the strip shows them.
public struct SharePanelStack: Sendable {
    /// The joined picture's size in pixels.
    public let width: Int
    public let height: Int
    /// Each page's top and height in the joined picture, in pixels.
    public let parts: [(top: Double, height: Double)]

    public init(sizes: [(width: Int, height: Int)]) {
        let w = sizes.map(\.width).max() ?? 0
        var top = 0.0
        var parts: [(top: Double, height: Double)] = []
        for size in sizes {
            let h = size.width > 0 ? Double(size.height) * Double(w) / Double(size.width) : 0
            parts.append((top, h))
            top += h
        }
        width = w
        height = Int(top.rounded())
        self.parts = parts
    }

    /// A box on page `index` (its own fractions) in the joined picture's fractions.
    public func box(_ box: TextBox, onPage index: Int) -> TextBox {
        guard parts.indices.contains(index), height > 0 else { return box }
        let part = parts[index], h = Double(height)
        return TextBox(x: box.x, y: (part.top + box.y * part.height) / h, width: box.width, height: box.height * part.height / h)
    }
}
