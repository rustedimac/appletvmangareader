import CoreGraphics
import SwiftUI
import MangaCore

/// Look Up in the vertical reader (docs/LOOKUP.md). The strip is UIKit and
/// keeps each page as column-width tiles (`WebtoonPageImage`), so a read
/// draws just the part it needs from them instead of one huge bitmap.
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

/// Hosted over one vertical-reader page (`WebtoonPageView`): unless Hold
/// Text to Look Up is off, keeps the page's picture for a hold (nothing is
/// read until a finger holds the page) and draws the held bubble and the
/// selected word. It takes no touches; a hold finds the page through
/// `WebtoonStripController.lookupSpot(atWindowPoint:)`.
struct WebtoonLookupLayer: View {
    let session: ReaderSession?
    let page: String
    let image: WebtoonPageImage?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        GeometryReader { geo in
            if let session, isActive(session) {
                Color.clear
                    .overlay(alignment: .topLeading) { LookupPageOverlay(lookup: session.lookup, page: page, size: geo.size, reportsPlacement: false) }
                    .task(id: ScanKey(page: page, loaded: image != nil, voiceOver: voiceOver, lookUp: session.settings.lookUp)) {
                        guard let image, session.settings.lookUp else { return }
                        session.lookup.register(page: page, source: .strip(image))
                        if voiceOver { await session.lookup.recognizeForVoiceOver(page: page) }
                    }
            }
        }
        .allowsHitTesting(false)
    }

    private func isActive(_ session: ReaderSession) -> Bool {
        // A PDF's pages show their highlights with Look Up off too.
        !session.isTutorial && !page.isEmpty && (session.settings.lookUp || session.chapter.format == .pdf)
    }

    private struct ScanKey: Hashable {
        var page: String
        var loaded: Bool
        var voiceOver: Bool
        var lookUp: Bool
    }
}
