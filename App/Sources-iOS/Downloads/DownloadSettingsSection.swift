import SwiftUI
import MangaCore

/// Settings > Downloads (docs/DOWNLOADS.md §2): its own page, opened from
/// the row in the profile's reading settings, so the Settings root stays a
/// short list of pages and Servers isn't pushed below the fold. "This
/// Device": Download over Cellular, Storage Limit, the storage line and
/// Delete All Downloads (the storage is the device's). "Look-Ahead Cache": the
/// device's cache of the next chapters for patchy rides (§6f), with what it
/// holds and Clear under it while it's on. "For New Downloads":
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
            SettingsRootLink {
                DownloadSettingsPage()
            } label: {
                ValueRowStack(spacing: Space.s) {
                    Label("Downloads", panelImage: "arrow.down.circle")
                    Spacer()
                    Text(DownloadSize.label(downloads.downloadedBytes))
                        .font(TextStyle.value)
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
                    Text(Platform.isMac ? "Download over Personal Hotspot" : "Download over Cellular")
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
                SettingsHeader(Platform.isMac ? "This Mac" : "This Device")
            } footer: {
                SettingsFooter(Platform.isMac
                    ? "On an iPhone's Personal Hotspot, downloads wait unless this is on. They also wait in Low Data Mode, at the storage limit, or with under 500 MB free."
                    : "Downloads wait for Wi-Fi unless Download over Cellular is on. They also wait in Low Data Mode, at the storage limit, or with under 500 MB free.")
            }
            .onAppear { free = DownloadManager.freeBytes() }
            .confirmDestructive("Delete all downloads on this \(Platform.isMac ? "Mac" : "device")?", isPresented: $confirmsDeleteAll,
                                action: "Delete All Downloads", actionID: "settings.downloads.deleteAllConfirm",
                                message: "This removes every profile's downloads (\(DownloadSize.label(downloads.downloadedBytes))). They can be downloaded again.") {
                downloads.deleteEverything()
            }

            // Look-Ahead Cache (docs/DOWNLOADS.md §6f). The rows it adds sit
            // under the picker, so choosing never moves the page.
            Section {
                SettingsPicker("Look-Ahead Cache", selection: Binding(get: { model.lookAheadCacheCount },
                                                                  set: { model.setLookAheadCache($0) }),
                               options: LookAheadCache.choices, systemImage: "binoculars") {
                    LookAheadCache.title($0)
                }
                .accessibilityIdentifier("settings.downloads.lookAheadCache")
                if model.lookAheadCacheCount != LookAheadCache.off {
                    LabeledContent("Cached Now") {
                        Text(DownloadSize.label(downloads.lookAheadCacheBytes))
                    }
                    .accessibilityIdentifier("settings.downloads.lookAheadCacheSize")
                    Button("Clear Look-Ahead Cache") { downloads.clearLookAheadCache() }
                        .disabled(!downloads.index.entries.values.contains { !$0.cachedFor.isEmpty })
                        .accessibilityIdentifier("settings.downloads.lookAheadCacheClear")
                }
            } header: {
                SettingsHeader("Look-Ahead Cache")
            } footer: {
                SettingsFooter(Platform.isMac
                    ? "Keeps the next chapters on this Mac so they open without a connection, and empties 2 hours after you leave the app."
                    : "Keeps the next chapters on this device so they open without a signal. Uses cellular unless Low Data Mode is on, and empties 2 hours after you leave the app.")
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
            } header: {
                SettingsHeader("For New Downloads")
            } footer: {
                SettingsFooter("Keeps that many unread chapters of series you've downloaded from. A series can set its own in its Download menu.")
            }

            Section {
                Toggle(isOn: Binding(get: { model.autoDownloadNewDefault },
                                     set: { model.setAutoDownloadNewDefault($0) })) {
                    Text("Auto-Download New Chapters")
                }
                .accessibilityIdentifier("settings.downloads.autoNew")
            } header: {
                SettingsHeader("Favorites")
            } footer: {
                SettingsFooter("New chapters of your favorites download as they come out; a favorite can set its own.")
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
