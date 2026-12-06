import Foundation
#if os(tvOS)
import TVServices
#endif
import UIKit
import os
import Observation
import MangaCore

// The Top Shelf is tvOS only (docs/IOS.md §1); `noteReading` is shared.
#if os(tvOS)
/// Keeps the Top Shelf in step with the active profile. After any saved
/// change it rebuilds `TopShelfSnapshot` (Continue Reading and Favorites),
/// leaving out what the profile's content filter hides, writes it and
/// the covers to the App Group, and asks tvOS to reload the
/// Top Shelf extension. The extension only reads those files.
@MainActor
final class TopShelfPublisher {
    let store: TopShelfStore
    private weak var model: AppModel?
    private var pending: Task<Void, Never>?
    private var published: TopShelfSnapshot?
    /// Covers are drawn at the Top Shelf's poster size on a 4K screen.
    static let coverPixelSize = CGSize(width: 800, height: 1200)
    /// Progress saves come every couple of seconds while reading.
    var delay: Duration = .seconds(3)
    static let log = Logger(subsystem: "com.rustedimac.MangaReader", category: "TopShelf")

    init(store: TopShelfStore, model: AppModel) {
        self.store = store
        self.model = model
    }

    func schedule() {
        pending?.cancel()
        pending = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.publish()
        }
    }

    /// The last gates and when and for what they were loaded. Progress
    /// saves reschedule the publisher every few seconds while reading, so
    /// the gates (a server call each) are reused for a while.
    private var cachedGates: (key: String, at: Date, gates: [UUID: SeriesGate])?
    static let gateLifetime: TimeInterval = 10 * 60

    private func gates(for model: AppModel) async -> [UUID: SeriesGate] {
        let key = model.contentKey + "|" + model.contentFilterKey
        if let c = cachedGates, c.key == key, Date().timeIntervalSince(c.at) < Self.gateLifetime,
           c.gates.count == model.servers.count {
            return c.gates
        }
        let gates = await model.topShelfGates()
        cachedGates = (key, Date(), gates)
        return gates
    }

    /// Publishes right away, without the usual delay: a guest session
    /// starting or ending.
    func publishNow() {
        pending?.cancel()
        pending = Task { [weak self] in await self?.publish() }
    }

    func publish() async {
        guard let model else { return }
        // A guest session empties the Top Shelf (John, audit Q-02). Keeping
        // the owner's shelf would show their titles to the guest and let
        // Play open the owner's series. The guest's own reading is never
        // published either. Ending the session publishes the owner's again.
        if model.isGuest {
            await write(.empty)
            return
        }
        // The Top Shelf follows the profile's content filter made stricter
        // (`TopShelfSafety`: never adult or NSFW series, whatever the
        // settings), and shows nothing for a profile that asks for its PIN.
        let profile = model.activeProfile.id
        let gates = await gates(for: model)
        guard !Task.isCancelled else { return }
        let snapshot = TopShelfSnapshot.make(from: model.state, gates: gates,
                                             isPrivate: model.requiresPINToOpen(profile) && model.hasParentalPIN,
                                             homeContinueReading: model.homeContinueReading)
        await write(snapshot)
    }

    /// Saves `snapshot`, tells tvOS, and fetches its covers.
    private func write(_ snapshot: TopShelfSnapshot) async {
        guard snapshot != published else { return }
        published = snapshot
        let changed: Bool
        do {
            changed = try store.save(snapshot)
        } catch {
            // Logged, not swallowed: a silent write failure is how the first
            // Top Shelf stayed empty on a real Apple TV.
            Self.log.error("Top Shelf snapshot not saved: \(error.localizedDescription, privacy: .public)")
            published = nil
            return
        }
        let count = snapshot.sections.reduce(0) { $0 + $1.items.count }
        Self.log.info("Top Shelf snapshot saved: \(count) items, changed \(changed)")
        if changed { TVTopShelfContentProvider.topShelfContentDidChange() }

        var added = false
        for cover in snapshot.covers where !store.hasCover(cover.file) {
            guard !Task.isCancelled else { return }
            guard let model, let server = model.state.server(cover.serverID) else { continue }
            let client = model.client(for: server)
            guard let image = try? await ImagePipeline.shared.image(for: cover.url, server: client,
                                                                    targetSize: Self.coverPixelSize),
                  let data = image.jpegData(compressionQuality: 0.8) else { continue }
            do {
                try store.saveCover(data, file: cover.file)
                added = true
            } catch {
                Self.log.error("Top Shelf cover not saved: \(error.localizedDescription, privacy: .public)")
            }
        }
        store.pruneCovers(keeping: Set(snapshot.covers.map(\.file)))
        if added { TVTopShelfContentProvider.topShelfContentDidChange() }
    }
}

extension AppModel {
    /// Each server's gate for its Top Shelf filter
    /// (`TopShelfSafety.filter`). A server that can't answer is left out,
    /// so the snapshot lists nothing from it (fails closed).
    func topShelfGates() async -> [UUID: SeriesGate] {
        let targets = servers.map { (client(for: $0), TopShelfSafety.filter(contentFilter(for: $0.id))) }
        return await withTaskGroup(of: (UUID, SeriesGate?).self) { group in
            for (c, filter) in targets {
                group.addTask { (c.config.id, try? await c.seriesGate(for: filter)) }
            }
            var out: [UUID: SeriesGate] = [:]
            for await (id, gate) in group { if let gate { out[id] = gate } }
            return out
        }
    }

    /// Starts publishing the Top Shelf. Does nothing without the App Group
    /// (unsigned simulator builds) or in UI tests.
    func startTopShelf() {
        guard !Self.topShelfStarted, !UITestingSeed.isUITesting, let store = TopShelfStore.shared else { return }
        Self.topShelfStarted = true
        let publisher = TopShelfPublisher(store: store, model: self)
        Self.topShelfPublisher = publisher
        stateObservers.append { old, new in
            if old != new { publisher.schedule() }
        }
        // `update` skips the state observers while a guest reads, so a
        // guest session starting would leave the owner's shelf up.
        watchGuestSession(publisher)
        publisher.schedule()
    }

    /// Republishes at once whenever a guest session starts or ends.
    private func watchGuestSession(_ publisher: TopShelfPublisher) {
        withObservationTracking {
            _ = isGuest
        } onChange: { [weak self] in
            // Called before the change lands: look again on the main actor.
            Task { @MainActor [weak self] in
                guard let self else { return }
                publisher.publishNow()
                self.watchGuestSession(publisher)
            }
        }
    }

    /// Rebuilds the Top Shelf soon. Home calls it after loading its rows,
    /// which aren't part of `state` (a server's Continue Reading feed).
    func scheduleTopShelf() {
        Self.topShelfPublisher?.schedule()
    }

    private static var topShelfStarted = false
    private static var topShelfPublisher: TopShelfPublisher?
}
#else
extension AppModel {
    func scheduleTopShelf() {}
}
#endif

extension AppModel {
    /// Home's merged Continue Reading row as last loaded for the current
    /// profile, servers and logins, before Home's own dismiss filter (the
    /// snapshot applies it). Empty until Home has loaded.
    var homeContinueReading: [SeriesSummary] {
        let sections = home.sections(for: contentKey)
        return HomeMerge.merge(sections.map { section in
            section.rows.first { $0.feed == .continueReading }?.series ?? []
        })
    }
}

extension AppModel {
    /// Remembers the series being read, for Continue Reading.
    func noteReading(_ series: SeriesSummary) {
        let profile = activeProfile.id
        update { $0.noteRecentSeries(series, profile: profile) }
        noteReadingOnHome(series)
    }
}
