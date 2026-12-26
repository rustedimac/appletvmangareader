import Foundation

/// The geometry of Look Up's Share Panel (docs/LOOKUP.md, "Share Panel"):
/// which part of the page the crop screen shows, the first crop it offers
/// around the held bubble, and how the crop follows a dragged corner.
///
/// Everything is in page fractions (`TextBox`, 0…1 from the page's
/// top-left), like the bubble boxes Look Up reads; the page's size in
/// pixels turns widths into heights where a shape has to stay square.
/// Version 1 is a padded box around the bubble with handles. It doesn't look
/// for the panel's drawn border.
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
    /// opposite corner stays put. Kept inside the window and never smaller
    /// than `minSide` of its width.
    public static func moving(_ crop: TextBox, corner: Corner, to x: Double, y: Double, region: TextBox,
                              pixelWidth: Double, pixelHeight: Double) -> TextBox {
        let least = minSide * region.width
        let leastY = pixelHeight > 0 ? least * pixelWidth / pixelHeight : least
        let px = min(max(x, region.x), region.maxX), py = min(max(y, region.y), region.maxY)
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
