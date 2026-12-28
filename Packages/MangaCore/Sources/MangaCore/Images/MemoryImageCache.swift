import Foundation

/// Decoded images in memory, least recently used dropped first once their
/// bytes pass `costLimit`.
///
/// Used instead of `NSCache` because NSCache may drop entries at any moment
/// and in no particular order, which made "the second load comes from
/// memory" untestable (a flaky test on main) and could drop the page on
/// screen before one far behind. System memory pressure still empties it:
/// half on a warning, all of it when critical, and the image pipeline also
/// clears it on an app memory warning.
final class MemoryImageCache: @unchecked Sendable {
    let costLimit: Int
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var clock: UInt64 = 0
    private(set) var totalCost = 0
    #if canImport(Darwin)
    private var pressureSource: DispatchSourceMemoryPressure?
    #endif

    private struct Entry {
        let image: LoadedImage
        let cost: Int
        var lastUse: UInt64
    }

    init(costLimit: Int, watchesMemoryPressure: Bool = true) {
        self.costLimit = costLimit
        #if canImport(Darwin)
        if watchesMemoryPressure {
            let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))
            source.setEventHandler { [weak self] in
                guard let self, let event = self.pressureSource?.data else { return }
                if event.contains(.critical) { self.removeAll() } else { self.trim(to: self.costLimit / 2) }
            }
            source.resume()
            pressureSource = source
        }
        #endif
    }

    deinit {
        #if canImport(Darwin)
        pressureSource?.cancel()
        #endif
    }

    var count: Int { lock.withLock { entries.count } }

    func image(forKey key: String) -> LoadedImage? {
        lock.withLock {
            guard var entry = entries[key] else { return nil }
            clock += 1
            entry.lastUse = clock
            entries[key] = entry
            return entry.image
        }
    }

    /// The largest image whose key starts with `prefix`.
    func largest(keyPrefix prefix: String) -> LoadedImage? {
        lock.withLock {
            entries.filter { $0.key.hasPrefix(prefix) }.max { $0.value.cost < $1.value.cost }?.value.image
        }
    }

    /// Stores `image`; an image bigger than the whole limit isn't kept.
    func set(_ image: LoadedImage, forKey key: String, cost: Int) {
        guard cost <= costLimit else { return }
        lock.withLock {
            if let old = entries.removeValue(forKey: key) { totalCost -= old.cost }
            clock += 1
            entries[key] = Entry(image: image, cost: cost, lastUse: clock)
            totalCost += cost
            trimLocked(to: costLimit)
        }
    }

    func removeAll() {
        lock.withLock {
            entries.removeAll()
            totalCost = 0
        }
    }

    func removeAll(forKeysStarting prefix: String) {
        lock.withLock {
            for (key, entry) in entries where key.hasPrefix(prefix) {
                entries[key] = nil
                totalCost -= entry.cost
            }
        }
    }

    func trim(to limit: Int) {
        lock.withLock { trimLocked(to: limit) }
    }

    private func trimLocked(to limit: Int) {
        guard totalCost > limit else { return }
        // Oldest first. Sorting once beats a scan per eviction when a big
        // page pushes out several small ones.
        for (key, entry) in entries.sorted(by: { $0.value.lastUse < $1.value.lastUse }) {
            guard totalCost > limit else { break }
            entries[key] = nil
            totalCost -= entry.cost
        }
    }
}
