import CoreGraphics
import Foundation
import os
import UIKit
import Vision
import MangaCore

/// Reads the Japanese or Korean text on a page with the system's on-device text
/// recognition (docs/LOOKUP.md). Results are cached per page, so a page is
/// never scanned twice; a scan stops when nobody is waiting for it any more.
actor PageTextRecognizer {
    private let cache: PageTextCache
    private var running: [String: (task: Task<PageText, Error>, waiters: Int)] = [:]

    init(cache: PageTextCache) {
        self.cache = cache
    }

    /// The page's text: from the cache, or by scanning `image` off the main thread.
    /// `identity` names the page (its image address); it is hashed for the cache.
    func text(for image: CGImage, identity: String, language: LookUpPageLanguage = .automatic) async throws -> PageText {
        try await text(identity: identity, pixelWidth: image.width, pixelHeight: image.height, language: language) { rect in
            rect == CGRect(x: 0, y: 0, width: image.width, height: image.height) ? image : image.cropping(to: rect)
        }
    }

    /// The page's text, for a page that isn't one image: `render` draws the
    /// part of the page in a rectangle (pixels, top-left origin) when the
    /// scan needs it. The vertical reader keeps long strips as tiles
    /// (`WebtoonPageImage`) and draws one scan tile at a time from them.
    func text(identity: String, pixelWidth: Int, pixelHeight: Int, language: LookUpPageLanguage = .automatic,
              render: @escaping @Sendable (CGRect) -> CGImage?) async throws -> PageText {
        // A page read in a chosen language is kept apart from the automatic read.
        let key = PageTextCache.key(forPageIdentity: language == .automatic ? identity : "\(identity)|\(language.rawValue)")
        if let hit = cache.text(for: key) { return hit }
        if running[key] == nil {
            let cache = cache
            let task = Task.detached(priority: .userInitiated) { () throws -> PageText in
                let text = try await Self.recognize(pixelWidth: pixelWidth, pixelHeight: pixelHeight, language: language, render: render)
                cache.store(text, for: key)
                return text
            }
            running[key] = (task, 0)
        }
        running[key]!.waiters += 1
        let task = running[key]!.task
        return try await withTaskCancellationHandler {
            defer { finished(key) }
            return try await task.value
        } onCancel: {
            Task { await self.abandon(key) }
        }
    }

    private func finished(_ key: String) {
        guard var entry = running[key] else { return }
        entry.waiters -= 1
        if entry.waiters <= 0 { running[key] = nil } else { running[key] = entry }
    }

    /// The page went away: stop the scan when no other view waits for it.
    private func abandon(_ key: String) {
        guard let entry = running[key], entry.waiters <= 1 else { return }
        entry.task.cancel()
        running[key] = nil
    }

    /// What a hold read, in two steps: `text` from the first read, ready
    /// at once, and `refine` for the second read with the furigana painted
    /// out (`cleanLines`), nil when the first read found no furigana.
    /// Look Up opens on the first and switches to the second when it lands,
    /// so a hold waits for one read, not two (John, 2026-12-05).
    struct HeldRead: Sendable {
        var text: PageText
        var refine: (@Sendable () async throws -> PageText)?
    }

    /// The text in one part of a page (`rect`, pixels from the top-left),
    /// for a hold on it: read now, never cached, in page fractions. Look Up
    /// reads only where a finger holds (John, 2026-12-02: "tap and hold
    /// should analyze the area tapped", like text selection in Photos).
    nonisolated func text(in rect: CGRect, pixelWidth width: Int, pixelHeight height: Int,
                          language: LookUpPageLanguage = .automatic,
                          render: @Sendable (CGRect) -> CGImage?) async throws -> PageText {
        let read = try await heldText(in: rect, pixelWidth: width, pixelHeight: height, language: language, render: render)
        guard let refine = read.refine else { return read.text }
        return try await refine()
    }

    /// `text(in:)` in its two steps (`HeldRead`). The first read's text
    /// lines leave out the furigana it found (`separatingRuby`). Korean
    /// text has no furigana: it is read once (`firstLines`).
    nonisolated func heldText(in rect: CGRect, pixelWidth width: Int, pixelHeight height: Int,
                              language: LookUpPageLanguage = .automatic,
                              render: @Sendable (CGRect) -> CGImage?) async throws -> HeldRead {
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        let rect = rect.integral.intersection(whole)
        guard width > 0, height > 0, !rect.isEmpty, let piece = render(rect) else { return HeldRead(text: PageText(bubbles: [])) }
        let pieceBox = TextBox(x: Double(rect.minX) / Double(width), y: Double(rect.minY) / Double(height),
                               width: Double(rect.width) / Double(width), height: Double(rect.height) / Double(height))
        let aspect = Double(width) / Double(height)
        let onPage: @Sendable ([PageTextLine]) -> PageText = { read in
            let lines = Self.inBalloons(read, of: piece).map { PageTextTiling.onPage($0, tile: pieceBox) }
            return PageText(bubbles: PageTextGrouping.bubbles(from: lines, aspect: aspect))
        }
        let image = Self.enlarged(piece)
        let (first, korean) = try await Self.firstLines(in: image, language: language)
        try Task.checkCancellation()
        if korean { return HeldRead(text: onPage(first)) }
        let split = PageTextGrouping.separatingRuby(first, aspect: Double(image.width) / Double(image.height))
        guard !split.ruby.isEmpty,
              let masked = Self.whitened(image, boxes: split.ruby.map(\.box), keeping: split.text.map(\.box)) else {
            return HeldRead(text: onPage(first))
        }
        // The furigana goes along, marked, in both steps: its reading mends
        // misread kanji (`cleanLines`, 卑猥 read as 卑潤).
        let furigana = split.ruby.map { line -> PageTextLine in
            var line = line
            line.isFurigana = true
            return line
        }
        return HeldRead(text: onPage(split.text + furigana)) {
            let clean = try await Self.lines(in: masked)
            try Task.checkCancellation()
            return onPage(clean + furigana)
        }
    }

    /// Reads a few printed words once, off the main thread, so the system
    /// loads its Japanese text recognition before the first hold instead
    /// of during it (a reader page calls it when Look Up is on).
    nonisolated static func warmUp() {
        guard warming.withLock({ started in defer { started = true }; return !started }) else { return }
        Task.detached(priority: .utility) {
            let start = ContinuousClock.now
            guard let image = Self.sampleWords() else { return }
            _ = try? await Self.lines(in: image)
            let ms = Int(start.duration(to: .now) / .milliseconds(1))
            Self.warmLog.debug("warm-up read took \(ms) ms")
        }
    }

    private static let warming = OSAllocatedUnfairLock(initialState: false)
    private static let warmLog = Logger(subsystem: "com.rustedimac.MangaReader", category: "LookUp")

    /// 日本語 drawn black on white, the size of a short speech line.
    private static func sampleWords() -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 240, height: 80)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ("日本語" as NSString).draw(at: CGPoint(x: 20, y: 14), withAttributes: [
                .font: UIFont.systemFont(ofSize: 44, weight: .bold), .foregroundColor: UIColor.black, // font-ok: a test image for text recognition, never shown
            ])
        }
        return image.cgImage
    }

    /// The largest side a held area is enlarged to.
    static let enlargedMaxSide = 2048

    /// The held area drawn at twice its size (smoothly), up to
    /// `enlargedMaxSide`. Raw manga pages are often narrower than the
    /// screen, so a column of text is ~28 px wide with its furigana pressed
    /// against it; read at that size the recognizer dropped whole columns
    /// and misread kanji (変えられる lost; 見た目 as 見た助). Over 122 bubbles
    /// from 9 series this cut the character error rate from 4.9% to 4.2%
    /// and fixed John's lost column (2026-12-03, docs/LOOKUP.md).
    static func enlarged(_ image: CGImage) -> CGImage {
        let scale = min(2, Double(enlargedMaxSide) / Double(max(image.width, image.height)))
        guard scale > 1.05 else { return image }
        let width = Int((Double(image.width) * scale).rounded()), height = Int((Double(image.height) * scale).rounded())
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    // MARK: Recognition

    /// Scans a page. A long strip is cut into tiles first (`PageTextTiling`).
    static func recognize(pixelWidth width: Int, pixelHeight height: Int, language: LookUpPageLanguage = .automatic,
                          render: (CGRect) -> CGImage?) async throws -> PageText {
        guard width > 0, height > 0 else { return PageText(bubbles: []) }
        let tiles = PageTextTiling.tiles(pixelWidth: width, pixelHeight: height)
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        var perTile: [[PageTextLine]] = []
        for (index, tile) in tiles.enumerated() {
            try Task.checkCancellation()
            let rect = tiles.count == 1 ? whole
                : CGRect(x: 0, y: (tile.y * Double(height)).rounded(.down),
                         width: Double(width), height: (tile.height * Double(height)).rounded(.up)).intersection(whole)
            guard let piece = render(rect) else { continue }
            let pieceBox = TextBox(x: 0, y: Double(rect.minY) / Double(height), width: 1,
                                   height: Double(rect.height) / Double(height))
            // Balloon ids are per tile: keep each tile's apart.
            let lines = inBalloons(try await cleanLines(in: piece, language: language), of: piece, idBase: index * 1_000_000)
            perTile.append(tiles.count == 1 ? lines : lines.map { PageTextTiling.onPage($0, tile: pieceBox) })
        }
        let lines = tiles.count == 1 ? (perTile.first ?? []) : PageTextTiling.merged(perTile)
        let aspect = Double(width) / Double(height)
        return PageText(bubbles: PageTextGrouping.bubbles(from: lines, aspect: aspect))
    }

    /// The lines with the drawn balloon each sits in (`BalloonFinder`), so
    /// a bubble whose columns start at different heights reads whole and
    /// neighbouring bubbles stay apart. `image` is the picture the lines'
    /// boxes are fractions of.
    static func inBalloons(_ lines: [PageTextLine], of image: CGImage, idBase: Int = 0) -> [PageTextLine] {
        guard !lines.isEmpty, let map = inkMap(image) else { return lines }
        let ids = BalloonFinder.balloons(for: lines.map(\.box), in: map.thickened())
        return zip(lines, ids).map { line, id in
            var line = line
            line.balloon = id.map { $0 + idBase }
            return line
        }
    }

    /// The picture in grey, at most 1000 px on its longest side, as ink and paper.
    static func inkMap(_ image: CGImage) -> InkMap? {
        let scale = min(1, 1000 / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        var gray = [UInt8](repeating: 255, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? InkMap(width: width, height: height, gray: gray) : nil
    }

    /// The text lines in an image, read without its furigana: when the first
    /// read finds furigana (`PageTextGrouping.separatingRuby`), those spots
    /// are painted white and the image is read again, because furigana
    /// pressed against a column also garbles the column's own reading
    /// (行方不明 read as 彼方不眠).
    private static func cleanLines(in image: CGImage, language: LookUpPageLanguage) async throws -> [PageTextLine] {
        let (first, korean) = try await firstLines(in: image, language: language)
        if korean { return first }
        let aspect = Double(image.width) / Double(image.height)
        let split = PageTextGrouping.separatingRuby(first, aspect: aspect)
        guard !split.ruby.isEmpty,
              let masked = whitened(image, boxes: split.ruby.map(\.box), keeping: split.text.map(\.box)) else { return first }
        try Task.checkCancellation()
        // The furigana goes along, marked, for its reading: the page's own
        // reading checks and mends the text (卑猥 read as 卑潤, John 2026-12-04).
        let furigana = split.ruby.map { line -> PageTextLine in
            var line = line
            line.isFurigana = true
            return line
        }
        return try await lines(in: masked) + furigana
    }

    /// A copy of the image with white over each box (page fractions from the
    /// top-left), grown a little so no stroke of the furigana is left, but
    /// never over the text lines in `keeping` (painting into a column's
    /// strokes made new misreads, 漫画家 as 酒画家).
    private static func whitened(_ image: CGImage, boxes: [TextBox], keeping: [TextBox]) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        context.draw(image, in: full)
        let w = Double(width), h = Double(height)
        // Core Graphics counts y from the bottom.
        func rect(_ box: TextBox, pad: Double) -> CGRect {
            CGRect(x: box.x * w - pad, y: (1 - box.maxY) * h - pad,
                   width: box.width * w + 2 * pad, height: box.height * h + 2 * pad).intersection(full)
        }
        // Paint everywhere but the text lines: the whole image plus each
        // kept box, clipped even-odd, leaves the kept boxes out.
        context.addRect(full)
        for box in keeping { context.addRect(rect(box, pad: 0)) }
        context.clip(using: .evenOdd)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        for box in boxes {
            context.fill(rect(box, pad: min(box.width * w, box.height * h) * 0.15))
        }
        return context.makeImage()
    }

    /// The first read of an image in the page's language, and whether it
    /// is Korean (John, 2026-12-22: Automatic, with a series setting to
    /// choose). Automatic reads Japanese first and stops there when that
    /// read is mostly kana and sure of itself; otherwise it reads Korean too
    /// and keeps whichever read has more of its own script, weighted by
    /// confidence, Japanese winning ties (`LookUpPageLanguage.prefersKorean`).
    /// Japanese recognition often reads Hangul as nothing at all, so an empty
    /// Japanese read still gets a Korean one.
    static func firstLines(in image: CGImage, language: LookUpPageLanguage) async throws -> (lines: [PageTextLine], korean: Bool) {
        if language == .korean { return (try await lines(in: image, language: "ko-KR"), true) }
        let japanese = try await lines(in: image)
        guard language == .automatic, !LookUpPageLanguage.japaneseIsSure(japanese) else { return (japanese, false) }
        try Task.checkCancellation()
        let korean = try await lines(in: image, language: "ko-KR")
        return LookUpPageLanguage.prefersKorean(japanese: japanese, korean: korean) ? (korean, true) : (japanese, false)
    }

    private static func lines(in image: CGImage, language: String = "ja-JP") async throws -> [PageTextLine] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate          // the fast level has no Japanese or Korean
        request.recognitionLanguages = [Locale.Language(identifier: language)]
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: image)
        var lines: [PageTextLine] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first, !candidate.string.isEmpty else { continue }
            let box = Self.box([observation.topLeft, observation.topRight, observation.bottomRight, observation.bottomLeft])
            var characters: [TextBox?] = []
            var index = candidate.string.startIndex
            while index < candidate.string.endIndex {
                let next = candidate.string.index(after: index)
                if let r = candidate.boundingBox(for: index..<next) {
                    characters.append(Self.box([r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]))
                } else {
                    characters.append(nil)
                }
                index = next
            }
            // Vertical when the line is taller than wide, in pixels.
            let vertical = box.height * Double(image.height) > box.width * Double(image.width) * 1.2
            lines.append(PageTextLine(text: candidate.string, box: box, characterBoxes: characters,
                                      isVertical: vertical, confidence: Double(candidate.confidence)))
        }
        return lines
    }

    /// Vision's points have their origin at the bottom-left; page fractions start at the top-left.
    static func box(_ points: [NormalizedPoint]) -> TextBox {
        let xs = points.map { Double($0.x) }, ys = points.map { 1 - Double($0.y) }
        let x = xs.min() ?? 0, y = ys.min() ?? 0
        return TextBox(x: x, y: y, width: (xs.max() ?? 0) - x, height: (ys.max() ?? 0) - y)
    }
}
