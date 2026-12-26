import SwiftUI
import MangaCore

/// Settings for the built-in Free Library: what it is, which collections
/// to show, removing it, and the credits its licenses ask for (last).
struct FreeLibrarySettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let server: ServerConfig

    @State private var confirmingRemove = false
    @State private var summary: String?

    var body: some View {
        Form {
            // What it is and how much is in it: plain text on the page, no
            // row platter and no focus, so neither reads as a button
            // (DESIGN_GUIDE "Information isn't focusable").
            Section(settingsHeader: "About") {
                Text(FreeLibrary.about)
                    .settingsInfoText()
                    .accessibilityIdentifier("freeLibrary.about")
                if let summary {
                    Text(summary)
                        .foregroundStyle(.secondary)
                        .settingsInfoText()
                        .accessibilityIdentifier("freeLibrary.summary")
                }
            }

            Section {
                NavigationLink {
                    CategorySelectionView(server: server)
                } label: {
                    Label("Choose Collections", panelImage: "checklist")
                }
                .accessibilityIdentifier("freeLibrary.collections")
            } header: {
                SettingsHeader("Collections")
            } footer: {
                SettingsFooter("Progress is kept on this \(Platform.deviceName), separately for each profile.")
            }

            Section {
                Button("Remove Free Library", role: .destructive) { confirmingRemove = true }
                    .accessibilityIdentifier("freeLibrary.remove")
            } footer: {
                SettingsFooter("You can add it back from Settings at any time.")
            }

            // The credits the licenses ask for, last on the page. Plain
            // text too; on tvOS each credit takes focus (with no platter or
            // highlight) only so Down from Remove scrolls it into view.
            Section(settingsHeader: "Credits") {
                ForEach(Array(FreeLibrary.credits.enumerated()), id: \.offset) { i, credit in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(credit.title)
                        Text(credit.detail).font(TextStyle.detail).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .settingsTrailingInfoText()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("freeLibrary.credit.\(i)")
                }
            }
        }
        .settingsPage(FreeLibrary.name, systemImage: ServerKind.freeLibrary.symbolName)
        .task { summary = try? await model.client(for: server).validate() }
        .confirmDestructive("Remove the Free Library?", isPresented: $confirmingRemove,
                            action: "Remove", actionID: "freeLibrary.confirmRemove",
                            message: "Favorites, bookmarks, highlights, drawings, tracker links and progress for Free Library titles are removed from every profile for good. Saved words stay, without their page and picture.") {
            model.removeServer(server)
            dismiss()
        }
    }
}
