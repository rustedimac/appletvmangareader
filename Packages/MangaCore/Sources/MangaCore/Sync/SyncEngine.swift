import Foundation

/// Reads and changes the app's state for the engine. The app's version
/// hops to the main actor and saves through `AppModel.update`.
public struct SyncHost: Sendable {
    public var currentState: @Sendable () async -> AppState
    /// Throws `GuestIsReading` instead of dropping the patch.
    public var apply: @Sendable (SyncPatch) async throws -> SyncApplyEffects
    /// Saves a backup before this device's first sync changes anything. If
    /// it throws, nothing is synced.
    public var saveBackup: @Sendable () async throws -> Void

    public init(currentState: @escaping @Sendable () async -> AppState,
                apply: @escaping @Sendable (SyncPatch) async throws -> SyncApplyEffects,
                saveBackup: @escaping @Sendable () async throws -> Void) {
        self.currentState = currentState
        self.apply = apply
        self.saveBackup = saveBackup
    }
}

/// What this device last agreed with the cloud. Rebuildable: if it's lost
/// (tvOS may purge caches) the next sync is treated as a first sync, and
/// cloud values win over unchanged local ones.
public struct SyncLedger: Codable, Sendable, Equatable {
    public var changeToken: Data?
    public var accountID: String?
    public var zonePrepared = false
    /// The last version of each record both sides agree on.
    public var synced: [String: SyncRecord] = [:]
    /// Keys in `synced` to upload again as they are. Kept here, not in the
    /// journal: there can be hundreds, and the journal shares about 1 MB of
    /// UserDefaults with the app's state on Apple TV.
    public var resend: Set<String>?
    /// Keys in `synced` this device never applied: their server was kept here.
    public var skipped: Set<String>?

    public init() {}

    public var isFresh: Bool { changeToken == nil && synced.isEmpty }
}

/// Small, must-keep sync state: the device id and the offline queue of
/// changes not yet in the cloud.
public struct SyncJournal: Codable, Sendable, Equatable {
    public var deviceID: String
    public var pending: [String: SyncRecord] = [:]
    public var lastSuccessAt: Date?
    public var lastError: String?

    public init(deviceID: String = UUID().uuidString) {
        self.deviceID = deviceID
    }

    private enum CodingKeys: String, CodingKey { case deviceID, pending, lastSuccessAt, lastError }

    /// The queue holds changes that exist nowhere else: a record that can't
    /// be read is skipped, never the queue.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try c.decode(String.self, forKey: .deviceID)
        pending = c.tolerantDictionary(.pending)
        lastSuccessAt = c.tolerant(.lastSuccessAt)
        lastError = c.tolerant(.lastError)
    }
}

public protocol SyncPersistence: Sendable {
    func loadLedger() -> SyncLedger
    func saveLedger(_ ledger: SyncLedger)
    func loadJournal() -> SyncJournal?
    func saveJournal(_ journal: SyncJournal)
}

/// The ledger goes in a file (it can be large); the journal goes in the
/// `KeyValueStore` beside `AppState`, because the offline queue must
/// survive. iPhone and iPad keep the file in Application Support, not
/// Caches: the system empties Caches when storage runs low, and a device
/// without its ledger syncs as if new, so cloud values win over edits made
/// here since the last sync.
/// shortcut: tvOS lets apps write only to Caches, so there the ledger can
/// still be purged; move it to the cloud or the key-value store if that
/// shows up in practice.
public final class DefaultSyncPersistence: SyncPersistence, @unchecked Sendable {
    public static let journalKey = "mangareader.sync.journal.v1"
    let ledgerURL: URL
    /// Where builds before 2026-12-12 kept it (Caches); read when
    /// `ledgerURL` has none, removed once the new file is written.
    let oldLedgerURL: URL
    let keyValue: KeyValueStore

    public init(keyValue: KeyValueStore, ledgerURL: URL? = nil, oldLedgerURL: URL? = nil) {
        self.keyValue = keyValue
        let file = "iCloudSyncLedger.json"
        #if os(tvOS)
        let home = FileManager.SearchPathDirectory.cachesDirectory
        #else
        let home = FileManager.SearchPathDirectory.applicationSupportDirectory
        #endif
        self.ledgerURL = ledgerURL ?? FileManager.default.urls(for: home, in: .userDomainMask)[0]
            .appendingPathComponent(file)
        self.oldLedgerURL = oldLedgerURL ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(file)
    }

    public func loadLedger() -> SyncLedger {
        let data = (try? Data(contentsOf: ledgerURL)) ?? (try? Data(contentsOf: oldLedgerURL))
        return data.flatMap { try? JSONDecoder().decode(SyncLedger.self, from: $0) } ?? SyncLedger()
    }

    public func saveLedger(_ ledger: SyncLedger) {
        try? FileManager.default.createDirectory(at: ledgerURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? JSONEncoder().encode(ledger).write(to: ledgerURL, options: .atomic)) != nil,
              oldLedgerURL.standardizedFileURL != ledgerURL.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: oldLedgerURL)
    }

    public func loadJournal() -> SyncJournal? {
        keyValue.data(forKey: Self.journalKey).flatMap { try? JSONDecoder().decode(SyncJournal.self, from: $0) }
    }

    public func saveJournal(_ journal: SyncJournal) {
        keyValue.set(try? JSONEncoder().encode(journal), forKey: Self.journalKey)
    }
}

public final class InMemorySyncPersistence: SyncPersistence, @unchecked Sendable {
    private let lock = NSLock()
    public var ledger = SyncLedger()
    public var journal: SyncJournal?

    public init() {}

    public func loadLedger() -> SyncLedger { lock.lock(); defer { lock.unlock() }; return ledger }
    public func saveLedger(_ ledger: SyncLedger) { lock.lock(); defer { lock.unlock() }; self.ledger = ledger }
    public func loadJournal() -> SyncJournal? { lock.lock(); defer { lock.unlock() }; return journal }
    public func saveJournal(_ journal: SyncJournal) { lock.lock(); defer { lock.unlock() }; self.journal = journal }
}

public struct SyncReport: Sendable, Equatable {
    public var status: SyncAccountStatus
    /// Records written into local state.
    public var downloaded = 0
    public var uploaded = 0
    public var conflicts = 0
    /// Changes still waiting to upload (offline queue).
    public var pending = 0
    public var effects = SyncApplyEffects()

    public init(status: SyncAccountStatus) {
        self.status = status
    }
}

/// What to do about many things missing on this device at once: it may have
/// lost its data, or the person removed them.
public enum MissingRecords: Sendable {
    /// Stop with `SyncStopped`.
    case ask
    /// Delete them everywhere.
    case delete
    /// Bring them back from what this device last synced.
    case putBack
}

/// Nothing was changed: this sync would have deleted `missing` of the
/// `total` things this device last synced.
public struct SyncStopped: Error, Equatable, Sendable {
    public var missing: Int
    public var total: Int
}

/// A guest session started during the sync: nothing can be changed here now.
public struct GuestIsReading: Error {
    public init() {}
}

/// Two-way sync between `AppState` and a `SyncStore`.
///
/// Each run: fetch what changed in the cloud, work out what changed here
/// since the last run (by comparing with the ledger), merge per record,
/// apply the cloud's side locally, then upload this device's side. A save
/// that races another device comes back as a conflict, is merged with the
/// newer cloud version and saved again. Anything that can't be uploaded
/// stays in the journal's offline queue with its original timestamp.
public actor SyncEngine {
    let store: SyncStore
    let persistence: SyncPersistence
    let now: @Sendable () -> Date
    private(set) var ledger: SyncLedger
    private(set) var journal: SyncJournal

    public init(store: SyncStore, persistence: SyncPersistence, now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.persistence = persistence
        self.now = now
        ledger = persistence.loadLedger()
        if let j = persistence.loadJournal() {
            journal = j
            // Covers are kept without `apiKey`. A record that held one goes
            // up again, with its own date, so a newer change elsewhere still
            // wins.
            let synced = ledger.synced.compactMapValues(\.withoutCoverKeys)
            if !synced.isEmpty {
                ledger.synced.merge(synced) { _, clean in clean }
                ledger.resend = (ledger.resend ?? []).union(synced.keys)
                persistence.saveLedger(ledger)
            }
            let queued = j.pending.compactMapValues(\.withoutCoverKeys)
            if !queued.isEmpty {
                journal.pending.merge(queued) { _, clean in clean }
                persistence.saveJournal(journal)
            }
        } else {
            journal = SyncJournal()
            persistence.saveJournal(journal)
        }
    }

    public var lastSuccessAt: Date? { journal.lastSuccessAt }
    public var lastError: String? { journal.lastError }
    public var pendingCount: Int { (ledger.resend ?? []).union(journal.pending.keys).count }
    public var deviceID: String { journal.deviceID }

    public func accountStatus() async -> SyncAccountStatus {
        (try? await store.accountStatus()) ?? .unknown
    }

    /// Forgets what was synced, so the next run is a first sync again.
    public func resetLedger() async {
        ledger = SyncLedger()
        persist()
        await store.reset()
    }

    /// Every sign-in to a store that keeps a file per device starts with this.
    /// A backup or a phone-to-phone copy brings the old device's ID along, and
    /// two devices with one ID would write over each other's file. The next run
    /// is a first sync; changes still waiting go up with it. The reading log gets
    /// a new id too, or two devices would write over each other's day. Not during
    /// a sync.
    public func startAsNewDevice(host: SyncHost) async throws {
        _ = try await host.apply(SyncPatch(renewsReadingLog: true))
        let account = ledger.accountID, pending = journal.pending
        ledger = SyncLedger()
        ledger.accountID = account // so another account never gets `pending`
        journal = SyncJournal()
        journal.pending = pending
        persist()
        await store.startAsNewDevice(journal.deviceID)
    }

    private func persist() {
        persistence.saveLedger(ledger)
        persistence.saveJournal(journal)
    }

    /// Both sides agree on `record`: nothing is left to send for it.
    private func settle(_ record: SyncRecord) {
        ledger.synced[record.key] = record
        ledger.resend?.remove(record.key)
        journal.pending[record.key] = nil
    }

    /// Queues a change made here until it's uploaded. A record that only
    /// goes up again is in the ledger already.
    private func enqueue(_ record: SyncRecord) {
        if ledger.synced[record.key] != record { journal.pending[record.key] = record }
    }

    @discardableResult
    public func sync(host: SyncHost, missing: MissingRecords = .ask) async throws -> SyncReport {
        do {
            let status = try await store.accountStatus()
            guard case .available(let userID) = status else {
                if status == .noAccount || status == .notConfigured { try await keepMarkTimes(false, host: host) }
                return SyncReport(status: status)
            }
            if let userID, let known = ledger.accountID, known != userID {
                // A different account: start over, and don't send the
                // previous account's queued changes to this one.
                ledger = SyncLedger()
                journal.pending = [:]
                journal.lastSuccessAt = nil
                await store.reset()
            }
            if let userID { ledger.accountID = userID }
            let report = try await run(host: host, status: status, missing: missing)
            journal.lastError = report.pending > 0 ? "\(report.pending) changes are waiting to upload." : nil
            if report.pending == 0 { journal.lastSuccessAt = now() }
            persist()
            return report
        } catch {
            if error as? SyncStoreError == .syncedDataDeleted { try? await keepMarkTimes(false, host: host) }
            journal.lastError = Self.describe(error, service: store.serviceName)
            persist()
            throw error
        }
    }

    private func keepMarkTimes(_ on: Bool, host: SyncHost) async throws {
        guard (await host.currentState().keepsMarkTimes ?? false) != on else { return }
        _ = try await host.apply(SyncPatch(keepsMarkTimes: on))
    }

    static func describe(_ error: Error, service: String) -> String {
        if let stopped = error as? SyncStopped {
            return "\(stopped.missing) of \(stopped.total) synced items are missing here. Nothing was changed."
        }
        if error is GuestIsReading { return "Sync goes on when the guest is done." }
        switch error as? SyncStoreError {
        case .network?: return "Can't reach \(service). Changes will upload when the connection is back."
        case .notSignedIn?: return "Not signed in to \(service)."
        case .quotaExceeded?: return "\(service) storage is full."
        case .tokenExpired?, .zoneMissing?: return "\(service) data was reset. Sync will start over."
        case .syncedDataDeleted?: return DeviceName.words("The synced data was deleted from \(service). Sync is off on this device.")
        case .other(let message)?: return message
        case nil: return error.localizedDescription
        }
    }

    private func run(host: SyncHost, status: SyncAccountStatus, missing: MissingRecords) async throws -> SyncReport {
        var report = SyncReport(status: status)
        if !ledger.zonePrepared {
            try await store.prepare()
            ledger.zonePrepared = true
            persist()
        }
        let joining = ledger.isFresh

        // 1. What changed in the cloud.
        var versions: [String: [SyncRecord]] = [:]
        var correction: TimeInterval = 0
        var token = ledger.changeToken
        var restarts = 0
        while true {
            do {
                let asked = now()
                let batch = try await store.fetchChanges(since: token)
                for r in batch.records { versions[r.key, default: []].append(r) }
                // The server answered somewhere between `asked` and now: a slow
                // download doesn't make the clock wrong.
                correction = SyncMerge.clockCorrection(device: min(max(batch.serverTime ?? asked, asked), now()), server: batch.serverTime)
                token = batch.token
                if !batch.moreComing { break }
            } catch SyncStoreError.tokenExpired where restarts < 2 {
                restarts += 1
                token = nil
                versions = [:]
            } catch SyncStoreError.zoneMissing where restarts < 2 {
                restarts += 1
                try await store.prepare()
                token = nil
                versions = [:]
                ledger.synced = [:] // the cloud is empty: upload everything again
            }
        }
        var remote = versions.compactMapValues { SyncMerge.merge($0) }

        // 2. A device joining sync adopts the cloud's ids for servers and
        // profiles it already has.
        var state = await host.currentState()
        if joining {
            // Not when only the ledger was lost: the backup from before the
            // first sync stays.
            if journal.lastSuccessAt == nil { try await host.saveBackup() }
            let remap = SyncRemap.matching(incoming: Array(remote.values), local: state)
            if !remap.isEmpty {
                report.effects.add(try await host.apply(SyncPatch(remap: remap)))
                state = await host.currentState()
            }
        }

        try await keepMarkTimes(true, host: host)

        // What was skipped is news once its server isn't kept here anymore.
        var arriving: Set<String> = []
        let skipped = ledger.skipped ?? []
        if !skipped.isEmpty {
            let kept = state.serversKeptOnThisDevice.map(\.uuidString), here = state.servers.map(\.id.uuidString)
            // Another device removed the server, but it's still in use here: it
            // goes up again with everything here, and those deletions don't count.
            let removed = here.filter { ledger.synced[SyncRecord.key(.server, $0)]?.isDeleted == true }
            arriving = skipped.filter { key in
                here.contains(where: key.contains) && !kept.contains(where: key.contains)
                    && !(ledger.synced[key]?.isDeleted == true && removed.contains(where: key.contains))
            }
            for key in arriving {
                if let record = ledger.synced[key] { versions[key, default: []].append(record) }
                remote[key] = SyncMerge.merge(versions[key] ?? [])
            }
        }

        // 3. What changed here, and the merge.
        let reference = ledger.synced.filter { !arriving.contains($0.key) }.merging(journal.pending) { _, pending in pending }
        var local = SyncMerge.localRecords(state: state, reference: reference, deviceID: journal.deviceID,
                                           now: now() + correction, correction: correction, joining: joining, arriving: arriving)
        let live = reference.values.filter { !$0.isDeleted }
        let allGone = live.filter { local[$0.key]?.isDeleted == true }
        // What another device deleted as well is settled. It still counts, so
        // the question doesn't go away unanswered.
        let gone = allGone.filter { remote[$0.key]?.isDeleted != true }
        if !gone.isEmpty, missing != .delete, missing == .putBack || allGone.count > 20 && allGone.count * 4 > live.count {
            guard missing == .putBack else { throw SyncStopped(missing: gone.count, total: live.count) }
            // A profile or server made again since takes its old id first, so
            // what was read under the new one is merged, not replaced.
            let known = live.filter { remote[$0.key]?.isDeleted != true }
            let remap = SyncRemap.matching(incoming: known, local: state)
            if !remap.isEmpty {
                report.effects.add(try await host.apply(SyncPatch(remap: remap)))
                state = await host.currentState()
            }
            let back = MangaBackup.merged(gone, into: state, deviceID: journal.deviceID, now: now() + correction)
            report.effects.add(try await host.apply(SyncPatch(records: back)))
            state = await host.currentState()
            let servers = gone.filter { $0.kind == .server }.compactMap { UUID(uuidString: $0.id) }
            let more = SyncMapper.puttingBack(servers, asIn: live, into: state)
            if !more.isEmpty { report.effects.add(try await host.apply(SyncPatch(records: more))) }
            state = await host.currentState()
            local = SyncMerge.localRecords(state: state, reference: reference, deviceID: journal.deviceID,
                                           now: now() + correction, correction: correction, joining: joining, arriving: arriving)
        }
        // After the question: a stopped sync must not move a place each time.
        if correction != 0 {
            let places = SyncMerge.correctedPlaces(state: state, reference: reference, deviceID: journal.deviceID,
                                                   correction: correction, deviceNow: now(), joining: joining)
            if !places.isEmpty {
                _ = try await host.apply(SyncPatch(records: places))
                state = await host.currentState()
                local = SyncMerge.localRecords(state: state, reference: reference, deviceID: journal.deviceID,
                                               now: now() + correction, correction: correction, joining: joining, arriving: arriving)
            }
        }
        // Not before the question: a stopped sync must not forget them.
        var agreed = (ledger, journal)
        for key in arriving { ledger.synced[key] = nil }
        // Copies an older build uploaded never replace what stays here, and
        // what it queued is never sent.
        let keptHere = state.serversKeptOnThisDevice.map(\.uuidString)
        ledger.skipped = skipped.filter { key in keptHere.contains(where: key.contains) }
        journal.pending = journal.pending.filter { key, _ in !keptHere.contains(where: key.contains) }
        // `local` leaves out records this build can't read: those are never sent.
        ledger.resend?.formIntersection(local.keys)
        let dirty = Set(local.compactMap { key, record in
            ledger.synced[key].map { SyncMerge.sameContent($0, record) } == true ? nil : key
        }).union(ledger.resend ?? [])

        var toApply: [SyncRecord] = []
        var toUpload: [String: SyncRecord] = [:]
        for key in Set(remote.keys).union(dirty) {
            let l = local[key], r = remote[key], all = versions[key] ?? []
            if let l, let r, dirty.contains(key) {
                // A value this device never synced, without a date of its
                // own, never beats what's already in the cloud.
                let merged = l.modifiedAt == .distantPast && l.kind != .progress ? r : SyncMerge.merge([l] + all) ?? l
                if !SyncMapper.samePayload(merged.kind, merged.payload, l.payload) { toApply.append(merged) }
                // Two copies that differ only by a saved cover key count as
                // the same content; the one without it still goes up.
                if SyncMerge.sameContent(merged, r), merged == r || r.withoutCoverKeys == nil {
                    settle(r)
                } else {
                    toUpload[key] = merged
                }
            } else if let r {
                if keptHere.contains(where: key.contains) {
                    // Not what this device sent itself.
                    if ledger.synced[key].map({ SyncMerge.sameContent($0, r) }) != true { ledger.skipped = (ledger.skipped ?? []).union([key]) }
                } else if SyncMapper.canRead(r), !(l == nil && r.isDeleted),
                   !SyncMapper.samePayload(r.kind, l?.payload, r.payload) {
                    toApply.append(r)
                }
                settle(r)
            } else if let l {
                toUpload[key] = l
            }
        }

        let markTimes = state.markTimes

        // 4. Cloud changes into local state; then queue this device's side
        // before trying to send it, so a failure loses nothing.
        if !toApply.isEmpty {
            report.effects.add(try await apply(toApply, host: host, orBackTo: agreed))
            report.downloaded += toApply.count
        }
        ledger.changeToken = token
        let stamp = SyncMerge.stamp(now() + correction)
        for (key, record) in toUpload {
            // Nothing in the cloud to defer to: this value is now the newest.
            var record = record
            if record.modifiedAt == .distantPast { record.modifiedAt = stamp }
            toUpload[key] = record
            enqueue(record)
        }
        persist()

        // 5. Upload, merging and retrying conflicts.
        var queue = toUpload
        var round = 0
        while !queue.isEmpty && round < 3 {
            round += 1
            var retry: [String: SyncRecord] = [:]
            let sorted = queue.values.sorted { $0.key < $1.key }
            for start in stride(from: 0, to: sorted.count, by: store.batchSize) {
                let chunk = Array(sorted[start...].prefix(store.batchSize))
                let results = try await store.save(chunk)
                agreed = (ledger, journal)
                var conflictApply: [SyncRecord] = []
                var uploaded: [String: SyncRecord] = [:]
                for record in chunk {
                    switch results[record.key] {
                    case .saved(let saved)?:
                        settle(saved)
                        report.uploaded += 1
                    case .conflict(let server)?:
                        report.conflicts += 1
                        let merged = SyncMerge.merge(record, server)
                        if SyncMapper.canRead(server),
                           !SyncMapper.samePayload(merged.kind, merged.payload, record.payload) {
                            conflictApply.append(merged)
                            uploaded[record.key] = record
                        }
                        // As in step 3.
                        if SyncMerge.sameContent(merged, server), merged == server || server.withoutCoverKeys == nil {
                            settle(server)
                        } else {
                            retry[record.key] = merged
                            enqueue(merged)
                        }
                    case .failed?, nil:
                        break // stays queued
                    }
                }
                // Before the next batch: if that one fails, the ledger already
                // says both sides agree on these.
                if !conflictApply.isEmpty {
                    let fresh = await freshened(conflictApply, snapshot: uploaded, host: host, correction: correction)
                    report.effects.add(try await apply(fresh, host: host, orBackTo: agreed))
                    report.downloaded += conflictApply.count
                }
                persist()
            }
            queue = retry
        }
        // Only now: a mark that didn't go up keeps its time for the next try.
        let sent = markTimes.filter { journal.pending[SyncRecord.key(.progress, $0.key)] == nil }
        if !sent.isEmpty { _ = try await host.apply(SyncPatch(sentMarkTimes: sent)) }
        report.pending = pendingCount
        return report
    }

    /// Without the change here, the ledger must not say both sides agree on
    /// it: the next sync would take the old value for a new edit.
    private func apply(_ records: [SyncRecord], host: SyncHost,
                       orBackTo agreed: (SyncLedger, SyncJournal)) async throws -> SyncApplyEffects {
        do {
            return try await host.apply(SyncPatch(records: records))
        } catch {
            (ledger, journal) = agreed
            throw error
        }
    }

    /// `records` merged again with this device's progress as it is now.
    /// The upload waits on the network after the local snapshot was taken,
    /// and reading goes on meanwhile: progress merged from that snapshot
    /// would undo it (a chapter finished during the upload, unread again).
    /// Anything newer here is uploaded by the next run. `snapshot` is what
    /// this device sent: changes since then are dated now.
    private func freshened(_ records: [SyncRecord], snapshot: [String: SyncRecord],
                           host: SyncHost, correction: TimeInterval) async -> [SyncRecord] {
        guard records.contains(where: { $0.kind == .progress }) else { return records }
        let reference = ledger.synced.merging(snapshot) { _, sent in sent }
        let current = SyncMerge.localRecords(state: await host.currentState(), reference: reference,
                                             deviceID: journal.deviceID, now: now() + correction,
                                             correction: correction, joining: false)
        return records.map { record in
            guard record.kind == .progress, let local = current[record.key] else { return record }
            return SyncMerge.merge(local, record)
        }
    }
}

private extension SyncRecord {
    /// Nil when its value holds no login key in a cover address.
    var withoutCoverKeys: SyncRecord? {
        guard let clean = payload?.withoutCoverKeys() else { return nil }
        var record = self
        record.payload = clean
        return record
    }
}

extension SyncApplyEffects {
    mutating func add(_ other: SyncApplyEffects) {
        credentialMoves += other.credentialMoves
        removedServerIDs.formUnion(other.removedServerIDs)
        removedProfileIDs.formUnion(other.removedProfileIDs)
        appliedCount.merge(other.appliedCount, uniquingKeysWith: +)
    }
}
