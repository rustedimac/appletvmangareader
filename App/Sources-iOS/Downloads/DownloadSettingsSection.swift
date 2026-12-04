import SwiftUI
import MangaCore

/// Settings > Downloads (docs/DOWNLOADS.md §2), right under the profile's
/// reading settings. Download over Cellular, Storage Limit, the storage
/// line and Delete All Downloads belong to this device (the storage is
/// the device's); Remove After Reading, Keep Next Unread and Auto-Download
/// New Chapters are the profile's defaults, which a series can change from its Download menu. Guests don't see it.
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
                SettingsPicker("Remove After Reading", selection: Binding(get: { model.removeAfterReadingDefault },
                                                                          set: { model.setRemoveAfterReadingDefault($0) }),
                               options: RemoveAfterReading.allCases, systemImage: "trash") { $0.title }
                    .accessibilityIdentifier("settings.downloads.removeAfterReading")
                SettingsPicker("Keep Next Unread", selection: Binding(get: { model.keepNextUnreadDefault },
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
                LabeledContent("Storage") {
                    Text(storageText(downloads.downloadedBytes))
                }
                .accessibilityIdentifier("settings.downloads.storage")
                Button("Delete All Downloads", role: .destructive) { confirmsDeleteAll = true }
                    .disabled(downloads.index.entries.isEmpty)
                    .accessibilityIdentifier("settings.downloads.deleteAll")
            } header: {
                SettingsHeader("Downloads")
            } footer: {
                Text("Downloads pause on cellular unless Download over Cellular is on, and in Low Data Mode. A download that would go over the limit or leave less than 500 MB free waits. Remove After Reading, Keep Next Unread and Auto-Download New Chapters are this profile's defaults; a series can have its own in its Download menu. Keep Next Unread tops up series you've downloaded from. Auto-Download New Chapters downloads chapters added to your favorites from now on, when the app opens and in the background.")
            }
            .onAppear { free = DownloadManager.freeBytes() }
            .confirmationDialog("Delete all downloads on this device?", isPresented: $confirmsDeleteAll,
                                titleVisibility: .visible) {
                Button("Delete All Downloads", role: .destructive) { downloads.deleteEverything() }
                    .accessibilityIdentifier("settings.downloads.deleteAllConfirm")
            } message: {
                Text("This removes every profile's downloads (\(DownloadSize.label(downloads.downloadedBytes))). They can be downloaded again.")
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
