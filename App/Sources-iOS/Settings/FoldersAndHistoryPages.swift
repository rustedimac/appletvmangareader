import SwiftUI
import MangaCore

/// Settings > Folders (the Look update, mockup frame "Settings · Folders",
/// John 2026-12-07): a folder of books is not a server, so it has its own
/// page, reached from the Settings root and from Welcome (On This Device).
/// Each folder opens its editor; Add Folder opens the editor on a folder.
struct FoldersPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(model.folderServers) { folder in
                    NavigationLink {
                        PINGate(reason: "Enter the parental PIN to change folders.") {
                            // Books has no address to edit: its own page.
                            if BooksLibrary.isBooks(folder) {
                                BooksSettingsView(server: folder)
                            } else {
                                ServerEditorView(editing: folder)
                            }
                        }
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(folder.name)
                                    .font(AppFont.ui(.body, weight: .medium))
                                    // full-text: long-press menu on the row
                                    .lineLimit(2)
                                Text(Self.place(of: folder))
                                    .font(TextStyle.fineDetail)
                                    .foregroundStyle(.secondary)
                                    // full-text: long-press menu on the row
                                    .lineLimit(1)
                            }
                        } icon: {
                            Image(panelName: "folder").foregroundStyle(.tint)
                        }
                    }
                    .fullTextMenu(folder.name, Self.place(of: folder))
                    .accessibilityIdentifier("settings.folder.\(folder.name)")
                }
                NavigationLink {
                    PINGate(reason: "Enter the parental PIN to add a folder.") {
                        ServerEditorView(editing: nil, kind: .folder)
                    }
                } label: {
                    RowActionLabel("Add Folder", systemImage: "plus")
                }
                .accessibilityIdentifier("settings.addFolder")
            } footer: {
                SettingsFooter("Folders are read in place from the Files app or a network share. A folder is not a server: nothing is uploaded, and there is no sign-in.")
            }
        }
        .settingsPage("Folders", systemImage: "folder")
    }

    /// The Settings row's value: "None", "1 folder", "3 folders".
    static func summary(_ count: Int) -> String {
        switch count {
        case 0: "None"
        case 1: "1 folder"
        default: "\(count) folders"
        }
    }

    /// Where a folder is: "On This iPhone", "Files", the share's host, or
    /// "In ato。Reader" for Books, which only the app sees.
    static func place(of folder: ServerConfig) -> String {
        if BooksLibrary.isBooks(folder) { return "In \(AppName.written)" }
        let url = folder.baseURL
        if url == LocalFolderAccess.onThisDeviceURL { return "On This \(Platform.deviceName)" }
        if url.isFileURL || url.scheme == nil { return "Files" }
        let kind = url.scheme?.lowercased() == "smb" ? "SMB" : "WebDAV"
        return "\(kind) · \(url.host ?? url.absoluteString)"
    }
}

/// Settings > History and Privacy (the Look update, John 2026-12-07):
/// clearing History and Stats lives on its own page and asks first, so a
/// tap on the Settings root never clears anything.
struct HistoryPrivacyPage: View {
    static let title = "History and Privacy"

    var body: some View {
        Form {
            HistorySettingsSection()
        }
        .settingsPage(Self.title, systemImage: "clock")
    }
}
