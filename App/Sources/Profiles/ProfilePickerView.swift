import SwiftUI
import MangaCore

/// "Who's reading?" Shown at launch when there's more than one profile, and
/// from Settings → Switch Profile.
struct ProfilePickerView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: UUID?
    @State private var showingManage = false
    /// The profile waiting for its PIN before it opens.
    @State private var unlocking: Profile?

    var body: some View {
        NavigationStack {
            VStack(spacing: platformValue(tv: 70, touch: Space.xxl)) {
                Text("Who's reading?")
                    .font(.largeTitle.weight(.semibold))

                // Centered when the profiles fit on screen; scrolls when they don't.
                ViewThatFits(in: .horizontal) {
                    profileRow
                    ScrollView(.horizontal) { profileRow }
                        .scrollClipDisabled()
                }
                .frame(maxWidth: .infinity)

                NavigationLink {
                    ProfilesListView()
                } label: {
                    Label("Manage Profiles", panelImage: "pencil")
                }
                .accessibilityIdentifier("profilePicker.manage")
                // Down from any profile reaches it, not only from the tile
                // straight above it (John 2026-12-08: with two profiles
                // and Guest, only the middle one could).
                .centeredFocusRow()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screenMargins()
            .onAppear { focused = model.activeProfile.id }
            // Opened from Settings or Home, Back goes back there; at launch
            // it does nothing, so Back never leaves the app from here.
            .onRemoteExit(perform: backAction)
            .navigationDestination(item: $unlocking) { profile in
                ParentalPINEntry(message: "\(profile.name) asks for the parental PIN to open.", opening: profile.id) {
                    unlocking = nil
                    open(profile)
                }
            }
        }
    }

    private var profileRow: some View {
        HStack(spacing: platformValue(tv: 60, touch: Space.xl)) {
            ForEach(model.state.profiles) { profile in
                Button {
                    if model.needsPINToOpen(profile.id) {
                        unlocking = profile
                    } else {
                        open(profile)
                    }
                } label: {
                    VStack(spacing: ProfileTileMetrics.labelSpacing) {
                        ProfileAvatarView(profile: profile, size: ProfileTileMetrics.avatar)
                            .overlay(alignment: .bottomTrailing) {
                                if model.requiresPINToOpen(profile.id) && model.hasParentalPIN {
                                    Image(panelName: "lock.fill")
                                        .font(.title3)
                                        .padding(12)
                                        .background(.thinMaterial, in: Circle())
                                        .padding(10)
                                }
                            }
                        Text(profile.name)
                            .font(.headline)
                            .fullTextOnFocus(1)
                            .frame(maxWidth: ProfileTileMetrics.nameWidth)
                    }
                }
                .buttonStyle(ProfileTileButtonStyle())
                .focused($focused, equals: profile.id)
                .accessibilityIdentifier("profilePicker.\(profile.name)")
                .fullTextMenu(profile.name)
            }
            // Reads with the logins of the profile used last; see GuestSession.
            // Not offered when that profile asks for its PIN to open.
            if !model.needsPINToOpen(model.activeProfile.id) {
                Button {
                    model.startGuestSession()
                } label: {
                    VStack(spacing: ProfileTileMetrics.labelSpacing) {
                        ProfileAvatarView(profile: GuestSession.profile, size: ProfileTileMetrics.avatar)
                        Text(GuestSession.profile.name)
                            .font(.headline)
                            .lineLimit(1) // full-text: fixed label
                            .frame(maxWidth: ProfileTileMetrics.nameWidth)
                    }
                }
                .buttonStyle(ProfileTileButtonStyle())
                .accessibilityIdentifier("profilePicker.guest")
            }
        }
        .tvPadding(.horizontal, 80)
        .padding(.vertical, platformValue(tv: 40, touch: Space.l))
    }

    private var backAction: (() -> Void)? {
        switch model.profilePickerBack {
        // Taken and ignored: a nil action would let tvOS leave the app.
        case .stay: return {}
        case .close: return { model.cancelProfilePicker() }
        case .askPIN(let profile): return { unlocking = profile }
        }
    }

    private func open(_ profile: Profile) {
        model.pickProfile(profile.id)
    }
}

/// Tile sizes on "Who's reading?": the TV's 220 pt avatars, a hand-held
/// size on iPhone and iPad (three tiles fit an iPhone SE).
enum ProfileTileMetrics {
    static let avatar: CGFloat = platformValue(tv: 220, touch: 96)
    static let nameWidth: CGFloat = platformValue(tv: 260, touch: 112)
    static let labelSpacing: CGFloat = platformValue(tv: 24, touch: Space.s)
}
