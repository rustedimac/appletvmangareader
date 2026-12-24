import SwiftUI
import MangaCore

/// The Settings row that opens `ICloudSyncView`. It says when sync waits for
/// an answer there.
struct ICloudSyncLabel: View {
    @Environment(CloudSyncController.self) private var sync

    var body: some View {
        HStack {
            Label("iCloud Sync and Backup", panelImage: "icloud")
            if sync.stopped != nil {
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
            DispatchQueue.main.async { withAnimation { proxy.scrollTo(id, anchor: .center) } }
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

/// Settings → iCloud Sync and Backup.
struct ICloudSyncView: View {
    @Environment(AppModel.self) private var model
    @Environment(CloudSyncController.self) private var sync
    @State private var confirmsDelete = false
    @State private var confirmsRestore = false
    @State private var restored: String?
    @State private var problem: String?

    private var isOn: Binding<Bool> {
        Binding(get: { sync.isAvailableInBuild && sync.isEnabled },
                set: { sync.isEnabled = $0 })
    }

    var body: some View {
        ScrollViewReader { proxy in form(proxy) }
    }

    private func form(_ proxy: ScrollViewProxy) -> some View {
        Form {
            Section {
                Toggle("Sync with iCloud", isOn: isOn)
                    .disabled(!sync.isAvailableInBuild)
                    .accessibilityIdentifier("icloud.toggle")
                LabeledContent("Status") {
                    Text(statusText).foregroundStyle(statusColor)
                }
                    .accessibilityIdentifier("icloud.status")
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
                                        message: "They are already missing on this \(Platform.deviceName). This removes them from iCloud and your other devices too, and can't be undone.") {
                        sync.syncNow(missing: .delete)
                    }
                }
                if sync.isAvailableInBuild && sync.isEnabled {
                    Button("Sync Now") { sync.syncNow() }
                        .disabled(sync.phase == .syncing)
                        .accessibilityIdentifier("icloud.syncNow")
                }
            } header: {
                SettingsHeader("iCloud")
            } footer: {
                SettingsFooter(explanation)
                    .accessibilityIdentifier("icloud.explanation")
            }

            if let drive = GoogleDriveAccount.shared { GoogleDriveSection(drive: drive) }

            Section {
                Text("Profiles, server addresses, favorites, reading progress, library choices and reader settings.")
                Text("Logins and API keys stay on this \(Platform.isTV ? "Apple TV" : "device"), and so does a server with a login or key in its address. Enter them once on each device.")
                    .foregroundStyle(.secondary)
            } header: {
                SettingsHeader("What Syncs")
            }

            Section {
                NavigationLink {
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
                .accessibilityIdentifier("icloud.backup")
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
                SettingsFooter("Save a backup to Files, or restore one, including from the Apple TV.")
                #endif
            }
        }
        .scrolls(proxy, to: Self.restoredID, whenSet: restored)
        .failureAlert("Couldn't Restore", $problem)
        .settingsPage("iCloud Sync and Backup", systemImage: "icloud")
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
        case .failed, .stopped: return AppColor.errorText
        default: return .secondary
        }
    }

    private var statusText: String {
        switch sync.phase {
        case .notConfigured: return "Not set up in this build"
        case .off: return "Off"
        case .checking: return "Checking…"
        case .noAccount: return "No iCloud account"
        case .restricted: return "Restricted"
        case .syncing: return "Syncing…"
        case .upToDate: return "Up to date"
        case .waiting: return "Waiting"
        case .failed: return "Couldn't sync"
        case .stopped: return "Stopped"
        }
    }

    private var explanation: String {
        switch sync.phase {
        case .notConfigured:
            return "This copy of the app isn't signed with iCloud turned on, so sync is off. It needs an Apple Developer Program membership; until then, use Wi‑Fi backup below."
        case .noAccount:
            return Platform.isTV ? "Sign in to iCloud in the Apple TV's Settings app under Users and Accounts." : "Sign in to iCloud in the Settings app."
        case .restricted:
            return "iCloud is restricted on this \(Platform.deviceName), for example by Screen Time."
        case .waiting(let message), .failed(let message):
            return message
        case .stopped(let stopped):
            return "\(stopped.missing) of \(stopped.total) synced items are missing on this \(Platform.deviceName), so nothing was changed. Put them back, or delete them everywhere if you removed them."
        default:
            return "Keeps everything below the same on every device signed in to your iCloud account.\(Platform.isTV ? " Each Apple TV user syncs with their own iCloud account." : "")"
        }
    }
}
