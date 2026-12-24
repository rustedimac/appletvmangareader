import AuthenticationServices
import SwiftUI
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

/// Google Drive on Settings → iCloud Sync and Backup: signing in and out.
struct GoogleDriveSection: View {
    let drive: GoogleDriveAccount
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var signingIn = false
    @State private var confirmsSignOut = false
    @State private var problem: String?

    var body: some View {
        Section {
            if let account = drive.current {
                LabeledContent("Signed In As", value: account.email ?? "Google Account")
                    .accessibilityIdentifier("googleDrive.account")
                if account.needsSignIn {
                    LabeledContent("Status") { Text("Signed out by Google").foregroundStyle(AppColor.errorText) }
                        .accessibilityIdentifier("googleDrive.status")
                }
            }
            if drive.current?.needsSignIn != false {
                Button { Task { await signIn() } } label: {
                    HStack {
                        RowActionLabel(drive.current == nil ? "Sign In to Google Drive" : "Sign In Again",
                                       systemImage: "person.crop.circle.badge.checkmark")
                        if signingIn {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(signingIn)
                .accessibilityIdentifier("googleDrive.signIn")
            }
            if drive.current != nil {
                Button("Sign Out", role: .destructive) { confirmsSignOut = true }
                    .accessibilityIdentifier("googleDrive.signOut")
                    .confirmDestructive("Sign Out of Google Drive?", isPresented: $confirmsSignOut,
                                        action: "Sign Out", actionID: "googleDrive.confirmSignOut",
                                        message: "Your data stays on this \(Platform.deviceName) and in Google Drive.") {
                        drive.signOut()
                    }
            }
        } header: {
            SettingsHeader("Google Drive")
        } footer: {
            SettingsFooter(problem ?? (Platform.isTV
                ? "You sign in on an iPhone or iPad nearby. It covers every profile here."
                : "One sign-in covers every profile on this \(Platform.deviceName)."))
                .accessibilityIdentifier("googleDrive.footer")
        }
    }

    private func signIn() async {
        let attempt = drive.beginSignIn()
        problem = nil
        signingIn = true
        defer { signingIn = false }
        do {
            // On Apple TV the system hands the page to an iPhone or iPad.
            let callback = try await webAuthenticationSession.authenticate(
                using: attempt.url, callback: .customScheme(attempt.callbackScheme), additionalHeaderFields: [:])
            try await drive.finish(attempt, callback: callback)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Closed the page: nothing to say.
        } catch {
            problem = ConnectionErrorText.message(for: error)
        }
    }
}
