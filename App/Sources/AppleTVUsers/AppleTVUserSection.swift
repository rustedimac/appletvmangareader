import SwiftUI
import MangaCore

/// Settings section shown when the app runs as the current Apple TV user:
/// the profile is that user, so it can be edited but not switched here.
struct AppleTVUserSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            NavigationLink {
                ProfileEditorView(editing: model.activeProfile)
            } label: {
                HStack(spacing: Space.m) {
                    ProfileAvatarView(profile: model.activeProfile, size: Size.avatarRow)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(model.activeProfile.name).fullTextOnFocus(1)
                        Text("Edit Name and Picture").font(TextStyle.detail).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("settings.appleTVUser")
            .fullTextMenu(model.activeProfile.name)
        } header: {
            SettingsHeader("Profile")
        } footer: {
            SettingsFooter("Favorites, progress, settings and logins belong to the signed-in Apple TV user. Servers are shared.")
        }
    }
}
