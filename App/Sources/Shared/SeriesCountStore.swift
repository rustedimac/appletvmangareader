import Foundation
import Observation
import MangaCore

/// Chapter counts for posters whose listing left them out (Kavita lists
/// pages, not chapters). A poster asks as it appears; requests run a few
/// at a time, newest first, so a big library loads as fast as before and
/// counts fill in on the posters on screen. Kept in memory for the session.
/// Each series' count is observed on its own, so one arriving redraws its
/// own poster and not every poster on screen.
@MainActor
final class SeriesCountStore {
    @Observable
    final class Entry {
        fileprivate(set) var count: SeriesCount?
    }
    private var entries: [SeriesRef: Entry] = [:]
    private var inFlight: Set<SeriesRef> = []
    private var failed: Set<SeriesRef> = []
    private var queue: [(SeriesRef, MangaServer)] = []
    private var running = 0
    let maxConcurrent = 4

    func count(for ref: SeriesRef) -> SeriesCount? { entry(ref).count }

    private func entry(_ ref: SeriesRef) -> Entry {
        if let known = entries[ref] { return known }
        let new = Entry()
        entries[ref] = new
        return new
    }

    /// Saves a count learned elsewhere (series detail), unless the server
    /// already gave one (its unit may be more precise, like volumes). The
    /// unread number is always taken: it's the newer one.
    func record(_ count: SeriesCount, for ref: SeriesRef) {
        let saved = entry(ref)
        guard let known = saved.count else {
            saved.count = count
            return
        }
        if let unread = count.unread, known.unread != unread { saved.count?.unread = unread }
        if let authors = count.authors, known.authors != authors { saved.count?.authors = authors }
    }

    /// Counts Search fetched from the servers: the same request as the
    /// posters', so they replace what was known.
    func save(_ fetched: [SeriesRef: SeriesCount]) {
        for (ref, count) in fetched { entry(ref).count = count }
    }

    /// Every count known so far, for Search's `chapters:`, `volumes:` and `pages:`.
    var counts: [SeriesRef: SeriesCount] { entries.compactMapValues(\.count) }

    /// Queues a request for `ref` unless it's known, queued or failed.
    func request(_ ref: SeriesRef, client: MangaServer) {
        guard entry(ref).count == nil, !failed.contains(ref), inFlight.insert(ref).inserted else { return }
        queue.append((ref, client))
        pump()
    }

    /// A poster scrolled away: drop its request if it hasn't started.
    func cancel(_ ref: SeriesRef) {
        guard let i = queue.firstIndex(where: { $0.0 == ref }) else { return }
        queue.remove(at: i)
        inFlight.remove(ref)
    }

    private func pump() {
        while running < maxConcurrent, let next = queue.popLast() {
            let (ref, client) = next
            running += 1
            Task {
                let result = try? await client.chapterCount(seriesID: ref.seriesID)
                running -= 1
                inFlight.remove(ref)
                if let result { entry(ref).count = result } else { failed.insert(ref) }
                pump()
            }
        }
    }
}
