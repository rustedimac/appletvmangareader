import SwiftUI
import MangaCore

/// Settings > Folders > Books: the built-in Books library (`BooksLibrary`),
/// the books other apps opened in the app. It has no address or sign-in to
/// edit, so it gets this page instead of the folder editor: what it is, how
/// many books it holds, and Remove Books, which deletes them.
struct BooksSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let server: ServerConfig

    @State private var confirmingRemove = false
    @State private var count: Int?

    var body: some View {
        Form {
            // Plain text on the page, no row platter (DESIGN_GUIDE
            // "Information isn't focusable").
            Section(settingsHeader: "About") {
                Text(BooksLibrary.about)
                    .settingsInfoText()
                    .accessibilityIdentifier("books.about")
                if let count {
                    Text(count == 1 ? "1 book" : "\(count) books")
                        .foregroundStyle(.secondary)
                        .settingsInfoText()
                        .accessibilityIdentifier("books.summary")
                }
            }

            Section {
                Button("Remove Books", role: .destructive) { confirmingRemove = true }
                    .accessibilityIdentifier("books.remove")
            } footer: {
                SettingsFooter("Opening a book in \(AppName.written) from another app adds Books again.")
            }
        }
        .settingsPage(BooksLibrary.name, systemImage: "folder")
        .task { count = await Task.detached { BooksStore().books().count }.value }
        .confirmDestructive("Remove Books?", isPresented: $confirmingRemove,
                            action: "Remove and Delete Books", actionID: "books.confirmRemove",
                            message: "Its books are deleted from this \(Platform.deviceName). The originals in other apps stay where they are. Favorites, bookmarks, highlights, drawings, tracker links and progress for its books are removed from every profile for good. Saved words stay, without their page and picture.") {
            model.removeServer(server)
            dismiss()
        }
    }
}
