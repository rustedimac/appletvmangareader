import Foundation
import MangaCore

extension GoogleDriveAccount {
    /// Nil in a build without `GOOGLE_CLIENT_ID` (docs/ICLOUD.md). UI tests
    /// show it with `-googleDrive out`, `in` or `ended`, in memory.
    static let shared: GoogleDriveAccount? = {
        guard UITestingSeed.isUITesting else {
            return GoogleDriveAccount(clientID: Bundle.main.object(forInfoDictionaryKey: "GOOGLE_CLIENT_ID") as? String,
                                      store: KeychainKeyValueStore(service: "com.rustedimac.MangaReader.googleDrive"))
        }
        guard let seed = UITestingSeed.value(after: "-googleDrive") else { return nil }
        let account = seed == "out" ? nil : GoogleAccount(token: TrackerToken(accessToken: "ui-test", refreshToken: "ui-test"),
                                                          email: "reader@example.com", needsSignIn: seed == "ended")
        return GoogleDriveAccount(clientID: "ui-test.apps.googleusercontent.com", store: InMemoryKeyValueStore(), account: account)
    }()
}
