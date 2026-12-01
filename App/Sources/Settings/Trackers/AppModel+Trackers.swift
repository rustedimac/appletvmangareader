import Foundation
import MangaCore

/// AniList and MyAnimeList (docs/TRACKERS.md). Opt-in per profile; a guest
/// never sees or writes to them.
extension AppModel {
    /// Tokens in the Keychain, accounts and links in UserDefaults. In memory
    /// for UI tests, like the rest of their state.
    static let trackerSync: TrackerSync = {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTesting") {
            // `-trackers` shows both with made-up client ids (nothing is
            // sent unless a test signs in, which none does).
            let configuration = arguments.contains("-trackers")
                ? TrackerConfiguration(aniListClientID: "ui-test", myAnimeListClientID: "ui-test")
                : TrackerConfiguration(aniListClientID: nil, myAnimeListClientID: nil)
            return TrackerSync(configuration: configuration, tokens: InMemoryTrackerTokenStore(),
                               store: TrackerStore(backing: InMemoryKeyValueStore()))
        }
        let configuration = TrackerConfiguration(infoDictionary: Bundle.main.infoDictionary)
        return TrackerSync(configuration: configuration, tokens: KeychainTrackerTokenStore(),
                           store: TrackerStore(backing: UserDefaultsStore()))
    }()

    var trackers: TrackerSync { Self.trackerSync }

    /// The trackers this build can sign in to (client ids in Info.plist).
    var availableTrackers: [TrackerService] { trackers.configuration.availableServices }

    /// Whether Settings shows Trackers: the build has a client id, and this
    /// isn't a guest.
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
        // Anything queued while signed out goes now.
        await pushTrackerProgress()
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

    /// Sends queued tracker updates for the active profile.
    func pushTrackerProgress() async {
        guard !isGuest else { return }
        await trackers.pushPending(profile: activeProfile.id, isGuest: false)
        trackerRevision += 1
    }
}
