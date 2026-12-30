import AuthenticationServices
import SwiftUI
import MangaCore

/// The Settings row that opens `ICloudSyncView`. It says when sync waits for
/// an answer there.
struct ICloudSyncLabel: View {
    @Environment(CloudSyncController.self) private var sync

    var body: some View {
        HStack {
            Label("Cloud Sync and Backup", panelImage: "icloud")
            if sync.needsAnswer {
                Spacer(minLength: Space.m)
                Text("Stopped").font(TextStyle.value).foregroundStyle(AppColor.errorText)
            }
        }
    }
}

extension View {
    /// Brings the row that says a restore worked into view: it comes last,
    /// behind the tab bar. A turn after the change, when the form has the row.
    func scrolls(_ proxy: ScrollViewProxy, to id: String, whenSet message: String?) -> some View {
        onChange(of: message) { _, new in
            guard new != nil else { return }
            DispatchQueue.main.async { withMotion { proxy.scrollTo(id, anchor: .center) } }
        }
    }

    /// Says why something failed, such as a restore.
    func failureAlert(_ title: String, _ problem: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem.wrappedValue ?? "")
        }
    }
}

/// Settings → Cloud Sync and Backup.
struct ICloudSyncView: View {
    @Environment(AppModel.self) private var model
    @Environment(CloudSyncController.self) private var sync
    @State private var confirmsDelete = false
    @State private var confirmsRestore = false
    @State private var restored: String?
    @State private var problem: String?
    @State private var signingIn = false
    @State private var confirmsSignOut = false
    @State private var signInProblem: String?
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        ScrollViewReader { proxy in form(proxy) }
    }

    private func form(_ proxy: ScrollViewProxy) -> some View {
        Form {
            Section {
                SettingsPicker("Sync With", selection: Binding(get: { sync.service }, set: { pick($0) }),
                               options: [nil] + sync.services.map(Optional.some), systemImage: "icloud") { $0?.title ?? "Off" }
                    .disabled(sync.services.isEmpty || signingIn)
                    .settingsRow("sync.service")
                if sync.service == .googleDrive, let account = sync.drive?.current {
                    LabeledContent("Google Account", value: account.email ?? "Signed in")
                        .accessibilityIdentifier("googleDrive.account")
                }
                if sync.phase != .off {
                    LabeledContent("Status") {
                        Text(statusText).foregroundStyle(statusColor)
                    }
                    .accessibilityIdentifier("icloud.status")
                }
                if sync.service == .googleDrive, sync.drive?.current?.needsSignIn != false { signInRow }
                if let last = sync.lastSyncAt {
                    LabeledContent("Last synced", value: last.formatted(date: .abbreviated, time: .shortened))
                        .accessibilityIdentifier("icloud.lastSync")
                }
                if let stopped = sync.stopped {
                    Button { sync.syncNow(missing: .putBack) } label: {
                        RowActionLabel("Put Back on This \(Platform.deviceName)", systemImage: "arrow.uturn.backward")
                    }
                    .accessibilityIdentifier("icloud.putBack")
                    Button(role: .destructive) { confirmsDelete = true } label: {
                        RowActionLabel("Delete on All Devices", systemImage: "trash")
                    }
                    .accessibilityIdentifier("icloud.deleteMissing")
                    .confirmDestructive("Delete \(stopped.missing) Items on All Devices?", isPresented: $confirmsDelete,
                                        action: "Delete", actionID: "icloud.confirmDelete",
                                        message: "They are already missing on this \(Platform.deviceName). This removes them from \(sync.service?.title ?? "the cloud") and your other devices too, and can't be undone.") {
                        sync.syncNow(missing: .delete)
                    }
                }
                if sync.phase == .dataDeleted {
                    Button { sync.uploadAgain() } label: {
                        RowActionLabel("Upload from This \(Platform.deviceName)", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("sync.uploadAgain")
                }
                if sync.service != nil, sync.phase != .noAccount, sync.phase != .dataDeleted {
                    Button("Sync Now") { sync.syncNow() }
                        .disabled(sync.phase == .syncing)
                        .settingsRow("icloud.syncNow")
                }
                if sync.service == .googleDrive, sync.drive?.current != nil {
                    Button("Sign Out", role: .destructive) { confirmsSignOut = true }
                        .settingsRow("googleDrive.signOut")
                        .confirmDestructive("Sign Out of Google Drive?", isPresented: $confirmsSignOut,
                                            action: "Sign Out", actionID: "googleDrive.confirmSignOut",
                                            message: "Sync stops here. Your data stays on this \(Platform.deviceName) and in Google Drive.") {
                            sync.signOutOfGoogleDrive()
                        }
                }
            } header: {
                SettingsHeader("Sync")
            } footer: {
                SettingsFooter(signInProblem ?? explanation)
                    .accessibilityIdentifier("icloud.explanation")
            }

            Section {
                Text("Profiles, server addresses, favorites, reading progress, library choices and reader settings.")
                    .macTextRow()
                Text("Logins and API keys stay on this \(Platform.isTV ? "Apple TV" : Platform.isMac ? "Mac" : "device"), and so does a server with a login or key in its address. Enter them once on each device.")
                    .macTextRow()
                    .foregroundStyle(.secondary)
            } header: {
                SettingsHeader("What Syncs")
            }

            Section {
                SettingsLink {
                    #if os(tvOS)
                    WiFiBackupView()
                    #else
                    FilesBackupView()
                    #endif
                } label: {
                    #if os(tvOS)
                    Label("Back Up and Restore over Wi‑Fi", panelImage: "arrow.up.arrow.down.circle")
                    #else
                    Label("Back Up and Restore", panelImage: "arrow.up.arrow.down.circle")
                    #endif
                }
                .settingsRow("icloud.backup")
                if let date = sync.backupDate {
                    Button {
                        restored = nil
                        confirmsRestore = true
                    } label: {
                        RowActionLabel("Restore from Before the First Sync", systemImage: "clock.arrow.circlepath")
                    }
                    .accessibilityIdentifier("icloud.restoreFirst")
                    .alert("Restore from Before the First Sync?", isPresented: $confirmsRestore) {
                        Button("Restore") { restore() }
                            .accessibilityIdentifier("icloud.confirmRestore")
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Saved on this \(Platform.deviceName) on \(date.formatted(date: .long, time: .shortened)). What's missing comes back, nothing is deleted, and settings come from the backup.")
                    }
                }
                if let restored {
                    Label(restored, panelImage: "checkmark.circle")
                        .accessibilityIdentifier("backup.restored")
                        .id(Self.restoredID)
                }
            } header: {
                SettingsHeader("Backup")
            } footer: {
                #if os(tvOS)
                SettingsFooter("Back up to a phone or computer on the same network, or restore from one.")
                #else
                SettingsFooter(Platform.isMac ? "Save a backup file, or restore one, including from the Apple TV."
                    : "Save a backup to Files, or restore one, including from the Apple TV.")
                #endif
            }
        }
        .scrolls(proxy, to: Self.restoredID, whenSet: restored)
        .failureAlert("Couldn't Restore", $problem)
        .settingsPage("Cloud Sync and Backup", systemImage: "icloud")
    }

    private func pick(_ service: SyncService?) {
        signInProblem = nil
        sync.choose(service)
    }

    private var signInRow: some View {
        Button { Task { await signIn() } } label: {
            HStack {
                RowActionLabel(sync.drive?.current == nil ? "Sign In to Google Drive" : "Sign In Again",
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

    private func signIn() async {
        guard let attempt = sync.drive?.beginSignIn() else { return }
        signInProblem = nil
        signingIn = true
        defer { signingIn = false }
        do {
            // On Apple TV the system hands the page to an iPhone nearby.
            let callback = try await webAuthenticationSession.authenticate(
                using: attempt.url, callback: .customScheme(attempt.callbackScheme), additionalHeaderFields: [:])
            try await sync.finishSignIn(attempt, callback: callback)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Closed the page: nothing to say.
        } catch {
            signInProblem = ConnectionErrorText.message(for: error)
        }
    }

    private static let restoredID = "restored"

    private func restore() {
        do {
            restored = "Restored: " + (try model.restoreBackup(Data(contentsOf: CloudSyncController.backupURL)))
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Up to date green, Couldn't sync red, the rest grey (John, 2026-12-06).
    private var statusColor: Color {
        switch sync.phase {
        case .upToDate: return AppColor.successText
        case .failed, .stopped, .dataDeleted: return AppColor.errorText
        case .noAccount where sync.needsAnswer: return AppColor.errorText
        default: return .secondary
        }
    }

    private var statusText: String {
        switch sync.phase {
        case .notConfigured: return "Not set up in this build"
        case .off: return "Off"
        case .checking: return "Checking…"
        case .noAccount where sync.service == .googleDrive: return sync.needsAnswer ? "Signed out by Google" : "Not signed in"
        case .noAccount: return "No iCloud account"
        case .restricted: return "Restricted"
        case .syncing: return "Syncing…"
        case .upToDate: return "Up to date"
        case .waiting: return "Waiting"
        case .failed: return "Couldn't sync"
        case .stopped: return "Stopped"
        case .dataDeleted: return "Data deleted"
        }
    }

    private var explanation: String {
        switch sync.phase {
        case .notConfigured:
            return "This copy of the app can't sync. Use Backup below instead."
        case .off:
            return "Pick the same service on all your devices."
        case .noAccount where sync.service == .googleDrive:
            if sync.needsAnswer { return "Sign in again to keep syncing. Nothing here is lost." }
            return Platform.isTV ? "You sign in on an iPhone nearby. It covers every profile here."
                : "One sign-in covers every profile on this \(Platform.deviceName)."
        case .noAccount:
            return Platform.isTV ? "Sign in to iCloud in the Apple TV's Settings app under Users and Accounts." : "Sign in to iCloud in \(Platform.isMac ? "System Settings" : "the Settings app")."
        case .restricted:
            return "iCloud is restricted on this \(Platform.deviceName), for example by Screen Time."
        case .waiting(let message), .failed(let message):
            return message
        case .stopped(let stopped):
            return "\(stopped.missing) of \(stopped.total) synced items are missing on this \(Platform.deviceName), so nothing was changed. Put them back, or delete them everywhere if you removed them."
        case .dataDeleted:
            return "The synced data was deleted from Google Drive. This \(Platform.deviceName) still has its own."
        case _ where sync.service == .googleDrive:
            return "Keeps everything below the same on all devices with this Google account."
        default:
            return "Keeps everything below the same on every device signed in to your iCloud account.\(Platform.isTV ? " Each Apple TV user syncs with their own iCloud account." : "")"
        }
    }
}
