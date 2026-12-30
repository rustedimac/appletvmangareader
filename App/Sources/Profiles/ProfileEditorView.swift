import SwiftUI
import MangaCore

/// Add or edit a profile: name, avatar symbol and color. Editing applies
/// each change right away (no Save button, docs/DESIGN_GUIDE.md); a new
/// profile is created with "Add Profile".
struct ProfileEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let editing: Profile?
    @State private var name = ""
    @State private var symbol = ProfileAvatars.symbols[0]
    @State private var colorIndex = 0
    @State private var loaded = false
    @State private var confirmingDelete = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canDelete: Bool { editing != nil && model.state.profiles.count > 1 }

    var body: some View {
        content
        .settingsPage(editing == nil ? "New Profile" : "Edit Profile") {
            ProfileAvatarView(symbol: symbol, colorIndex: colorIndex, size: Size.heroSymbol)
        }
        .onAppear(perform: load)
        .onChange(of: name) { _, _ in applyEdit() }
        .onChange(of: symbol) { _, _ in applyEdit() }
        .onChange(of: colorIndex) { _, _ in applyEdit() }
        .confirmProfileDeletion(editing, isPresented: $confirmingDelete) { dismiss() }
    }

    #if os(tvOS)
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                TextField("Name", text: $name)
                    .textContentType(.name)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("profileEditor.name")
                    .font(SettingsFieldFont.text)
                    .characterLimit(.profileName, text: $name, identifier: "profileEditor.name")

                VStack(alignment: .leading, spacing: Space.m) {
                header("Avatar")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.l), count: 6),
                          alignment: .leading, spacing: Space.l) {
                    ForEach(ProfileAvatars.symbols, id: \.self) { s in
                        Button { symbol = s } label: {
                            ProfileAvatarView(symbol: s, colorIndex: colorIndex, size: 88)
                                .opacity(s == symbol ? 1 : 0.5)
                        }
                        .buttonStyle(ProfileTileButtonStyle())
                        .accessibilityLabel(ProfileAvatars.name(s))
                        .accessibilityAddTraits(s == symbol ? .isSelected : [])
                    }
                }
                }

                VStack(alignment: .leading, spacing: Space.m) {
                header("Color")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.l), count: ProfileAvatars.colorCount),
                          alignment: .leading, spacing: Space.l) {
                    ForEach(0..<ProfileAvatars.colorCount, id: \.self) { i in
                        Button { colorIndex = i } label: {
                            Circle()
                                .fill(ProfileColors.color(i))
                                .frame(width: 72, height: 72)
                                .overlay {
                                    if i == colorIndex {
                                        Image(panelName: "checkmark").font(AppFont.ui(.title3, weight: .bold)).foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(ProfileTileButtonStyle())
                        .accessibilityLabel(ProfileColors.names[i])
                        .accessibilityAddTraits(i == colorIndex ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .tvFocusSection()
                }

                // ActionRow is a focus section, so focus moves down into the
                // buttons from anywhere in the rows above.
                if editing == nil || canDelete {
                    ActionRow {
                        if editing == nil {
                            Button { add() } label: {
                                Text("Add Profile").actionButtonSizing()
                            }
                            .disabled(trimmedName.isEmpty)
                            .accessibilityIdentifier("profileEditor.add")
                        }
                        if canDelete {
                            Button(role: .destructive) { confirmingDelete = true } label: {
                                Text("Delete Profile").actionButtonSizing()
                            }
                            .accessibilityIdentifier("profileEditor.delete")
                        }
                    }
                    .readableButtons()
                }
            }
            // Room for focused tiles to grow without clipping.
            .padding(.vertical, Space.l)
        }
    }
    #else
    /// iPhone and iPad: an inset-grouped form, like the other settings
    /// pages, with grids sized for touch.
    private var content: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .textContentType(.name)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("profileEditor.name")
                    .font(SettingsFieldFont.text)
                    .characterLimit(.profileName, text: $name, identifier: "profileEditor.name")
            }
            Section(settingsHeader: "Avatar") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.minTarget), spacing: Space.m)],
                          spacing: Space.m) {
                    ForEach(ProfileAvatars.symbols, id: \.self) { s in
                        Button { symbol = s } label: {
                            ProfileAvatarView(symbol: s, colorIndex: colorIndex, size: Size.minTarget)
                                .opacity(s == symbol ? 1 : 0.5)
                        }
                        .buttonStyle(ProfileTileButtonStyle())
                        .accessibilityLabel(ProfileAvatars.name(s))
                        .accessibilityAddTraits(s == symbol ? .isSelected : [])
                    }
                }
                .padding(.vertical, Space.s)
            }
            Section(settingsHeader: "Color") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.minTarget), spacing: Space.m)],
                          spacing: Space.m) {
                    ForEach(0..<ProfileAvatars.colorCount, id: \.self) { i in
                        Button { colorIndex = i } label: {
                            Circle()
                                .fill(ProfileColors.color(i))
                                .frame(width: Size.minTarget, height: Size.minTarget)
                                .overlay {
                                    if i == colorIndex {
                                        Image(panelName: "checkmark").font(AppFont.ui(.body, weight: .bold)).foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(ProfileTileButtonStyle())
                        .accessibilityLabel(ProfileColors.names[i])
                        .accessibilityAddTraits(i == colorIndex ? .isSelected : [])
                    }
                }
                .padding(.vertical, Space.s)
            }
            if editing == nil {
                Section {
                    Button("Add Profile") { add() }
                        .disabled(trimmedName.isEmpty)
                        .accessibilityIdentifier("profileEditor.add")
                }
            }
            if canDelete {
                Section {
                    Button("Delete Profile", role: .destructive) { confirmingDelete = true }
                        .accessibilityIdentifier("profileEditor.delete")
                }
            }
        }
    }
    #endif

    private func header(_ title: String) -> some View {
        Text(title).sectionLabelStyle()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let editing {
            name = editing.name
            symbol = editing.symbol
            colorIndex = editing.colorIndex
        } else {
            name = model.state.nextProfileName()
            colorIndex = model.state.profiles.count % ProfileAvatars.colorCount
            symbol = ProfileAvatars.symbols[model.state.profiles.count % ProfileAvatars.symbols.count]
        }
    }

    /// An existing profile takes each change as it's made. An empty name
    /// isn't stored; the last non-empty one stays.
    private func applyEdit() {
        guard loaded, let editing, !trimmedName.isEmpty,
              var profile = model.state.profiles.first(where: { $0.id == editing.id }) else { return }
        guard profile.name != trimmedName || profile.symbol != symbol || profile.colorIndex != colorIndex else { return }
        profile.name = trimmedName
        profile.symbol = symbol
        profile.colorIndex = colorIndex
        model.updateProfile(profile)
    }

    private func add() {
        guard editing == nil, !trimmedName.isEmpty else { return }
        model.addProfile(name: trimmedName, symbol: symbol, colorIndex: colorIndex)
        dismiss()
    }
}

extension View {
    /// The same question wherever a profile is deleted.
    func confirmProfileDeletion(_ profile: Profile?, isPresented: Binding<Bool>, deleted: @escaping () -> Void = {}) -> some View {
        modifier(DeletesProfile(profile: profile, isPresented: isPresented, deleted: deleted))
    }
}

private struct DeletesProfile: ViewModifier {
    @Environment(AppModel.self) private var model
    let profile: Profile?
    @Binding var isPresented: Bool
    let deleted: () -> Void

    func body(content: Content) -> some View {
        content.confirmDestructive("Delete \(profile?.name ?? "")?", isPresented: $isPresented,
                                   action: "Delete", actionID: "profileEditor.confirmDelete",
                                   message: "Their favorites, local reading progress and server logins on this \(Platform.deviceName) are removed.") {
            if let profile { model.removeProfile(profile.id) }
            deleted()
        }
    }
}
