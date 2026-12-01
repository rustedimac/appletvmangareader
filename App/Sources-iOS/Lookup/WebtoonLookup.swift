import CoreGraphics
import SwiftUI
import MangaCore

/// Look Up in the vertical reader (docs/LOOKUP.md). The strip is UIKit and
/// keeps each page as column-width tiles (`WebtoonPageImage`), so the scan
/// draws one scan tile at a time from them instead of one huge bitmap.
enum WebtoonLookup {
    /// The decoded page's size in pixels: the tiles stacked.
    static func pixelSize(of image: WebtoonPageImage) -> (width: Int, height: Int)? {
        if image.tiles.count == 1, let tile = image.tiles.first { return (tile.width, tile.height) }
        guard image.plan.decodeWidth > 0, image.plan.decodeHeight > 0 else { return nil }
        return (image.plan.decodeWidth, image.plan.decodeHeight)
    }

    /// The part of the page in `rect` (pixels, top-left origin), drawn from the tiles.
    static func render(_ image: WebtoonPageImage, rect: CGRect) -> CGImage? {
        if image.tiles.count == 1, let tile = image.tiles.first {
            return rect == CGRect(x: 0, y: 0, width: tile.width, height: tile.height) ? tile : tile.cropping(to: rect)
        }
        let width = Int(rect.width.rounded(.up)), height = Int(rect.height.rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (tile, part) in zip(image.tiles, image.plan.tiles) {
            let top = CGFloat(part.sourceY), bottom = top + CGFloat(part.sourceHeight)
            guard bottom > rect.minY, top < rect.maxY else { continue }
            // Core Graphics puts the origin at the bottom-left.
            let y = CGFloat(height) - (top - rect.minY) - CGFloat(part.sourceHeight)
            context.draw(tile, in: CGRect(x: -rect.minX, y: y, width: CGFloat(image.plan.decodeWidth), height: CGFloat(part.sourceHeight)))
        }
        return context.makeImage()
    }
}

/// Hosted over one vertical-reader page (`WebtoonPageView`): scans the page
/// while Look Up is on and draws its bubbles' outlines, the held bubble and
/// the selected word. It takes no touches; a hold finds the bubble through
/// `WebtoonStripController.lookupHit(atWindowPoint:)`.
struct WebtoonLookupLayer: View {
    let session: ReaderSession?
    let page: String
    let image: WebtoonPageImage?

    var body: some View {
        GeometryReader { geo in
            if let session, isActive(session) {
                // The overlay draws nothing until the text is in, so the scan
                // hangs on a view that is always there.
                Color.clear
                    .overlay(alignment: .topLeading) { LookupPageOverlay(lookup: session.lookup, page: page, size: geo.size, reportsPlacement: false) }
                    .task(id: ScanKey(page: page, loaded: image != nil)) {
                        if let image { await session.lookup.recognize(page: page, strip: image) }
                    }
            }
        }
        .allowsHitTesting(false)
    }

    private func isActive(_ session: ReaderSession) -> Bool {
        !session.isTutorial && !page.isEmpty && session.settings.lookUp
    }

    private struct ScanKey: Hashable {
        var page: String
        var loaded: Bool
    }
}
