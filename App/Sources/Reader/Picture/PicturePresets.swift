import SwiftUI
import MangaCore

/// Picture Presets (docs/CONTROLS.md, "Settings with choices"): named sets of picture
/// settings. Applying one copies its values; nothing stays linked. Behind
/// the `picturePresets` gate, which every build leaves open.
extension AppModel {
    /// The built-in starters, then the profile's own.
    var picturePresets: [PicturePreset] { state.picturePresets(profile: activeProfile.id) }

    func savePicturePreset(name: String, picture: PictureSettings) {
        let profile = activeProfile.id
        update { $0.savePicturePreset(name: name, picture: picture, profile: profile) }
    }

    func deletePicturePreset(_ preset: PicturePreset) {
        let profile = activeProfile.id
        let kept = picturePresets.filter { $0.id != preset.id }
        update { $0.setPicturePresets(kept, profile: profile) }
    }
}

extension PicturePreset {
    /// The preset `picture` matches on this device (brightness is left out
    /// on iPhone and iPad, which have no Brightness row).
    static func matching(_ picture: PictureSettings, in presets: [PicturePreset]) -> PicturePreset? {
        matching(picture, in: presets, ignoresBrightness: !Platform.isTV)
    }

    /// `current` with this preset's values, the brightness kept on iPhone
    /// and iPad.
    func applied(to current: PictureSettings) -> PictureSettings {
        applied(to: current, keepsBrightness: !Platform.isTV)
    }
}

/// Default Reader Settings > Picture > Picture Presets: picking a preset
/// copies it into the default picture settings. The profile's own presets
/// can be deleted (after a question) from their row's menu.
struct PicturePresetsPage: View {
    @Environment(AppModel.self) private var model
    @State private var deleting: PicturePreset?

    var body: some View {
        let current = model.defaultReaderSettings.picture
        let selected = PicturePreset.matching(current, in: model.picturePresets)
        Form {
            Section {
                ForEach(model.picturePresets) { preset in
                    Button {
                        var settings = model.defaultReaderSettings
                        settings.picture = preset.applied(to: current)
                        model.setDefaultReaderSettings(settings)
                    } label: {
                        HStack {
                            Text(preset.name).choiceTitleStyle()
                            Spacer()
                            if preset.id == selected?.id { Image(panelName: "checkmark").checkMarkStyle(true) }
                        }
                    }
                    .accessibilityIdentifier("picturePresets.\(preset.id)")
                    .accessibilityAddTraits(preset.id == selected?.id ? .isSelected : [])
                    .contextMenu {
                        if !preset.isBuiltIn {
                            Button(role: .destructive) { deleting = preset } label: {
                                Label("Delete Preset", panelImage: "trash")
                            }
                            .accessibilityIdentifier("picturePresets.delete")
                        }
                    }
                }
            } footer: {
                SettingsFooter("Picking a preset copies its picture settings into these defaults; changing a preset later doesn't change them. Save your own from the reader's options, under Picture. \(Platform.isTV ? "Press and hold" : "Touch and hold") one of your own to delete it.")
            }
        }
        .settingsPage("Picture Presets", systemImage: "camera.filters")
        .confirmDestructive("Delete \u{201C}\(deleting?.name ?? "")\u{201D}?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            action: "Delete Preset", actionID: "picturePresets.delete.confirm",
                            message: "Settings it was picked for keep their values.") {
            if let deleting { model.deletePicturePreset(deleting) }
        }
    }
}

/// The reader's Save as Preset… prompt: a name, then Add. A preset of the
/// profile's own with the same name is replaced.
extension View {
    func picturePresetNamePrompt(isPresented: Binding<Bool>, picture: PictureSettings) -> some View {
        modifier(PresetNamePrompt(isPresented: isPresented, picture: picture))
    }
}

private struct PresetNamePrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    let picture: PictureSettings
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert("Save as Preset", isPresented: $isPresented) {
                TextField("Name", text: $name) // design-ok: a system alert's own field
                    .accessibilityIdentifier("picturePresetName.field")
                Button("Add") { model.savePicturePreset(name: name, picture: picture) }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("picturePresetName.confirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A preset with the same name is replaced.")
            }
            .onChange(of: isPresented) { _, shown in if shown { name = "" } }
    }
}

#if os(iOS)
/// iPhone and iPad, the reader's Picture group: while held, pages show
/// without picture changes, to compare (John 2026-12-20; Apple TV previews
/// each choice instead). A hold on the page itself is Look Up's.
struct CompareButton: View {
    let session: ReaderSession

    var body: some View {
        // The press does the work (`PressReportingStyle`); letting go ends it.
        Button { session.comparesOriginal = false } label: {
            Text("Hold to Compare").lineLimit(1).padding(.vertical, RowMetrics.textInset) // full-text: fixed label
        }
        .buttonStyle(PressReportingStyle { session.comparesOriginal = $0 })
        .font(AppFont.ui(.callout))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHint("Shows the page without picture changes while held.")
        .accessibilityIdentifier("reader.menu.picture.compare")
        // Released off screen (the options close, the group folds, a
        // rotation) never reports the let-go, so end it here too.
        .onDisappear { session.comparesOriginal = false }
    }
}

/// A plain button that reports when it's pressed and let go.
private struct PressReportingStyle: ButtonStyle {
    let pressed: (Bool) -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .foregroundStyle(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .onChange(of: configuration.isPressed) { _, isPressed in pressed(isPressed) }
    }
}
#endif
