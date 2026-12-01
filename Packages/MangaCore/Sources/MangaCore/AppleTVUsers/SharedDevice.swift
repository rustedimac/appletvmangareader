import Foundation

/// Settings → Advanced → Shared Device on iPhone, iPad and Mac (docs/IOS.md,
/// "Profiles"). Off, the app is one person's: no "Who's reading?", no
/// Switch or Manage Profiles, no Guest and no "Only <name>" servers. On,
/// in-app profiles work as on an Apple TV without Apple TV users (a family
/// sharing one iPad).
///
/// It's a setting of this device, not of the library: it stays out of
/// `AppState`, so iCloud sync and backups never turn profiles on or off on
/// another device. Nothing is deleted when it's off: the profiles, their
/// progress and their settings are kept and come back when it's on again.
///
/// tvOS always has profiles (the Apple TV user, or in-app ones as the
/// fallback), so it never reads this.
public enum SharedDevice {
    /// Where the choice is saved on this device.
    public static let key = "mangareader.sharedDevice"

    /// The choice saved on this device, or, before anyone has chosen, on
    /// only when this device already has more than one profile (so an
    /// upgrade never hides someone's profile).
    public static func resolve(saved: Bool?, profileCount: Int) -> Bool {
        saved ?? (profileCount > 1)
    }

    public static func load(from store: KeyValueStore) -> Bool? {
        guard let data = store.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Bool.self, from: data)
    }

    public static func save(_ on: Bool, to store: KeyValueStore) {
        store.set(try? JSONEncoder().encode(on), forKey: key)
    }
}
