import Foundation
import MangaCore

/// AniList, MyAnimeList, MangaUpdates, Kitsu and Hardcover (docs/TRACKERS.md). Opt-in per profile; a guest
/// never sees or writes to them.
extension AppModel {
    /// Tokens in the Keychain, accounts and links in UserDefaults. In memory
    /// for UI tests, like the rest of their state.
    static let trackerSync: TrackerSync = {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTesting") {
            // `-trackers` shows them all with made-up client ids (nothing is
            // sent unless a test signs in, which none does).
            let configuration = arguments.contains("-trackers")
                ? TrackerConfiguration(aniListClientID: "ui-test", myAnimeListClientID: "ui-test", offersPasswordServices: true,
                                       hardcoverClientID: "ui-test")
                : TrackerConfiguration(aniListClientID: nil, myAnimeListClientID: nil)
            return TrackerSync(configuration: configuration, tokens: InMemoryTrackerTokenStore(),
                               store: TrackerStore(backing: InMemoryKeyValueStore()))
        }
        let configuration = TrackerConfiguration(infoDictionary: Bundle.main.infoDictionary)
        return TrackerSync(configuration: configuration, tokens: KeychainTrackerTokenStore(),
                           store: TrackerStore(backing: UserDefaultsStore()))
    }()

    var trackers: TrackerSync { Self.trackerSync }

    /// The trackers this build can sign in to (`TrackerConfiguration`).
    var availableTrackers: [TrackerService] { trackers.configuration.availableServices }

    /// Whether Settings shows Trackers: not for a guest.
    var showsTrackers: Bool { !isGuest && !availableTrackers.isEmpty }

    /// The active profile's tracker data. Reads `trackerRevision` so views
    /// update when it changes (the store isn't observable).
    var trackerData: TrackerProfileData {
        _ = trackerRevision
        return isGuest ? TrackerProfileData() : trackers.store.data(profile: activeProfile.id)
    }

    func trackerAccount(_ service: TrackerService) -> TrackerAccount? {
        trackerData.accounts[service.rawValue]
    }

    /// A new sign-in attempt for the active profile.
    func beginTrackerSignIn(_ service: TrackerService, returnTo: TrackerSignIn.Return) -> TrackerSignIn {
        TrackerSignIn(service: service, returnTo: returnTo)
    }

    /// Finishes a sign-in for the profile that started it (it may have
    /// switched meanwhile on the Apple TV, so the profile is passed in).
    func completeTrackerSignIn(_ attempt: TrackerSignIn, outcome: TrackerSignIn.Outcome,
                               profile: UUID) async throws -> TrackerAccount {
        let account = try await trackers.completeSignIn(attempt, outcome: outcome, profile: profile, isGuest: isGuest)
        trackerRevision += 1
        // Anything queued while signed out goes now; the sign-in page
        // doesn't wait for it.
        Task { await pushTrackerProgress() }
        return account
    }

    /// Signs the active profile in with a password, which isn't kept.
    func signInToTracker(_ service: TrackerService, userName: String, password: String) async throws {
        try await trackers.signIn(to: service, userName: userName, password: password,
                                  profile: activeProfile.id, isGuest: isGuest)
        trackerRevision += 1
        Task { await pushTrackerProgress() }
    }

    /// Waits until a Hardcover code is allowed, then signs `profile` in.
    func finishHardcoverSignIn(_ code: HardcoverAuth.Code, profile: UUID) async throws -> TrackerAccount {
        let account = try await trackers.finishHardcoverSignIn(code, profile: profile)
        trackerRevision += 1
        Task { await pushTrackerProgress() }
        return account
    }

    func signOutOfTracker(_ service: TrackerService) {
        trackers.signOut(service, profile: activeProfile.id)
        trackerRevision += 1
    }

    var updatesTrackersAutomatically: Bool {
        get { trackerData.updatesAutomatically }
        set {
            trackers.store.update(profile: activeProfile.id) { $0.autoUpdate = newValue ? nil : false }
            trackerRevision += 1
        }
    }

    // MARK: Series

    /// The active profile's links for a series.
    func trackerLinks(_ ref: SeriesRef) -> [TrackerService: TrackerLink] {
        trackerData.links(for: ref)
    }

    /// Signed in (and the sign-in still works) to at least one tracker.
    var hasActiveTracker: Bool {
        let data = trackerData
        return availableTrackers.contains { data.isActive($0) }
    }

    func linkTracker(_ media: TrackerMedia, to series: SeriesSummary) {
        trackers.link(media, to: series.ref, profile: activeProfile.id, isGuest: isGuest)
        trackerRevision += 1
        matchRating(of: series, on: [media.service])
    }

    /// A series newly linked on `services`: its stars go there, or without
    /// any here a score there becomes them.
    private func matchRating(of series: SeriesSummary, on services: Set<TrackerService>) {
        if let stars = rating(of: series.ref) { return sendRating(stars, of: series.ref, on: services) }
        guard !isGuest, !hidesActivity(of: series.ref) else { return }
        let profile = activeProfile.id
        Task {
            guard let stars = await trackers.stars(of: series.ref, on: services, profile: profile, isGuest: false),
                  state.rating(of: series.ref, profile: profile) == nil else { return }
            update { $0.setRating(stars, of: series, profile: profile) }
        }
    }

    /// Stars go to the linked trackers like finished chapters do.
    /// Signed out of them all, a rating still waiting is dropped all the same.
    func sendRating(_ stars: Int?, of ref: SeriesRef, on services: Set<TrackerService>? = nil) {
        guard !isGuest, !hidesActivity(of: ref), !trackerLinks(ref).isEmpty else { return }
        let profile = activeProfile.id
        Task {
            await trackers.rate(ref, stars: stars, on: services, profile: profile, isGuest: false)
            trackerRevision += 1
        }
    }

    func unlinkTracker(_ service: TrackerService, from series: SeriesRef) {
        trackers.unlink(service, from: series, profile: activeProfile.id, isGuest: isGuest)
        trackerRevision += 1
    }

    /// Hide Activity (the series page's "…" menu): the series reads
    /// as Not Tracked (`isUntracked`), and nothing about it goes to a
    /// tracker, also not what was still waiting. Its tracker links stay for when it's off.
    func hidesActivity(of ref: SeriesRef) -> Bool {
        state.hidesActivity(of: ref, profile: activeProfile.id)
    }

    func setHidesActivity(_ hides: Bool, of ref: SeriesRef) {
        let profile = activeProfile.id
        update { $0.setHidesActivity(hides, of: ref, profile: profile) }
        guard hides else { return }
        trackers.forgetPending(for: ref, profile: profile)
        trackerRevision += 1
    }

    func autoLinkTrackers(_ detail: SeriesDetail) async {
        guard !isGuest, !hidesActivity(of: detail.summary.ref), hasActiveTracker, !detail.webLinks.isEmpty else { return }
        let linked = await trackers.autoLink(detail.summary.ref, webLinks: detail.webLinks,
                                             profile: activeProfile.id, isGuest: false)
        guard !linked.isEmpty else { return }
        trackerRevision += 1
        matchRating(of: detail.summary, on: Set(linked))
    }

    /// Finished chapters move the series forward on its linked trackers
    /// (never back). Runs in the background; a failure stays queued and
    /// goes with the next retry (back in the foreground, or the next
    /// finished chapter).
    func trackFinished(_ chapters: [Chapter], in ref: SeriesRef) {
        guard !isGuest, hasActiveTracker, !hidesActivity(of: ref), !trackerLinks(ref).isEmpty else { return }
        let profile = activeProfile.id
        let finished = chapters.map { c -> Chapter in
            var c = c
            c.isRead = true
            return c
        }
        let trackers = self.trackers
        let known = seriesCounts.count(for: ref)?.count
        let client = client(for: ref)
        Task { [weak self] in
            await trackers.recordFinished(series: ref, chapters: finished, profile: profile, isGuest: false) {
                if let known { return known }
                return try? await client?.chapterCount(seriesID: ref.seriesID).count
            }
            self?.trackerRevision += 1
        }
    }

    /// Sends queued tracker updates for the active profile.
    func pushTrackerProgress() async {
        guard !isGuest else { return }
        await trackers.pushPending(profile: activeProfile.id, isGuest: false)
        trackerRevision += 1
    }
}
