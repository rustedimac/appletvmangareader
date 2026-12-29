import Foundation

/// One saved setting value, as it appears in `ReaderSettings`' JSON.
public indirect enum SettingValue: Codable, Hashable, Sendable {
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([SettingValue])
    case object([String: SettingValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(Double.self) {
            self = .number(v)
        } else if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode([SettingValue].self) {
            self = .array(v)
        } else {
            self = .object(try c.decode([String: SettingValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

/// A series' own reader settings: only the settings changed for that
/// series (John, 2026-12-06, Q-O1s). Everything else follows the profile's
/// Default Reader Settings live, so changing a default reaches every series
/// that didn't change that setting itself. Reset to Default removes the
/// whole override (Q-O2s).
///
/// Saved as a JSON object with `ReaderSettings`' own keys (`"mode"`,
/// `"holdLookUp"`, `"picture": {"tint": …}`), holding only the keys the
/// series changed; nested settings (`picture`) keep only their changed
/// keys too. Builds before 2026-12-06 saved a full copy of every setting
/// here. That shape still decodes (it's an override that sets everything),
/// and `AppState.adoptSparseReaderOverrides()` trims it once to the
/// settings that differ from the profile default.
public struct ReaderSettingsOverride: Codable, Hashable, Sendable {
    /// Top-level `ReaderSettings` keys this series sets, with their values.
    public private(set) var fields: [String: SettingValue]

    public init(fields: [String: SettingValue] = [:]) {
        self.fields = fields
    }

    /// The settings in `settings` that differ from `base`.
    public init(differences settings: ReaderSettings, from base: ReaderSettings) {
        fields = Self.difference(Self.object(settings), Self.object(base))
    }

    /// Tolerant: a value this build can't read costs that one setting, never
    /// the series' other settings.
    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode([String: Lossy<SettingValue>].self)) ?? [:]
        fields = raw.compactMapValues(\.value)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(fields)
    }

    public var isEmpty: Bool { fields.isEmpty }

    /// One setting by its saved key; nil follows the default.
    public subscript(key: String) -> SettingValue? {
        get { fields[key] }
        set { fields[key] = newValue }
    }

    /// The series' own page layout, if it set one.
    public var layout: PageLayout? {
        guard case .string(let raw)? = fields["layout"] else { return nil }
        return PageLayout(rawValue: raw)
    }

    /// `base` with this series' settings on top.
    public func applied(to base: ReaderSettings) -> ReaderSettings {
        guard !fields.isEmpty else { return base }
        let merged = Self.merge(Self.object(base), fields)
        guard let data = try? JSONEncoder().encode(merged),
              let settings = try? JSONDecoder().decode(ReaderSettings.self, from: data) else { return base }
        return settings
    }

    /// Records an edit made while reading: every setting that differs
    /// between `old` and `new` takes `new`'s value, and settings the edit
    /// didn't touch stay as they were. Then any setting equal to `base`
    /// (what the series shows without an override) is dropped, so it
    /// follows the default again.
    ///
    /// Only what changed is recorded: a value that came from somewhere else
    /// in the session (the library's reading direction, the PDF rule, a
    /// Look Up language picked for this session) isn't saved unless the
    /// user changed it.
    ///
    /// `keepsLayout`: the page layout is dropped only by an edit that changes
    /// it. The Mac starts manga with a layout of its own, so one that equals the
    /// default here may still differ from the default there.
    public func recording(from old: ReaderSettings, to new: ReaderSettings, base: ReaderSettings,
                          keepsLayout: Bool = false) -> ReaderSettingsOverride {
        let changed = Self.difference(Self.object(new), Self.object(old))
        var copy = self
        copy.fields = Self.merge(fields, changed)
        return copy.pruned(against: base, keeping: keepsLayout && changed["layout"] == nil ? ["layout"] : [])
    }

    /// Without the settings that equal `base`'s, except `keeping`.
    public func pruned(against base: ReaderSettings, keeping: Set<String> = []) -> ReaderSettingsOverride {
        let baseObject = Self.object(base)
        var kept: [String: SettingValue] = [:]
        for (key, value) in fields {
            if keeping.contains(key) {
                kept[key] = value
            } else if let trimmed = Self.difference([key: value], baseObject)[key] {
                kept[key] = trimmed
            }
        }
        return ReaderSettingsOverride(fields: kept)
    }

    /// Settings every build before 2026-12-06 wrote into a series' copy.
    /// An override holding all of them is such a full copy.
    static let legacyKeys: Set<String> = [
        "mode", "direction", "layout", "firstPageAlone", "shiftPairing", "background",
        "webtoonWidth", "webtoonScrollStep",
    ]

    /// Settings whose value a full copy may have taken from the library's
    /// reading style or the PDF/EPUB left-to-right rule rather than the
    /// profile default (`AppState.defaultReaderSettings(for:profile:)`).
    /// Trimming keeps them, so a series reads the way it did before.
    static let seriesShapedKeys: Set<String> = ["mode", "direction"]

    /// Whether this is a full copy saved before overrides were sparse.
    public var isLegacyFullCopy: Bool { Self.legacyKeys.isSubset(of: fields.keys) }

    // MARK: JSON objects

    static func object(_ settings: ReaderSettings) -> [String: SettingValue] {
        guard let data = try? JSONEncoder().encode(settings),
              let object = try? JSONDecoder().decode([String: SettingValue].self, from: data) else { return [:] }
        return object
    }

    /// The keys of `a` whose values differ from `b`'s; nested objects keep
    /// only their differing keys.
    static func difference(_ a: [String: SettingValue], _ b: [String: SettingValue]) -> [String: SettingValue] {
        var out: [String: SettingValue] = [:]
        for (key, value) in a {
            switch (value, b[key]) {
            case let (.object(x), .object(y)?):
                let nested = difference(x, y)
                if !nested.isEmpty { out[key] = .object(nested) }
            case let (x, y?) where x == y:
                continue
            default:
                out[key] = value
            }
        }
        return out
    }

    /// `b`'s keys on top of `a`'s; nested objects merge key by key.
    static func merge(_ a: [String: SettingValue], _ b: [String: SettingValue]) -> [String: SettingValue] {
        var out = a
        for (key, value) in b {
            if case .object(let x)? = out[key], case .object(let y) = value {
                out[key] = .object(merge(x, y))
            } else {
                out[key] = value
            }
        }
        return out
    }
}
