import CoreGraphics
import Foundation
import Vision
import MangaCore

/// Reads the Japanese text on a page with the system's on-device text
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
    func text(for image: CGImage, identity: String) async throws -> PageText {
        let key = PageTextCache.key(forPageIdentity: identity)
        if let hit = cache.text(for: key) { return hit }
        if running[key] == nil {
            let cache = cache
            let task = Task.detached(priority: .userInitiated) { () throws -> PageText in
                let text = try await Self.recognize(image)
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

    // MARK: Recognition

    /// Scans a page. A long strip is cut into tiles first (`PageTextTiling`).
    static func recognize(_ image: CGImage) async throws -> PageText {
        let tiles = PageTextTiling.tiles(pixelWidth: image.width, pixelHeight: image.height)
        var perTile: [[PageTextLine]] = []
        for tile in tiles {
            try Task.checkCancellation()
            let rect = CGRect(x: 0, y: (tile.y * Double(image.height)).rounded(.down),
                              width: Double(image.width), height: (tile.height * Double(image.height)).rounded(.up))
                .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let piece: CGImage
            if tiles.count == 1 { piece = image } else if let cropped = image.cropping(to: rect) { piece = cropped } else { continue }
            let pieceBox = TextBox(x: 0, y: Double(rect.minY) / Double(image.height), width: 1,
                                   height: Double(rect.height) / Double(image.height))
            let lines = try await lines(in: piece)
            perTile.append(tiles.count == 1 ? lines : lines.map { PageTextTiling.onPage($0, tile: pieceBox) })
        }
        let lines = tiles.count == 1 ? (perTile.first ?? []) : PageTextTiling.merged(perTile)
        let aspect = image.height > 0 ? Double(image.width) / Double(image.height) : 1
        return PageText(bubbles: PageTextGrouping.bubbles(from: lines, aspect: aspect))
    }

    private static func lines(in image: CGImage) async throws -> [PageTextLine] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate          // the fast level has no Japanese
        request.recognitionLanguages = [Locale.Language(identifier: "ja-JP")]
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
    private static func box(_ points: [NormalizedPoint]) -> TextBox {
        let xs = points.map { Double($0.x) }, ys = points.map { 1 - Double($0.y) }
        let x = xs.min() ?? 0, y = ys.min() ?? 0
        return TextBox(x: x, y: y, width: (xs.max() ?? 0) - x, height: (ys.max() ?? 0) - y)
    }
}
