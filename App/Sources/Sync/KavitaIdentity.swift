import UIKit
import MangaCore

/// This app and device as Kavita's reading history names them
/// (`KavitaClientIdentity`, docs/SERVERS.md).
enum KavitaIdentity {
    private static let deviceKey = "kavitaDeviceID"

    @MainActor
    static func current(defaults: UserDefaults = .standard) -> KavitaClientIdentity {
        let device = UIDevice.current
        let id = defaults.string(forKey: deviceKey) ?? {
            let new = UUID().uuidString
            defaults.set(new, forKey: deviceKey)
            return new
        }()
        let kind: String
        switch device.userInterfaceIdiom {
        case .tv: kind = "TV"
        case .pad: kind = "Tablet"
        case .phone: kind = "Mobile"
        default: kind = "Desktop"
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let screen = UIScreen.main.bounds.size
        return KavitaClientIdentity(version: version, kind: kind, screenWidth: Int(screen.width),
                                    screenHeight: Int(screen.height), deviceID: id)
    }
}
