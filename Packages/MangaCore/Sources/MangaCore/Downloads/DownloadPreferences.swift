import Foundation

/// A profile's download settings (docs/DOWNLOADS.md §2): Remove After
/// Reading's default and per-series overrides, like reader settings'
/// `defaultReaderSettings` / `readerOverrides`. Saved in `ProfileData`.
public struct DownloadPreferences: Codable, Hashable, Sendable {
    /// Nil: `RemoveAfterReading.default` (Off).
    public var removeAfterReading: RemoveAfterReading?
    /// Per-series choices, keyed by `SeriesRef.storageKey`.
    public var removeAfterReadingOverrides: [String: RemoveAfterReading]

    public init(removeAfterReading: RemoveAfterReading? = nil,
                removeAfterReadingOverrides: [String: RemoveAfterReading] = [:]) {
        self.removeAfterReading = removeAfterReading
        self.removeAfterReadingOverrides = removeAfterReadingOverrides
    }

    enum CodingKeys: String, CodingKey { case removeAfterReading, removeAfterReadingOverrides }

    /// Tolerant (docs/UPGRADE_SAFETY.md): a value from a newer build reads
    /// as the default; an override this build doesn't know is dropped, so
    /// that series follows the profile default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        removeAfterReading = c.tolerant(.removeAfterReading)
        removeAfterReadingOverrides = c.tolerantDictionary(.removeAfterReadingOverrides)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(removeAfterReading, forKey: .removeAfterReading)
        if !removeAfterReadingOverrides.isEmpty {
            try c.encode(removeAfterReadingOverrides, forKey: .removeAfterReadingOverrides)
        }
    }

    public var isEmpty: Bool { removeAfterReading == nil && removeAfterReadingOverrides.isEmpty }
}

/// Remove After Reading for one series: its own choice or the profile's
/// default, and which it is (for "Default (Off)" on the series page).
public struct RemoveAfterReadingChoice: Equatable, Sendable {
    public var value: RemoveAfterReading
    public var isOverride: Bool
    public var profileDefault: RemoveAfterReading

    /// "Remove After Reading: Default (Off)" or "…: 1 Day After".
    public var menuTitle: String {
        "Remove After Reading: " + (isOverride ? value.title : "Default (\(profileDefault.title))")
    }
}

public extension AppState {
    func removeAfterReadingDefault(profile: UUID) -> RemoveAfterReading {
        profileData[profile.uuidString]?.downloads?.removeAfterReading ?? .default
    }

    func removeAfterReading(for ref: SeriesRef, profile: UUID) -> RemoveAfterReadingChoice {
        let prefs = profileData[profile.uuidString]?.downloads
        let fallback = prefs?.removeAfterReading ?? .default
        if let own = prefs?.removeAfterReadingOverrides[ref.storageKey] {
            return RemoveAfterReadingChoice(value: own, isOverride: true, profileDefault: fallback)
        }
        return RemoveAfterReadingChoice(value: fallback, isOverride: false, profileDefault: fallback)
    }

    mutating func setRemoveAfterReadingDefault(_ value: RemoveAfterReading, profile: UUID) {
        mutateDownloads(profile) { $0.removeAfterReading = value == .default ? nil : value }
    }

    /// Nil resets the series to the profile default.
    mutating func setRemoveAfterReading(_ value: RemoveAfterReading?, for ref: SeriesRef, profile: UUID) {
        mutateDownloads(profile) { $0.removeAfterReadingOverrides[ref.storageKey] = value }
    }

    private mutating func mutateDownloads(_ profile: UUID, _ change: (inout DownloadPreferences) -> Void) {
        var data = profileData[profile.uuidString] ?? ProfileData()
        var prefs = data.downloads ?? DownloadPreferences()
        change(&prefs)
        data.downloads = prefs.isEmpty ? nil : prefs
        profileData[profile.uuidString] = data
    }
}

/// Which downloads Remove After Reading deletes now (docs/DOWNLOADS.md §2).
/// Each profile's rule only removes that profile as an owner; the files go
/// when no owner is left (`DownloadIndex.remove`).
public enum DownloadRemoval {
    /// `profile`'s complete downloads that it finished reading long enough
    /// ago for its rule (`rule` gives the series' Remove After Reading).
    public static func due(in index: DownloadIndex, profile: UUID,
                           rule: (SeriesRef) -> RemoveAfterReading, now: Date = Date()) -> [DownloadKey] {
        index.entries(for: profile).filter { entry in
            rule(entry.key.seriesRef).shouldRemove(entry, finishedAt: entry.finishedAt(profile), now: now)
        }
        .map(\.key).sorted()
    }
}
