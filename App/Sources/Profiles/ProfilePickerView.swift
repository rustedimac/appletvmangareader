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
    #if targetEnvironment(macCatalyst)
    /// Edit… in a profile's menu.
    @State private var editing: Profile?
    #endif

    var body: some View {
        NavigationStack {
            VStack(spacing: platformValue(tv: 70, touch: Space.xxl)) {
                #if os(iOS)
                // The Look update's frame: the title in the title face, the
                // profiles two to a row, the current one ringed in the tint.
                Text("Who's reading?")
                    .font(AppFont.title(.title, for: "Who's reading?"))
                    .accessibilityAddTraits(.isHeader)
                // Centered when the profiles fit; scrolls when they don't.
                ViewThatFits(in: .vertical) {
                    profileGrid
                    ScrollView { profileGrid }
                }
                .frame(maxWidth: .infinity)
                #else
                Text("Who's reading?")
                    .font(AppFont.ui(.largeTitle, weight: .semibold))

                // Centered when the profiles fit on screen; scrolls when they don't.
                ViewThatFits(in: .horizontal) {
                    profileRow
                    ScrollView(.horizontal) { profileRow }
                        .scrollClipDisabled()
                }
                .frame(maxWidth: .infinity)
                #endif

                NavigationLink {
                    ProfilesListView()
                } label: {
                    Label("Manage Profiles", panelImage: "pencil")
                }
                .readableButtons()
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
            #if targetEnvironment(macCatalyst)
            .navigationDestination(item: $editing) { profile in
                PINGate(reason: "Enter the parental PIN to edit this profile.") { ProfileEditorView(editing: profile) }
            }
            #endif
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
            profileTiles
        }
        .tvPadding(.horizontal, 80)
        .padding(.vertical, platformValue(tv: 40, touch: Space.l))
    }

    #if os(iOS)
    private var profileGrid: some View {
        Grid2(tiles: profileTiles)
    }
    #endif

    @ViewBuilder
    private var profileTiles: some View {
            ForEach(model.state.profiles) { profile in
                Button { pick(profile) } label: {
                    VStack(spacing: ProfileTileMetrics.labelSpacing) {
                        ProfileAvatarView(profile: profile, size: ProfileTileMetrics.avatar)
                            #if os(iOS)
                            .currentProfileRing(profile.id == model.activeProfile.id)
                            #endif
                            .overlay(alignment: .bottomTrailing) {
                                if model.requiresPINToOpen(profile.id) && model.hasParentalPIN {
                                    Image(panelName: "lock.fill")
                                        .font(AppFont.ui(.title3))
                                        .padding(12)
                                        .background(.thinMaterial, in: Circle())
                                        .padding(10)
                                }
                            }
                        Text(profile.name)
                            .font(AppFont.ui(.headline))
                            .fullTextOnFocus(1)
                            .frame(maxWidth: ProfileTileMetrics.nameWidth)
                            .dynamicTypeSize(...ProfileTileMetrics.nameTextSize)
                    }
                }
                .buttonStyle(ProfileTileButtonStyle())
                .focused($focused, equals: profile.id)
                .accessibilityIdentifier("profilePicker.\(profile.name)")
                #if targetEnvironment(macCatalyst)
                .modifier(MacProfileMenu(profile: profile, open: { pick(profile) }) { editing = profile })
                #else
                .fullTextMenu(profile.name)
                #endif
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
                            .font(AppFont.ui(.headline))
                            .lineLimit(1) // full-text: fixed label
                            .frame(maxWidth: ProfileTileMetrics.nameWidth)
                            .dynamicTypeSize(...ProfileTileMetrics.nameTextSize)
                    }
                }
                .buttonStyle(ProfileTileButtonStyle())
                .accessibilityIdentifier("profilePicker.guest")
            }
    }

    private var backAction: (() -> Void)? {
        switch model.profilePickerBack {
        // Taken and ignored: a nil action would let tvOS leave the app.
        case .stay: return {}
        case .close: return { model.cancelProfilePicker() }
        case .askPIN(let profile): return { unlocking = profile }
        }
    }

    private func pick(_ profile: Profile) {
        if model.needsPINToOpen(profile.id) { unlocking = profile } else { open(profile) }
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
    /// Five letters ("Guest") still fit under the picture.
    static let nameTextSize: DynamicTypeSize = Platform.isTV ? .accessibility5 : .accessibility2
    static let labelSpacing: CGFloat = platformValue(tv: 24, touch: Space.s)
    /// iPhone and iPad grid (mockup "Who's reading?"): 40 pt between the
    /// two columns, 28 pt between rows.
    static let columnGap: CGFloat = 40
    static let rowGap: CGFloat = 28
    /// The ring around the current profile: a gap in the page colour, then
    /// the tint (3 pt each).
    static let ringGap: CGFloat = 3
    static let ringWidth: CGFloat = 3
    static var ringOutset: CGFloat { ringGap + ringWidth }
}

#if os(iOS)
/// Two columns of profile tiles.
private struct Grid2<Tiles: View>: View {
    let tiles: Tiles

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(ProfileTileMetrics.nameWidth + Space.s),
                                                     spacing: ProfileTileMetrics.columnGap),
                                 count: 2),
                  spacing: ProfileTileMetrics.rowGap) {
            tiles
        }
        .padding(.vertical, Space.s)
    }
}

extension View {
    /// The violet ring around the profile that's reading now.
    @ViewBuilder func currentProfileRing(_ isCurrent: Bool) -> some View {
        if isCurrent {
            // The ring sits outside the avatar: a gap in the page colour,
            // then the tint, the gap the same all round.
            padding(ProfileTileMetrics.ringOutset)
                .overlay {
                    RoundedRectangle(cornerRadius: ProfileTileMetrics.avatar * ProfileAvatarView.cornerFraction
                                        + ProfileTileMetrics.ringOutset,
                                     style: .continuous)
                        .strokeBorder(.tint, lineWidth: ProfileTileMetrics.ringWidth)
                }
                .padding(-ProfileTileMetrics.ringOutset)
                .accessibilityAddTraits(.isSelected)
        } else {
            self
        }
    }
}
#endif
