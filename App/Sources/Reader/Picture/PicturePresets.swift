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

/// Default Reader Settings > Manga or PDF > Picture Presets: picking a preset
/// copies it into that page's picture settings. The profile's own presets
/// can be deleted (after a question) from their row's menu.
struct PicturePresetsPage: View {
    @Environment(AppModel.self) private var model
    @Binding var picture: PictureSettings
    @State private var deleting: PicturePreset?

    private static let hold = Platform.isTV ? "press and hold" : Platform.isMac ? "right-click" : "touch and hold"

    var body: some View {
        let presets = (Platform.isMac ? [PicturePreset(id: "builtin-original", name: "Original", picture: .default)] : []) + model.picturePresets
        let selected = PicturePreset.matching(picture, in: presets)
        Form {
            Section {
                ForEach(presets) { preset in
                    Button {
                        picture = preset.applied(to: picture)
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
                SettingsFooter("Picking a preset copies its settings into these defaults. Save your own from the reader's options; \(Self.hold) one to delete it.")
            }
        }
        .settingsPage("Picture Presets", systemImage: "camera.filters")
        .confirmsPresetDeletion($deleting)
    }
}

/// The reader's Save as Preset… prompt: a name, then Add. A preset of the
/// profile's own with the same name is replaced.
extension View {
    /// Asks before `preset` is deleted.
    func confirmsPresetDeletion(_ preset: Binding<PicturePreset?>) -> some View { modifier(PresetDeletion(preset: preset)) }

    func picturePresetNamePrompt(isPresented: Binding<Bool>, picture: PictureSettings) -> some View {
        modifier(PresetNamePrompt(isPresented: isPresented, picture: picture))
    }
}

private struct PresetDeletion: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var preset: PicturePreset?

    func body(content: Content) -> some View {
        content.confirmDestructive("Delete \u{201C}\(preset?.name ?? "")\u{201D}?",
                                   isPresented: Binding(get: { preset != nil }, set: { if !$0 { preset = nil } }),
                                   action: "Delete Preset", actionID: "picturePresets.delete.confirm",
                                   message: "Settings it was picked for keep their values.") { [preset] in
            if let preset { model.deletePicturePreset(preset) }
        }
    }
}

private struct PresetNamePrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    let picture: PictureSettings
    #if targetEnvironment(macCatalyst)
    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            MacFieldDialog(title: "Save as Preset", prompt: "Name", action: "Add", identifier: "picturePresetName",
                           canAct: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }, question: { typed in
                               let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                               return model.picturePresets.first { !$0.isBuiltIn && $0.name.caseInsensitiveCompare(name) == .orderedSame }
                                   .map { ("\u{201C}\($0.name)\u{201D} exists already. Replace its picture settings with these?", "Replace") }
                           }) { model.savePicturePreset(name: $0, picture: picture) }
        }
    }
    #else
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
    #endif
}

#if os(iOS)
/// iPhone and iPad, the reader's Picture group: while held, pages show
/// without picture changes, to compare (John 2026-12-20; Apple TV previews
/// each choice instead). A hold on the page itself is Look Up's. The Mac has a
/// switch: holding a button down is a finger's gesture.
struct CompareButton: View {
    let session: ReaderSession
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif

    var body: some View {
        #if targetEnvironment(macCatalyst)
        PanelValueRow(title: "Show Original", isOn: session.comparesOriginal) { session.comparesOriginal.toggle() }
            .accessibilityIdentifier("reader.menu.picture.compare")
            // A new choice shows at once.
            .onChange(of: session.settings.picture) { session.comparesOriginal = false }
            // A closed panel only slides away and never disappears.
            .onChange(of: window?.isOpen(.options)) { if $1 != true { session.comparesOriginal = false } }
            .onDisappear { session.comparesOriginal = false }
        #else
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
        #endif
    }
}

#if !targetEnvironment(macCatalyst)
/// A plain button that reports when it's pressed and let go.
private struct PressReportingStyle: ButtonStyle {
    let pressed: (Bool) -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pressDim(configuration.isPressed, touch: 0.5)
            .foregroundStyle(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .onChange(of: configuration.isPressed) { _, isPressed in pressed(isPressed) }
    }
}
#endif
#endif
