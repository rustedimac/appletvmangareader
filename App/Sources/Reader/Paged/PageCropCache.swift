import Foundation
import CoreGraphics
import MangaCore

/// Detected page margins (crop and blank sides) by image URL, so each page
/// is analyzed once per app run however often it is shown, re-decoded or
/// preloaded. Insets are fractions, so they're the same at any decode size.
final class PageCropCache: @unchecked Sendable {
    static let shared = PageCropCache()

    private let lock = NSLock()
    private var entries: [URL: PageMargins] = [:]
    private var order: [URL] = []
    private let limit = 2000

    func cached(_ url: URL) -> PageMargins? {
        lock.lock(); defer { lock.unlock() }
        return entries[url]
    }

    /// The cached insets, or detects them off the main thread.
    func margins(for url: URL, image: CGImage) async -> PageMargins {
        if let hit = cached(url) { return hit }
        let insets = await Task.detached(priority: .userInitiated) {
            Signposts.interval("Border crop") { BorderCropDetector.margins(in: image) }
        }.value
        store(insets, for: url)
        return insets
    }

    private var koma: [String: [CropInsets]] = [:]

    /// The 4-koma panel pairs of a page, cached like the margins.
    func komaPairs(for url: URL, image: CGImage, direction: ReadingDirection) async -> [CropInsets] {
        let key = "\(direction)|\(url.absoluteString)"
        if let hit = lock.withLock({ koma[key] }) { return hit }
        let pairs = await Task.detached(priority: .userInitiated) {
            Signposts.interval("4-koma panels") { KomaStripDetector.pairs(in: image, direction: direction) }
        }.value
        lock.withLock {
            if koma.count >= limit { koma.removeAll() }
            koma[key] = pairs
        }
        return pairs
    }

    private func store(_ insets: PageMargins, for url: URL) {
        lock.lock(); defer { lock.unlock() }
        if entries.updateValue(insets, forKey: url) == nil {
            order.append(url)
            if order.count > limit {
                let drop = order.prefix(order.count - limit)
                for u in drop { entries[u] = nil }
                order.removeFirst(drop.count)
            }
        }
    }
}
