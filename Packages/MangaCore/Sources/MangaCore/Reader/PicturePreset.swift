import Foundation

/// A named set of picture settings (Picture Presets). Applying one copies
/// its values; nothing stays linked to it. Built-in starters come first and
/// can't be deleted; a profile's own presets are saved in `ProfileData`.
public struct PicturePreset: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var picture: PictureSettings

    public init(id: String = UUID().uuidString, name: String, picture: PictureSettings) {
        self.id = id
        self.name = name
        self.picture = picture
    }

    private enum CodingKeys: String, CodingKey { case id, name, picture }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.tolerant(.name, default: "")
        picture = c.tolerant(.picture, default: .default)
    }

    /// The starters every profile has.
    public static let builtIn: [PicturePreset] = [
        PicturePreset(id: "builtin-oldScan", name: "Old Scan",
                      picture: PictureSettings(tone: .whitenPaper, denoise: .low, sharpen: .low)),
        PicturePreset(id: "builtin-night", name: "Night",
                      picture: PictureSettings(color: .inverted, tint: .warm)),
    ]

    public var isBuiltIn: Bool { id.hasPrefix("builtin-") }

    /// `current` with this preset's values. `keepsBrightness`: iPhone and
    /// iPad have no Brightness row, so the value saved there for Apple TV
    /// stays as it is.
    public func applied(to current: PictureSettings, keepsBrightness: Bool) -> PictureSettings {
        var result = picture
        if keepsBrightness { result.brightness = current.brightness }
        return result
    }

    /// The first of `presets` that `current` matches, brightness left out
    /// where it isn't shown.
    public static func matching(_ current: PictureSettings, in presets: [PicturePreset],
                                ignoresBrightness: Bool) -> PicturePreset? {
        presets.first { $0.applied(to: current, keepsBrightness: ignoresBrightness) == current }
    }
}

public extension AppState {
    /// The built-in starters, then the profile's own presets.
    func picturePresets(profile: UUID) -> [PicturePreset] {
        PicturePreset.builtIn + (profileData[profile.uuidString]?.picturePresets ?? [])
    }

    /// Saves `picture` under `name`. A preset of the profile's own with the
    /// same name is replaced, so saving again updates it.
    mutating func savePicturePreset(name: String, picture: PictureSettings, profile: UUID) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        mutateData(profile) { data in
            if let i = data.picturePresets.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                data.picturePresets[i].picture = picture
            } else {
                data.picturePresets.append(PicturePreset(name: name, picture: picture))
            }
        }
    }

    /// Sets the profile's own presets to `presets` (Delete Preset); starters are left out.
    mutating func setPicturePresets(_ presets: [PicturePreset], profile: UUID) {
        mutateData(profile) { $0.picturePresets = presets.filter { !$0.isBuiltIn } }
    }
}
