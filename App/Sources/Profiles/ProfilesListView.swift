import SwiftUI
import MangaCore

/// Settings → Manage Profiles.
struct ProfilesListView: View {
    @Environment(AppModel.self) private var model
    #if targetEnvironment(macCatalyst)
    /// Edit… in a row's menu.
    @State private var editing: Profile?
    #endif

    var body: some View {
        Form {
            Section {
                ForEach(model.state.profiles) { profile in
                    SettingsLink {
                        PINGate(reason: "Enter the parental PIN to edit this profile.") {
                            ProfileEditorView(editing: profile)
                        }
                    } label: {
                        HStack(spacing: Space.m) {
                            ProfileAvatarView(profile: profile, size: Size.avatarRow)
                            Text(profile.name).fullTextOnFocus(1)
                            if model.requiresPINToOpen(profile.id) && model.hasParentalPIN {
                                Image(panelName: "lock.fill").foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == model.activeProfile.id {
                                Text("Current").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("profiles.row.\(profile.name)")
                    #if targetEnvironment(macCatalyst)
                    .modifier(MacProfileMenu(profile: profile) { editing = profile })
                    #else
                    .fullTextMenu(profile.name)
                    #endif
                }
            } footer: {
                SettingsFooter("Each profile has its own favorites, reading progress, reader settings and server logins.")
            }

            Section {
                SettingsLink {
                    // One parental PIN for everything, no admin profile
                    // (docs/PIN_AND_AGE_GATING.md).
                    PINGate(reason: "Enter the parental PIN to add a profile.") {
                        ProfileEditorView(editing: nil)
                    }
                } label: {
                    Label("Add Profile", panelImage: "plus")
                }
                .accessibilityIdentifier("profiles.add")
            }
        }
        .settingsPage("Profiles", systemImage: "person.2")
        #if targetEnvironment(macCatalyst)
        .navigationDestination(item: $editing) { profile in
            PINGate(reason: "Enter the parental PIN to edit this profile.") { ProfileEditorView(editing: profile) }
        }
        #endif
    }
}
