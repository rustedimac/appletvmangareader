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
    @ObservationIgnored private var inFlight: Set<Key> = []

    func detail(for key: Key) -> SeriesDetail? { details[key] }

    /// Loads (or reloads) `key`'s detail. A failure keeps what's there: the
    /// card then shows the series without its chapter line.
    func refresh(_ key: Key, load: @MainActor () async throws -> SeriesDetail) async {
        guard inFlight.insert(key).inserted else { return }
        defer { inFlight.remove(key) }
        guard let detail = try? await load() else { return }
        if details[key] != detail { details[key] = detail }
    }
}
