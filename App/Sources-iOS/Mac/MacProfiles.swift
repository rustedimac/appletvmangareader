#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Who is reading (docs/MAC.md, "Sidebar"): the row at the sidebar's bottom and
/// File > Switch Profile.
@MainActor @Observable
final class MacProfiles {
    static let shared = MacProfiles()
    /// The main window asks about ending the guest session, which `end` does.
    var asks = false
    @ObservationIgnored private(set) var end: () -> Void = {}

    /// Nobody to switch to: no row, and the menu is grey.
    static func offers(_ model: AppModel) -> Bool {
        model.isGuest || model.showsProfiles && model.state.profiles.count > 1
    }

    func leaveGuest(_ model: AppModel, _ go: @escaping () -> Void) {
        guard model.guestHasRead else { return go() }
        end = go
        asks = true
    }
}

struct MacProfileItems: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if model.showsProfiles, model.savedState.profiles.count > 1 {
            ForEach(model.savedState.profiles) { profile in
                tick(profile.name, !model.isGuest && profile.id == model.activeProfile.id) {
                    leave { _ = ShortcutRouter.shared.switchProfile(to: profile.id, in: model) }
                }
            }
        }
        // As on "Who's reading?".
        if model.isGuest || !model.needsPINToOpen(model.activeProfile.id) {
            tick(GuestSession.profile.name, model.isGuest) { leave { model.startGuestSession() } }
        }
        Divider()
        if model.isGuest {
            Button("End Guest Session") { leave { model.endGuestSession() } }
        }
        Button("Profile Settings…") {
            MacServerSettings.shared.request = .init(page: .profile)
            openWindow(id: MacWindow.settings, value: MacWindow.settings)
        }
    }

    /// The Settings window starts over for someone else: first what isn't saved there.
    private func leave(_ go: @escaping () -> Void) {
        let settings = MacServerSettings.shared
        if settings.asksToSave != nil { openWindow(id: MacWindow.settings, value: MacWindow.settings) }
        settings.leave { MacProfiles.shared.leaveGuest(model, go) }
    }

    private func tick(_ title: String, _ isOn: Bool, _ pick: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { _ in if !isOn { pick() } }))
    }
}

/// As wide and tall as the rows above it.
struct MacProfileRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if MacProfiles.offers(model) {
            let profile = model.activeProfile
            Menu { MacProfileItems(model: model).menuInk() } label: {
                HStack(spacing: Space.s) {
                    ProfileAvatarView(profile: profile, size: 20).frame(width: Size.icon)
                    Text(profile.name).lineLimit(1) // full-text: tooltip
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color(uiColor: .label))
                .padding(.leading, Space.xs)
                .padding(.horizontal, Space.s)
                .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.sidebarRow)
                .hoverFill()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(profile.name)
            .accessibilityLabel("Who is reading: \(profile.name)")
            .accessibilityIdentifier("mac.sidebar.profile")
            .padding(10) // the list's own margin around its rows
        }
    }
}
#endif
