import SwiftUI
import MangaCore

/// Settings section for starting a guest session.
struct GuestStartSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Button {
                model.startGuestSession()
            } label: {
                RowActionLabel("Read as Guest", systemImage: GuestSession.profile.symbol)
            }
            .settingsRow("settings.startGuest")
        } header: {
            SettingsHeader("Guest")
        } footer: {
            SettingsFooter("Lets a visitor read without changing your progress, favorites or settings. Everything is cleared when the session ends.")
        }
    }
}

extension View {
    /// The Mac asks before a guest session ends in which something was read.
    func confirmGuestEnd(isPresented: Binding<Bool>, end: @escaping @MainActor () -> Void) -> some View {
        confirmDestructive("End the guest session?", isPresented: isPresented, action: "End Guest Session",
                           actionID: "guest.end.confirm", message: "What the guest read isn't kept.", perform: end)
    }
}

/// Settings section shown during a guest session, in place of the profile.
struct GuestSessionSection: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false

    var body: some View {
        Section {
            Button {
                if Platform.isMac, model.guestHasRead { asks = true } else { model.endGuestSession() }
            } label: {
                HStack(spacing: Space.m) {
                    ProfileAvatarView(profile: GuestSession.profile, size: Size.avatarRow)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(GuestSession.profile.name)
                        Text("End Guest Session").font(TextStyle.detail).foregroundStyle(.secondary)
                    }
                }
            }
            .settingsRow("settings.endGuest")
            .confirmGuestEnd(isPresented: $asks) { model.endGuestSession() }
        } header: {
            SettingsHeader("Profile")
        } footer: {
            SettingsFooter("Your reading stays on this \(Platform.deviceName) until the guest session ends. Nothing is saved to the servers.")
        }
    }
}
