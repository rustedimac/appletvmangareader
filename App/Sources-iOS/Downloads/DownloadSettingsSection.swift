import SwiftUI
import MangaCore

/// Settings > Downloads (docs/DOWNLOADS.md §2): its own page, opened from
/// the row in the profile's reading settings, so the Settings root stays a
/// short list of pages and Servers isn't pushed below the fold. "This
/// Device": Download over Cellular, Storage Limit, the storage line and
/// Delete All Downloads (the storage is the device's). "For New Downloads":
/// Remove After Reading, Keep Next Chapters Downloaded and Auto-Download New Chapters,
/// the profile's defaults, which a series can change from its Download
/// menu. Guests don't see it.
struct DownloadSettingsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            DownloadSettingsSection()
        }
        .settingsPage("Downloads", systemImage: "arrow.down.circle")
    }
}

/// The Settings root's row for the Downloads page, with the space the
/// downloads use as its value.
struct DownloadSettingsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let downloads = model.downloads {
            NavigationLink {
                DownloadSettingsPage()
            } label: {
                HStack {
                    Label("Downloads", systemImage: "arrow.down.circle")
                    Spacer()
                    Text(DownloadSize.label(downloads.downloadedBytes))
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("settings.downloads")
        }
    }
}

/// The two groups of the Downloads page.
struct DownloadSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsDeleteAll = false
    @State private var free: Int?

    var body: some View {
        if let downloads = model.downloads {
            Section {
                Toggle(isOn: Binding(get: { downloads.settings.allowsCellular },
                                     set: { downloads.settings.allowsCellular = $0 })) {
                    Text("Download over Cellular")
                }
                .accessibilityIdentifier("settings.downloads.cellular")
                SettingsPicker("Storage Limit", selection: Binding(get: { downloads.settings.limitMB },
                                                                   set: { downloads.settings.limitMB = $0 }),
                               options: Self.limits(current: downloads.settings.limitMB), systemImage: "internaldrive") {
                    DownloadSettings.label(forLimit: $0)
                }
                .accessibilityIdentifier("settings.downloads.limit")
                LabeledContent("Storage") {
                    Text(storageText(downloads.downloadedBytes))
                }
                .accessibilityIdentifier("settings.downloads.storage")
                Button("Delete All Downloads", role: .destructive) { confirmsDeleteAll = true }
                    .disabled(downloads.index.entries.isEmpty)
                    .accessibilityIdentifier("settings.downloads.deleteAll")
            } header: {
                SettingsHeader("This Device")
            } footer: {
                SettingsFooter("Downloads wait on cellular unless Download over Cellular is on, in Low Data Mode, and when one would pass the limit or leave under 500 MB free.")
            }
            .onAppear { free = DownloadManager.freeBytes() }
            .confirmationDialog("Delete all downloads on this device?", isPresented: $confirmsDeleteAll,
                                titleVisibility: .visible) {
                Button("Delete All Downloads", role: .destructive) { downloads.deleteEverything() }
                    .accessibilityIdentifier("settings.downloads.deleteAllConfirm")
            } message: {
                Text("This removes every profile's downloads (\(DownloadSize.label(downloads.downloadedBytes))). They can be downloaded again.")
            }

            Section {
                SettingsPicker("Remove After Reading", selection: Binding(get: { model.removeAfterReadingDefault },
                                                                          set: { model.setRemoveAfterReadingDefault($0) }),
                               options: RemoveAfterReading.allCases, systemImage: "trash") { $0.title }
                    .accessibilityIdentifier("settings.downloads.removeAfterReading")
                SettingsPicker("Keep Next Chapters Downloaded", selection: Binding(get: { model.keepNextUnreadDefault },
                                                                      set: { model.setKeepNextUnreadDefault($0) }),
                               options: KeepNextUnread.choices, systemImage: "arrow.down.circle") {
                    KeepNextUnread.title($0)
                }
                .accessibilityIdentifier("settings.downloads.keepNextUnread")
                Toggle(isOn: Binding(get: { model.autoDownloadNewDefault },
                                     set: { model.setAutoDownloadNewDefault($0) })) {
                    Text("Auto-Download New Chapters")
                }
                .accessibilityIdentifier("settings.downloads.autoNew")
            } header: {
                SettingsHeader("For New Downloads")
            } footer: {
                SettingsFooter("This profile's defaults; a series can set its own in its Download menu. Keep Next Chapters Downloaded keeps that many unread chapters downloaded for series you've downloaded from. Auto-Download gets new chapters of your favorites.")
            }
        }
    }

    /// "120 MB used · 28 GB free".
    private func storageText(_ used: Int) -> String {
        let usedText = "\(DownloadSize.label(used)) used"
        return free.map { "\(usedText) · \(DownloadSize.label($0)) free" } ?? usedText
    }

    private static func limits(current: Int) -> [Int] {
        let presets = DownloadSettings.limits
        return presets.contains(current) ? presets : presets + [current]
    }
}
