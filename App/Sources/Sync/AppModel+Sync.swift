import Foundation
import MangaCore

extension AppModel {
    /// Applies changes from iCloud or a backup, then moves or deletes
    /// Keychain logins to match.
    @discardableResult
    func applySync(_ patch: SyncPatch) -> SyncApplyEffects {
        guard !patch.isEmpty, !isGuest else { return SyncApplyEffects() }
        let profilesBefore = state.profiles.map(\.id)
        if patch.changesNothingShown {
            update(quietly: true) { SyncMapper.apply(patch, to: &$0) }
            return SyncApplyEffects()
        }
        // Removes or replaces the profile that's reading?
        if !patch.remap.profiles.isEmpty || patch.records.contains(where: { $0.kind == .profile }) {
            var after = state
            _ = SyncMapper.apply(patch, to: &after)
            if after.activeProfile?.id != activeProfile.id { finishReading() }
        }
        var effects = SyncApplyEffects()
        update { effects = SyncMapper.apply(patch, to: &$0) }
        // Kept outside `AppState`: the places in books and On Deck.
        bookPositionStore.apply(patch.remap)
        onDeck.apply(patch.remap)
        effects.applyCredentials(to: secrets, servers: state.servers.map(\.id),
                                 profiles: Array(Set(profilesBefore + state.profiles.map(\.id))))
        // Removed on another device: their tokens, ink and downloads go too.
        for id in effects.removedProfileIDs { forgetDeviceData(profile: id) }
        for id in effects.removedServerIDs { forgetDeviceData(server: id) }
        resetClients()
        if !state.profiles.contains(where: { $0.id == activeProfile.id }), let first = state.profiles.first {
            update { $0.setActiveProfile(first.id) }
        }
        return effects
    }

    // MARK: Backup

    var appVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    func exportBackup() -> Data {
        #if os(iOS)
        let words = WordListModel.backupLists(profiles: savedState.profiles.map(\.id))
        #else
        let words: [UUID: WordList] = [:]
        #endif
        return MangaBackup.export(state: savedState, wordLists: words, appVersion: appVersion)
    }

    /// Restores (merges) a backup file, Word Lists included. Returns a
    /// summary for the person.
    func restoreBackup(_ data: Data) throws -> String {
        // Before `applySync`: the Word Lists need the same ids.
        let records = MangaBackup.withLocalIDs(try MangaBackup.parse(data), in: state)
        let patch = restorePatch(records)
        let effects = applySync(patch)
        var words = 0
        #if os(iOS)
        if !isGuest {
            words = WordListModel.shared.restore(MangaBackup.wordLists(in: records), moved: patch.remap.profiles, model: self)
        }
        #endif
        return MangaBackup.summary(effects, savedWords: words)
    }

    /// What restoring these backup records would change here.
    func restorePatch(_ records: [SyncRecord]) -> SyncPatch {
        MangaBackup.restorePatch(state: state, backup: records)
    }

    func applyRestore(_ patch: SyncPatch) -> String {
        MangaBackup.summary(applySync(patch))
    }
}
