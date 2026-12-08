import SwiftUI
import MangaCore

/// Settings → Manage Profiles.
struct ProfilesListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(model.state.profiles) { profile in
                    NavigationLink {
                        PINGate(reason: "Enter the parental PIN to edit this profile.") {
                            ProfileEditorView(editing: profile)
                        }
                    } label: {
                        HStack(spacing: Space.m) {
                            ProfileAvatarView(profile: profile, size: Size.avatarRow)
                            Text(profile.name).fullTextOnFocus(1)
                            if model.requiresPINToOpen(profile.id) && model.hasParentalPIN {
                                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == model.activeProfile.id {
                                Text("Current").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("profiles.row.\(profile.name)")
                    .fullTextMenu(profile.name)
                }
            } footer: {
                SettingsFooter("Each profile has its own favorites, reading progress, reader settings and server logins.")
            }

            Section {
                NavigationLink {
                    // One parental PIN for everything, no admin profile
                    // (docs/PIN_AND_AGE_GATING.md).
                    PINGate(reason: "Enter the parental PIN to add a profile.") {
                        ProfileEditorView(editing: nil)
                    }
                } label: {
                    Label("Add Profile", systemImage: "plus")
                }
                .accessibilityIdentifier("profiles.add")
            }
        }
        .settingsPage("Profiles", systemImage: "person.2")
    }
}
