import SwiftUI
import MangaCore

/// Settings → Forgot Parental PIN?: there's no admin profile to unlock it,
/// so whoever resets it signs in with an administrator login for one of the
/// Kavita or Komga servers (`ParentalPINReset`), then chooses a new PIN.
/// Every profile's limits stay as they were. The login isn't saved.
struct ResetParentalPINView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isFoldHalf) private var isFoldHalf

    @State private var serverID: UUID?
    @State private var username = ""
    @State private var password = ""
    @State private var checking = false
    @State private var error: String?
    /// Open once an administrator's login was accepted; closes like a PIN
    /// screen when the app goes to the background.
    @State private var visit = PINVisit()

    private var servers: [ServerConfig] { model.servers.filter { ParentalPINReset.supports($0.kind) } }
    private var server: ServerConfig? { servers.first { $0.id == serverID } ?? servers.first }

    var body: some View {
        if visit.isOpen(hasPIN: model.hasParentalPIN, generation: model.lockGeneration) {
            // PINSetupView closes this screen once the new PIN is set. On the
            // right half of an open iPhone nothing is under it to go back to:
            // it asks for the login again.
            PINSetupView { pin, kind in
                guard model.setParentalPIN(pin, kind: kind) else { return false }
                if isFoldHalf { visit = PINVisit() }
                return true
            }
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            if let server {
                Section {
                    if servers.count > 1 {
                        SettingsPicker("Server", selection: Binding(get: { server.id }, set: { serverID = $0 }),
                                       options: servers.map(\.id), systemImage: "server.rack") { id in
                            servers.first { $0.id == id }?.name ?? ""
                        }
                        .accessibilityIdentifier("pinReset.server")
                    }
                    TextField(server.kind == .komga ? "Komga administrator email" : "Kavita administrator username",
                              text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("pinReset.username")
                        .settingsTextFieldRow()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .accessibilityIdentifier("pinReset.password")
                        .settingsTextFieldRow()
                } footer: {
                    SettingsFooter("Sign in as an administrator of \(server.name) to choose a new PIN. The login is only checked, not saved.")
                }
                Section {
                    Button {
                        Task { await check(server) }
                    } label: {
                        HStack {
                            Text("Sign In and Choose a New PIN")
                            if checking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(checking)
                    .accessibilityIdentifier("pinReset.signIn")
                } footer: {
                    if let error {
                        SettingsFooter(error).foregroundStyle(AppColor.errorText).accessibilityIdentifier("pinReset.error")
                    }
                }
            } else {
                Section {
                    Text("Resetting the parental PIN needs an administrator login for a Kavita or Komga server added here. Without one, the only way is to delete the app's data on this \(Platform.deviceName).")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("pinReset.noServer")
                }
            }
        }
        .settingsPage("Forgot Parental PIN", systemImage: "lock.trianglebadge.exclamationmark")
        .onChange(of: model.lockGeneration) { password = "" }
        .onAppear {
            // UI tests can't type on the tvOS keyboard reliably.
            if UITestingSeed.isUITesting, let login = UITestingSeed.value(after: "-pinResetLogin"),
               let colon = login.firstIndex(of: ":"), username.isEmpty {
                username = String(login[..<colon])
                password = String(login[login.index(after: colon)...])
            }
        }
    }

    private func check(_ server: ServerConfig) async {
        // Before the wait: an answer after the app was left opens nothing.
        let generation = model.lockGeneration
        checking = true
        error = nil
        defer { checking = false }
        do {
            try await model.verifyPINResetLogin(server: server, username: username, password: password)
            password = ""
            visit.open(generation: generation)
        } catch ParentalPINReset.Failure.notAdmin {
            error = "That login works, but it isn't an administrator on \(server.name)."
        } catch ParentalPINReset.Failure.wrongLogin {
            error = "Wrong username or password."
        } catch {
            self.error = "Couldn't reach \(server.name). Check that it's running and try again."
        }
    }
}
