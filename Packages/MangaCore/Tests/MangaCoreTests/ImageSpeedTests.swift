import XCTest
import CoreGraphics
import ImageIO
@testable import MangaCore

/// A grayscale picture (most manga scans) encoded as `type` (JPEG or PNG).
/// Code-drawn stripes, never real pages.
func makeGrayImage(width: Int, height: Int, type: String = "public.jpeg") -> Data {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(gray: 0, alpha: 1)
    for y in stride(from: 0, to: height, by: 40) {
        ctx.fill(CGRect(x: 0, y: y, width: width, height: 12))
    }
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data as CFMutableData, type as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    CGImageDestinationFinalize(dest)
    return data as Data
}

final class DisplayReadyTests: XCTestCase {
    func testGrayscalePageDecodesDisplayReady() throws {
        let data = makeGrayImage(width: 600, height: 900)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let raw = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertFalse(DisplayReady.isReady(raw), "a gray JPEG decodes to a format Core Animation converts")

        let loaded = try ImageDecoder.decode(data, targetSize: CGSize(width: 300, height: 450), scaling: .fit)
        XCTAssertTrue(DisplayReady.isReady(loaded.cgImage))
        XCTAssertEqual(loaded.cgImage.alphaInfo, .noneSkipFirst, "an opaque scan stays opaque")
        XCTAssertEqual(loaded.decodedSize, PageSize(width: 300, height: 450))
        XCTAssertEqual(loaded.pixelSize, PageSize(width: 600, height: 900))
    }

    func testColorPNGWithAlphaKeepsAlpha() throws {
        let loaded = try ImageDecoder.decode(makePNG(width: 120, height: 80), targetSize: nil, scaling: .fit)
        XCTAssertTrue(DisplayReady.isReady(loaded.cgImage))
        XCTAssertEqual(loaded.cgImage.alphaInfo, .premultipliedFirst)
    }

    func testReadyImageIsNotRedrawn() throws {
        let ctx = try XCTUnwrap(DisplayReady.context(width: 10, height: 10, opaque: true))
        let image = try XCTUnwrap(ctx.makeImage())
        XCTAssertTrue(DisplayReady.make(image) === image)
    }

    func testRedrawKeepsThePicture() throws {
        let data = makeGrayImage(width: 80, height: 80, type: "public.png")
        let loaded = try ImageDecoder.decode(data, targetSize: nil, scaling: .fit)
        // Row 5 is inside the first black stripe (top 12 rows), row 30 is white.
        let pixels = try XCTUnwrap(loaded.cgImage.dataProvider?.data as Data?)
        let row = loaded.cgImage.bytesPerRow
        func blue(x: Int, y: Int) -> UInt8 { pixels[y * row + x * 4] }
        // CGImage rows run top to bottom; CoreGraphics drew the stripes from the bottom.
        let h = loaded.cgImage.height
        XCTAssertLessThan(blue(x: 40, y: h - 1 - 5), 20)
        XCTAssertGreaterThan(blue(x: 40, y: h - 1 - 30), 235)
    }
}

final class MemoryImageCacheTests: XCTestCase {
    private func image(_ side: Int = 4) -> LoadedImage {
        let ctx = DisplayReady.context(width: side, height: side, opaque: true)!
        return LoadedImage(cgImage: ctx.makeImage()!, pixelSize: PageSize(width: Double(side), height: Double(side)))
    }

    func testDropsLeastRecentlyUsedFirst() {
        let cache = MemoryImageCache(costLimit: 300, watchesMemoryPressure: false)
        cache.set(image(), forKey: "a", cost: 100)
        cache.set(image(), forKey: "b", cost: 100)
        cache.set(image(), forKey: "c", cost: 100)
        XCTAssertNotNil(cache.image(forKey: "a"), "touch a, so b is now the oldest")
        cache.set(image(), forKey: "d", cost: 100)
        XCTAssertNil(cache.image(forKey: "b"))
        XCTAssertNotNil(cache.image(forKey: "a"))
        XCTAssertNotNil(cache.image(forKey: "c"))
        XCTAssertNotNil(cache.image(forKey: "d"))
        XCTAssertEqual(cache.totalCost, 300)
    }

    func testBigEntryPushesOutSeveralAndTooBigIsNotKept() {
        let cache = MemoryImageCache(costLimit: 300, watchesMemoryPressure: false)
        for key in ["a", "b", "c"] { cache.set(image(), forKey: key, cost: 100) }
        cache.set(image(), forKey: "big", cost: 250)
        XCTAssertEqual(cache.count, 1)
        XCTAssertEqual(cache.totalCost, 250)
        cache.set(image(), forKey: "huge", cost: 301)
        XCTAssertNil(cache.image(forKey: "huge"))
        XCTAssertNotNil(cache.image(forKey: "big"))
    }

    func testReplacingAKeyCountsItOnce() {
        let cache = MemoryImageCache(costLimit: 300, watchesMemoryPressure: false)
        cache.set(image(), forKey: "a", cost: 100)
        cache.set(image(), forKey: "a", cost: 120)
        XCTAssertEqual(cache.totalCost, 120)
        cache.trim(to: 0)
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.totalCost, 0)
    }

    func testDropsEverySizeOfOnePicture() {
        let cache = MemoryImageCache(costLimit: 300, watchesMemoryPressure: false)
        for key in ["a|64x64", "a|128x128", "ab|64x64"] { cache.set(image(), forKey: key, cost: 100) }
        cache.removeAll(forKeysStarting: "a|")
        XCTAssertNotNil(cache.image(forKey: "ab|64x64"))
        XCTAssertEqual(cache.count, 1)
        XCTAssertEqual(cache.totalCost, 100)
    }
}

/// Timings for Xcode's test report (no baselines: they compare runs on the
/// same machine). The Mac queue prints them in the MangaCore log.
final class ImageDecodePerformanceTests: XCTestCase {
    func testDecodeGrayPageForTheScreen() throws {
        let data = makeGrayImage(width: 1600, height: 2400)
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            _ = try? ImageDecoder.decode(data, targetSize: CGSize(width: 1440, height: 2160), scaling: .fit)
        }
    }
}
