import Foundation
import CoreGraphics

/// Bitmaps in the format the GPU shows as is: 8 bits per channel, 32-bit
/// BGRA (alpha first, little endian), sRGB.
///
/// Core Animation converts anything else (grayscale scans, which most manga
/// are, CMYK, 16-bit PNGs, other color spaces) on the main thread the first
/// time the image is drawn. Doing that here, off the main thread while the
/// page is decoded, keeps a page turn or a poster appearing free of that
/// hitch. A grayscale page takes four times the memory this way; the memory
/// caches count real bytes, so they simply hold fewer of them.
public enum DisplayReady {
    static let byteOrder = CGBitmapInfo.byteOrder32Little.rawValue

    /// Whether Core Animation can show `image` without converting it.
    public static func isReady(_ image: CGImage) -> Bool {
        guard image.bitsPerComponent == 8, image.bitsPerPixel == 32,
              image.colorSpace?.name == CGColorSpace.sRGB else { return false }
        let order = image.bitmapInfo.intersection(.byteOrderMask)
        let alpha = image.alphaInfo
        return order == .byteOrder32Little && (alpha == .premultipliedFirst || alpha == .noneSkipFirst)
    }

    /// `image` itself when it's ready, otherwise a copy drawn into the
    /// display format at the same size. Images without alpha stay opaque.
    public static func make(_ image: CGImage) -> CGImage {
        if isReady(image) { return image }
        return redraw(image, width: image.width, height: image.height) ?? image
    }

    /// `image` drawn into a display-format bitmap of the given size.
    public static func redraw(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let context = context(width: width, height: height, opaque: !hasAlpha(image)) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// An empty display-format bitmap to draw into (PDF pages).
    public static func context(width: Int, height: Int, opaque: Bool) -> CGContext? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let alpha = opaque ? CGImageAlphaInfo.noneSkipFirst : CGImageAlphaInfo.premultipliedFirst
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: space, bitmapInfo: alpha.rawValue | byteOrder)
    }

    static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: return true
        }
    }
}
