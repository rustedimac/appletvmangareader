import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import os
import MangaCore

extension View {
    /// Brightness, contrast, color mode and page tone (tint) from the
    /// reader's picture controls. These are GPU view effects, so they
    /// apply instantly and work on the paged reader's images and the
    /// webtoon strip alike. iPhone and iPad leave the picture brightness
    /// out (`onThisDevice`). The tint comes last, so with Night (Invert)
    /// the white ink takes the warm or sepia tone.
    func pictureAdjustments(_ saved: PictureSettings) -> some View {
        let picture = saved.onThisDevice
        let tint = picture.tint.multiplier
        return self
            .brightness(picture.clampedBrightness)
            .contrast(picture.clampedContrast)
            .grayscale(picture.color == .normal && !picture.tint.desaturates ? 0 : 1)
            .modifier(InvertIf(on: picture.color == .inverted))
            // Always applied (white for Original), like the brightness and
            // grayscale above, so picking a tone never rebuilds the page
            // view (and loses its zoom or scroll position).
            .colorMultiply(Color(.sRGB, red: tint[0], green: tint[1], blue: tint[2]))
    }
}

extension View {
    /// Dim in Dark Mode: the page at 80% while the app is dark, as pictures
    /// in books are (`BookSettings.pictureBrightness`). Not while comparing
    /// with the original.
    func dimmedInDarkMode(_ session: ReaderSession) -> some View {
        modifier(DimInDark(on: session.settings.dimsInDarkMode && !session.comparesOriginal))
    }

    /// Ink follows Night (Invert) with the page, so it keeps the same
    /// contrast with the artwork (John, 2026-12-07); the other picture
    /// controls never recolor it. Saved ink and exports stay as drawn.
    func inkFollowsNight(_ saved: PictureSettings) -> some View {
        modifier(InvertIf(on: saved.onThisDevice.color == .inverted))
    }
}

extension PictureSettings {
    /// The picture settings that apply on this device. Apple TV: all of
    /// them. iPhone and iPad: all but brightness, which the screen's own
    /// brightness replaces there (`ReaderScreenBrightness`); the saved
    /// value stays for Apple TV.
    var onThisDevice: PictureSettings { Platform.isTV ? self : withoutBrightness }
}

private struct DimInDark: ViewModifier {
    @Environment(\.appIsDark) private var appIsDark
    let on: Bool

    func body(content: Content) -> some View {
        // Always applied, like the tint, so the switch never rebuilds the page.
        content.colorMultiply(Color(white: on && appIsDark ? 0.8 : 1))
    }
}

private struct InvertIf: ViewModifier {
    let on: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if on { content.colorInvert() } else { content }
    }
}

/// Re-renders page images for the picture controls that need real pixels:
/// old-scan clean-up (page tone and noise reduction), Lanczos upscaling
/// (for scans smaller than a 4K screen) and luminance sharpening. All on
/// the device: no network, no model downloads. Runs Core Image on the GPU (Metal) off the main thread and
/// caches results, so turning back to a page doesn't redo the work.
final class PictureProcessor: @unchecked Sendable {
    static let shared = PictureProcessor()

    private let context = CIContext(options: [.cacheIntermediates: false])
    private let cache = NSCache<NSString, CGImageBox>()

    private final class CGImageBox {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    init() {
        cache.countLimit = 12
    }

    struct Request: Hashable {
        var url: URL
        /// The picture it's made from: loaded again larger, it's another one.
        var decoded: PageSize
        var targetPixels: PageSize
        var tone: PictureTone = .original
        var denoise: PictureDenoise = .off
        var sharpen: PictureSharpen
        var upscale: Bool

        var key: NSString {
            "\(url.absoluteString)|\(Int(decoded.width))|\(Int(targetPixels.width))x\(Int(targetPixels.height))|\(tone.rawValue)|\(denoise.rawValue)|\(sharpen.rawValue)|\(upscale)" as NSString
        }
    }

    /// The request for a page, or nil when the settings leave it alone.
    static func request(for url: URL, image: CGImage, picture: PictureSettings, framePixels: CGSize) -> Request? {
        guard picture.needsProcessing, framePixels.width >= 1, framePixels.height >= 1 else { return nil }
        let decoded = PageSize(width: Double(image.width), height: Double(image.height))
        let frame = PageSize(width: framePixels.width.rounded(), height: framePixels.height.rounded())
        let upscale = picture.shouldUpscale(decoded: decoded, toFill: frame)
        guard upscale || picture.sharpen != .off || picture.tone != .original || picture.denoise != .off else {
            return nil
        }
        return Request(url: url, decoded: decoded, targetPixels: upscale ? frame : decoded, tone: picture.tone,
                       denoise: picture.denoise, sharpen: picture.sharpen, upscale: upscale)
    }

    func cached(_ request: Request) -> CGImage? {
        cache.object(forKey: request.key)?.image
    }

    func process(_ image: CGImage, _ request: Request) async -> CGImage? {
        if let hit = cached(request) { return hit }
        let result = await Task.detached(priority: .userInitiated) { [context] () -> CGImage? in
            // One interval per page in Instruments (docs/MEASURING.md).
            let signposter = Signposts.signposter
            let interval = signposter.beginInterval("Picture clean-up", id: signposter.makeSignpostID())
            defer { signposter.endInterval("Picture clean-up", interval) }
            var output = CIImage(cgImage: image)
            if request.tone != .original {
                let levels = Self.toneLevels(image, request.tone)
                if !levels.isIdentity { output = Self.applyLevels(levels, to: output) }
            }
            if request.denoise != .off {
                // Before upscaling: JPEG blocks and grain are smallest at
                // the scan's own size.
                let noise = CIFilter.noiseReduction()
                noise.inputImage = output
                noise.noiseLevel = Float(request.denoise.noiseLevel)
                noise.sharpness = 0
                if let smoothed = noise.outputImage { output = smoothed.cropped(to: output.extent) }
            }
            guard !Task.isCancelled else { return nil }
            if request.upscale {
                let scale = request.targetPixels.height / Double(image.height)
                let aspect = (request.targetPixels.width / Double(image.width)) / scale
                let lanczos = CIFilter.lanczosScaleTransform()
                lanczos.inputImage = output
                lanczos.scale = Float(scale)
                lanczos.aspectRatio = Float(aspect)
                if let scaled = lanczos.outputImage { output = scaled }
            }
            if request.sharpen != .off {
                let sharpen = CIFilter.sharpenLuminance()
                sharpen.inputImage = output
                sharpen.sharpness = Float(request.sharpen.amount)
                sharpen.radius = 1.5
                if let sharpened = sharpen.outputImage { output = sharpened }
            }
            let extent = output.extent.integral.intersection(
                CGRect(x: 0, y: 0, width: request.targetPixels.width, height: request.targetPixels.height))
            guard !Task.isCancelled, !extent.isEmpty else { return nil }
            return context.createCGImage(output, from: extent)
        }.value
        if let result { cache.setObject(CGImageBox(result), forKey: request.key) }
        return result
    }

    // MARK: Page tone

    /// The longest side of the copy the paper and ink are measured on.
    private static let analysisSide = 160.0

    /// Paper and ink levels for one page, measured on a small copy of its
    /// middle 80 %, so black or white scan borders don't count as ink or
    /// paper.
    static func toneLevels(_ image: CGImage, _ tone: PictureTone) -> ToneLevels {
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let inner = full.insetBy(dx: full.width * 0.1, dy: full.height * 0.1).integral
        guard let region = image.cropping(to: inner), region.width > 0, region.height > 0 else { return .identity }
        let fit = min(1, analysisSide / Double(max(region.width, region.height)))
        let width = max(1, Int((Double(region.width) * fit).rounded()))
        let height = max(1, Int((Double(region.height) * fit).rounded()))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(region, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return .identity }
        return PageToneAnalysis.levels(for: tone, rgba: pixels, width: width, height: height)
    }

    /// Applies `levels` with a color cube built from `ToneLevels.apply`
    /// (MangaCore, unit tested). The cube works in sRGB-encoded values,
    /// where the levels were measured; Core Image converts to and from its
    /// linear working space around it.
    static func applyLevels(_ levels: ToneLevels, to image: CIImage) -> CIImage {
        let n = 32
        let cube = levels.cube(dimension: n)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return image }
        let filter = CIFilter.colorCubeWithColorSpace()
        filter.inputImage = image
        filter.cubeDimension = Float(n)
        filter.cubeData = cube.withUnsafeBufferPointer { Data(buffer: $0) }
        filter.colorSpace = space
        return filter.outputImage?.cropped(to: image.extent) ?? image
    }
}

/// Explanations shown with the page tone and old-scan clean-up choices,
/// in the reader options and Default Reader Settings alike.
enum PictureFootnotes {
    static let tint = "Warm is soft cream paper. Sepia is browner, like an old print."
    static let tone = "For old scans. Whiten Paper clears yellowed or gray paper. Restore Faded Scan also darkens faded ink."
    static let denoise = "Smooths scan grain and blocky JPEG patches."
    static let upscaling = Platform.isTV
        ? "Sharp (Lanczos) enlarges low-resolution scans to fill a 4K screen with crisper line art."
        : "Sharp (Lanczos) enlarges low-resolution scans to fill the screen with crisper line art."
    /// Both clean-up rows at once, under them in the iPhone and iPad options.
    static let cleanUp = "Scan Clean-Up is for yellowed, gray or faded scans. Noise Reduction smooths grain and blocky JPEG patches."
}
