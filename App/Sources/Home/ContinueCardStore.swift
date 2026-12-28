import Foundation
import Observation
import MangaCore

/// Series details for Home's Continue Reading cards
/// (`ContinueReadingStyle.card`): a card needs the chapter Continue opens
/// and the page in it, which Home's feeds don't carry. A card asks as it
/// appears and again after each Home reload; the last answer stays on the
/// card meanwhile, so a card never blinks back to its loading state. Kept
/// in memory for the session, per profile.
@MainActor
@Observable
final class ContinueCardStore {
    struct Key: Hashable {
        let profile: UUID
        let series: SeriesRef
    }

    private(set) var details: [Key: SeriesDetail] = [:]
    /// Loads under way. They belong to the store, not to the card that
    /// asked: a card rebuilt mid-load (the row re-measures its width on an
    /// iPhone in portrait) cancels its own task, and the load must still
    /// land.
    @ObservationIgnored private var loads: [Key: Task<Void, Never>] = [:]

    func detail(for key: Key) -> SeriesDetail? { details[key] }

    /// The Mac's covers: each series as Home had it when its place was last known.
    @ObservationIgnored private var known: [Key: SeriesSummary] = [:]

    /// Whether to ask for `series`' place: there is none yet, or a Home reload
    /// changed the series (its last-read time moves with every device's reading).
    func needsPlace(_ series: SeriesSummary, for key: Key) -> Bool {
        let before = known.updateValue(series, forKey: key)
        return details[key] == nil || before != series
    }

    /// A series loaded for something else: a card that shows it is current.
    func note(_ detail: SeriesDetail, for key: Key) {
        if let shown = details[key], shown != detail { details[key] = detail }
    }

    /// Loads (or reloads) `key`'s detail, or waits for the load already
    /// under way. A failure keeps what's there: the card then shows the
    /// series without its chapter line.
    func refresh(_ key: Key, load: @escaping @MainActor () async throws -> SeriesDetail) async {
        if let running = loads[key] {
            await running.value
            return
        }
        let task = Task { @MainActor [weak self] in
            let detail = try? await load()
            guard let self else { return }
            self.loads[key] = nil
            if detail == nil { self.known[key] = nil } // asked again
            if let detail, self.details[key] != detail { self.details[key] = detail }
        }
        loads[key] = task
        await task.value
    }
}
