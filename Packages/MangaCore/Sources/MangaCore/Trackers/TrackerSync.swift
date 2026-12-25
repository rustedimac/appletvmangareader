import Foundation

/// Signs profiles in and out of trackers, hands out clients with a working
/// token, and pushes reading progress to linked entries (docs/TRACKERS.md).
/// The app owns one; a guest session gets none (`isGuest` is checked here
/// too, so a guest can never write).
public final class TrackerSync: @unchecked Sendable {
    public let configuration: TrackerConfiguration
    public let tokens: TrackerTokenStore
    public let store: TrackerStore
    let transport: HTTPTransport
    /// Makes a client for a token; tests swap in mocks.
    let makeClient: @Sendable (TrackerService, TrackerToken, TrackerAccount?, HTTPTransport) -> TrackerClient

    public init(configuration: TrackerConfiguration, tokens: TrackerTokenStore, store: TrackerStore,
                transport: HTTPTransport = URLSessionTransport(),
                makeClient: (@Sendable (TrackerService, TrackerToken, TrackerAccount?, HTTPTransport) -> TrackerClient)? = nil) {
        self.configuration = configuration
        self.tokens = tokens
        self.store = store
        self.transport = transport
        self.makeClient = makeClient ?? { service, token, account, transport in
            switch service {
            case .aniList: return AniListClient(token: token.accessToken, userID: account?.userID, transport: transport)
            case .myAnimeList: return MyAnimeListClient(token: token.accessToken, transport: transport)
            case .mangaUpdates: return MangaUpdatesClient(token: token.accessToken, transport: transport)
            case .kitsu: return KitsuClient(token: token.accessToken, userID: account?.userID, transport: transport)
            case .hardcover: return HardcoverClient(token: token.accessToken, userID: account?.userID, transport: transport)
            }
        }
    }

    // MARK: Sign-in

    /// Finishes a sign-in: exchanges MyAnimeList's code, checks the token by
    /// reading the account, then saves token (Keychain) and account.
    @discardableResult
    public func completeSignIn(_ attempt: TrackerSignIn, outcome: TrackerSignIn.Outcome, profile: UUID,
                               isGuest: Bool, now: Date = Date()) async throws -> TrackerAccount {
        guard !isGuest else { throw TrackerError.signInFailed("A guest can't sign in to trackers.") }
        let token: TrackerToken
        switch outcome {
        case .token(let t): token = t
        case .code(let code):
            guard let clientID = configuration.myAnimeListClientID else { throw TrackerError.notConfigured }
            guard let verifier = attempt.codeVerifier else { throw TrackerError.signInFailed("Start again.") }
            token = try await MyAnimeListAuth(clientID: clientID, redirectURL: configuration.redirectURL,
                                              transport: transport).exchange(code: code, verifier: verifier, now: now)
        }
        return try await save(token, attempt.service, profile: profile)
    }

    /// Signs in to a service that takes a password (`signsInWithPassword`).
    /// It goes to that service only and isn't kept.
    @discardableResult
    public func signIn(to service: TrackerService, userName: String, password: String, profile: UUID,
                       isGuest: Bool) async throws -> TrackerAccount {
        guard !isGuest else { throw TrackerError.signInFailed("A guest can't sign in to trackers.") }
        let token = service == .kitsu
            ? try await KitsuAuth(transport: transport).signIn(userName: userName, password: password)
            : try await MangaUpdatesClient.signIn(userName: userName, password: password, transport: transport)
        return try await save(token, service, profile: profile)
    }

    /// A code to allow on Hardcover's page, then `finishHardcoverSignIn`.
    public func beginHardcoverSignIn(isGuest: Bool) async throws -> HardcoverAuth.Code {
        guard !isGuest else { throw TrackerError.signInFailed("A guest can't sign in to trackers.") }
        return try await hardcoverAuth().begin()
    }

    /// Waits until the code is allowed, then saves the sign-in.
    @discardableResult
    public func finishHardcoverSignIn(_ code: HardcoverAuth.Code, profile: UUID) async throws -> TrackerAccount {
        try await save(hardcoverAuth().token(for: code), .hardcover, profile: profile)
    }

    private func hardcoverAuth() throws -> HardcoverAuth {
        guard let clientID = configuration.hardcoverClientID else { throw TrackerError.notConfigured }
        return HardcoverAuth(clientID: clientID, transport: transport)
    }

    private func save(_ token: TrackerToken, _ service: TrackerService, profile: UUID) async throws -> TrackerAccount {
        let account = try await makeClient(service, token, nil, transport).currentUser()
        try tokens.saveToken(token, profile: profile, service: service)
        store.update(profile: profile) { $0.accounts[service.rawValue] = account }
        return account
    }

    public func signOut(_ service: TrackerService, profile: UUID) {
        tokens.setToken(nil, profile: profile, service: service)
        store.update(profile: profile) { $0.signOut(service) }
    }

    /// A removed profile: tokens and everything else go.
    public func removeProfile(_ profile: UUID) {
        tokens.removeTokens(profile: profile)
        store.remove(profile: profile)
    }

    // MARK: Clients

    /// Refreshes under way, by token account: two at once would use the
    /// same refresh token twice, which Hardcover answers by signing out.
    private var refreshes: [String: Task<TrackerToken, Error>] = [:]

    private func refreshed(_ service: TrackerService, profile: UUID, now: Date) async throws -> TrackerToken {
        let key = "\(profile.uuidString)|\(service.rawValue)"
        let task = sentLock.withLock { () -> Task<TrackerToken, Error> in
            if let running = refreshes[key] { return running }
            let task = Task { () throws -> TrackerToken in
                defer { self.sentLock.withLock { self.refreshes[key] = nil } }
                // Read here, not by the caller: a refresh may just have ended.
                guard let old = self.tokens.token(profile: profile, service: service) else { throw TrackerError.signInRequired }
                guard old.isExpired(now: now) else { return old }
                let new: TrackerToken
                if service == .hardcover {
                    new = try await self.hardcoverAuth().refresh(old, now: now)
                } else if service == .kitsu {
                    new = try await KitsuAuth(transport: self.transport).refresh(old, now: now)
                } else {
                    guard let clientID = self.configuration.myAnimeListClientID else { throw TrackerError.notConfigured }
                    new = try await MyAnimeListAuth(clientID: clientID, redirectURL: self.configuration.redirectURL,
                                                    transport: self.transport).refresh(old, now: now)
                }
                self.tokens.setToken(new, profile: profile, service: service)
                return new
            }
            refreshes[key] = task
            return task
        }
        return try await task.value
    }

    /// A client with a working token, refreshing MyAnimeList's,
    /// Kitsu's and Hardcover's when it is about to expire. Nil when not signed
    /// in (or signed out by the service, which marks the account `needsSignIn`).
    public func client(_ service: TrackerService, profile: UUID, isGuest: Bool, now: Date = Date()) async -> TrackerClient? {
        guard !isGuest, let account = store.data(profile: profile).accounts[service.rawValue],
              !account.needsSignIn, var token = tokens.token(profile: profile, service: service) else { return nil }
        if token.isExpired(now: now) {
            switch service {
            case .aniList, .mangaUpdates:
                markSignedOut(service, profile: profile)
                return nil
            case .myAnimeList, .kitsu, .hardcover:
                do {
                    token = try await refreshed(service, profile: profile, now: now)
                } catch TrackerError.signInRequired {
                    markSignedOut(service, profile: profile)
                    return nil
                } catch {
                    // Offline: try again later with the old token kept.
                    return nil
                }
            }
        }
        return makeClient(service, token, account, transport)
    }

    func markSignedOut(_ service: TrackerService, profile: UUID) {
        store.update(profile: profile) { $0.accounts[service.rawValue]?.needsSignIn = true }
    }

    // MARK: Links

    /// Links a series to a tracker entry the person picked.
    public func link(_ media: TrackerMedia, to ref: SeriesRef, profile: UUID, isGuest: Bool, now: Date = Date()) {
        guard !isGuest else { return }
        store.update(profile: profile) { $0.setLink(TrackerLink(media: media, linkedAt: now), service: media.service, for: ref) }
    }

    public func unlink(_ service: TrackerService, from ref: SeriesRef, profile: UUID, isGuest: Bool) {
        guard !isGuest else { return }
        store.update(profile: profile) { $0.setLink(nil, service: service, for: ref) }
    }

    public func forgetPending(for ref: SeriesRef, profile: UUID) {
        store.update(profile: profile) { $0.forgetPending(for: ref) }
    }

    /// Links a series by the tracker pages its server names
    /// (Kavita and Komga web links), for each signed-in tracker it isn't
    /// linked to yet. The entry's title and totals are filled in from the
    /// tracker when it answers. Returns the services newly linked.
    @discardableResult
    public func autoLink(_ ref: SeriesRef, webLinks: [URL], profile: UUID, isGuest: Bool,
                         now: Date = Date()) async -> [TrackerService] {
        guard !isGuest, !webLinks.isEmpty else { return [] }
        let data = store.data(profile: profile)
        let existing = data.links(for: ref)
        let ids = TrackerWebLinks.mediaIDs(in: webLinks)
            .filter { data.isActive($0.key) && existing[$0.key] == nil }
        var linked: [TrackerService] = []
        for (service, id) in ids.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            var link = TrackerLink(service: service, mediaID: id, title: "", fromServerMetadata: true, linkedAt: now)
            if let client = await client(service, profile: profile, isGuest: isGuest, now: now),
               let media = try? await client.media(id: id) {
                link = TrackerLink(media: media, fromServerMetadata: true, linkedAt: now)
            }
            store.update(profile: profile) { $0.setLink(link, service: service, for: ref) }
            linked.append(service)
        }
        return linked
    }

    // MARK: Pushing

    /// What was last confirmed sent, per profile, service, series and
    /// linked entry, so saving the last page again doesn't ask the tracker
    /// again, and a corrected link does.
    private let sentLock = NSLock()
    private var sent: [String: TrackerProgress.Target] = [:]
    private var lastRun: Task<PushReport, Never>?

    private func sentKey(_ profile: UUID, _ service: TrackerService, _ seriesKey: String, _ mediaID: Int) -> String {
        "\(profile.uuidString)|\(service.rawValue)|\(mediaID)|\(seriesKey)"
    }

    private func alreadySent(_ target: TrackerProgress.Target, _ key: String) -> Bool {
        guard let last = sentLock.withLock({ sent[key] }) else { return false }
        return (target.chapters ?? 0) <= (last.chapters ?? 0) && (target.volumes ?? 0) <= (last.volumes ?? 0)
            && Set(target.books ?? []).isSubset(of: last.books ?? [])
    }

    private func recordSent(_ target: TrackerProgress.Target, _ key: String) {
        sentLock.withLock {
            let last = sent[key]
            sent[key] = TrackerProgress.Target(chapters: max(target.chapters ?? 0, last?.chapters ?? 0),
                                               volumes: max(target.volumes ?? 0, last?.volumes ?? 0),
                                               books: (target.books ?? []) + (last?.books ?? []))
        }
    }

    /// After a chapter is finished: queues the series' progress for every
    /// active tracker it's linked to, then tries to send the queue.
    /// Does nothing for a guest, or with automatic updates off.
    /// `seriesCount` says how many books the series has, asked only when a
    /// finished book has no number: it is the linked book only when it's
    /// the only one.
    public func recordFinished(series ref: SeriesRef, chapters: [Chapter], profile: UUID, isGuest: Bool,
                               now: Date = Date(), seriesCount: @Sendable () async -> Int? = { nil }) async {
        guard !isGuest else { return }
        let data = store.data(profile: profile)
        guard data.updatesAutomatically else { return }
        let numbered = TrackerProgress.target(finished: chapters)
        var books = TrackerProgress.Target(books: TrackerProgress.books(finished: chapters))
        if books.books?.contains(0) == true, data.links(for: ref).keys.contains(where: { $0.tracksBooks && data.isActive($0) }),
           await seriesCount() != 1 {
            books.books?.removeAll { $0 == 0 }
        }
        let pushes = data.links(for: ref).compactMap { service, link -> TrackerPush? in
            let target = service.tracksBooks ? books : numbered
            guard data.isActive(service), !target.isEmpty,
                  !alreadySent(target, sentKey(profile, service, ref.storageKey, link.mediaID)) else { return nil }
            return TrackerPush(service: service, seriesKey: ref.storageKey, mediaID: link.mediaID, target: target, at: now)
        }
        guard !pushes.isEmpty else { return }
        store.update(profile: profile) { d in pushes.forEach { d.queue($0) } }
        await pushPending(profile: profile, isGuest: isGuest, now: now)
    }

    /// Sends a series' stars to every active tracker it's linked to, with
    /// the same rules as its chapters. Nil only stops what is still waiting:
    /// a score a tracker has is never taken away. `services`: only these,
    /// for a series just linked there.
    public func rate(_ ref: SeriesRef, stars: Int?, on services: Set<TrackerService>? = nil,
                     profile: UUID, isGuest: Bool, now: Date = Date()) async {
        guard !isGuest else { return }
        // An older rating still waiting never goes out after a new one, even
        // where the new one can't be sent.
        if services == nil { store.update(profile: profile) { $0.forgetStars(for: ref) } }
        let data = store.data(profile: profile)
        guard let stars, data.updatesAutomatically else { return }
        let pushes = data.links(for: ref).filter {
            data.isActive($0.key) && !$0.key.tracksBooks && services?.contains($0.key) != false
        }.map {
            TrackerPush(service: $0.key, seriesKey: ref.storageKey, mediaID: $0.value.mediaID, target: .init(stars: stars), at: now)
        }
        guard !pushes.isEmpty else { return }
        store.update(profile: profile) { d in pushes.forEach { d.queue($0) } }
        await pushPending(profile: profile, isGuest: isGuest, now: now)
    }

    /// The stars the first of `services` with a score has for a series.
    public func stars(of ref: SeriesRef, on services: Set<TrackerService>, profile: UUID, isGuest: Bool) async -> Int? {
        let links = store.data(profile: profile).links(for: ref)
        for service in TrackerService.allCases where services.contains(service) {
            guard let link = links[service], let client = await client(service, profile: profile, isGuest: isGuest) else { continue }
            if let stars = try? await client.stars(mediaID: link.mediaID) { return stars }
        }
        return nil
    }

    public struct PushReport: Equatable, Sendable {
        public var sent = 0
        public var failed = 0
        public var signedOut: Set<TrackerService> = []
    }

    /// Sends queued pushes, oldest first. A push that fails stays queued
    /// (for the app's backoff); a refused token marks that account and keeps
    /// its pushes for after signing in again.
    /// One run at a time: MangaUpdates makes a run wait, and an older
    /// chapter must not land after a newer one.
    @discardableResult
    public func pushPending(profile: UUID, isGuest: Bool, now: Date = Date()) async -> PushReport {
        let run = sentLock.withLock {
            let before = lastRun
            let run = Task {
                _ = await before?.value
                return await self.sendPending(profile: profile, isGuest: isGuest, now: now)
            }
            lastRun = run
            return run
        }
        return await run.value
    }

    private func sendPending(profile: UUID, isGuest: Bool, now: Date) async -> PushReport {
        var report = PushReport()
        guard !isGuest else { return report }
        let data = store.data(profile: profile)
        var clients: [TrackerService: TrackerClient] = [:]
        for push in data.pending.sorted(by: { $0.at < $1.at }) {
            guard !report.signedOut.contains(push.service) else { continue }
            let client: TrackerClient
            if let c = clients[push.service] { client = c } else {
                guard let c = await self.client(push.service, profile: profile, isGuest: isGuest, now: now) else {
                    report.failed += 1
                    continue
                }
                clients[push.service] = c
                client = c
            }
            let link = data.links[push.seriesKey]?[push.service.rawValue]
            do {
                if !push.target.isEmpty {
                    try await client.push(push.target, mediaID: push.mediaID,
                                          totalChapters: link?.totalChapters, totalVolumes: link?.totalVolumes)
                }
                if let stars = push.target.stars { try await client.rate(stars, mediaID: push.mediaID) }
                store.update(profile: profile) { $0.clear(push) }
                recordSent(push.target, sentKey(profile, push.service, push.seriesKey, push.mediaID))
                report.sent += 1
            } catch TrackerError.signInRequired {
                markSignedOut(push.service, profile: profile)
                report.signedOut.insert(push.service)
                report.failed += 1
            } catch MangaError.notFound {
                // The entry is gone from the tracker: nothing to update.
                store.update(profile: profile) { $0.clear(push) }
            } catch {
                report.failed += 1
            }
        }
        return report
    }
}
