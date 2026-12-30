#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Settings > Reader on the Mac is one page: its part, under the title, stays
/// picked on this Mac.
struct MacReaderPartPicker: View {
    static let key = "mac.readerSettingsPart"
    @AppStorage(key) private var part = ReaderPart.allReaders

    var body: some View {
        Section {
            Picker("Settings for", selection: $part) {
                ForEach(ReaderPart.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("readerDefaults.part")
        }
    }
}

/// The Mac's switches on All Readers aren't in the profile, so a guest's
/// changes to them would stay. They go with the guest, also when the app was
/// quit meanwhile, which ends the session.
@MainActor
enum MacGuestSwitches {
    private static let kept = "mac.beforeGuest"
    private static let keys = [MacReadingWindowModel.clickTurnsKey, MacPageScroll.turnsPagesKey,
                               MacReadingWindowModel.hidesPointerKey, MacReadingWindowModel.keepsSmallOnTopKey]

    static func keep() {
        let defaults = UserDefaults.standard
        guard defaults.dictionary(forKey: kept) == nil else { return }
        defaults.set(defaults.dictionaryWithValues(forKeys: keys).filter { !($0.value is NSNull) }, forKey: kept)
    }

    static func putBack() {
        let defaults = UserDefaults.standard
        guard let before = defaults.dictionary(forKey: kept) else { return }
        for key in keys { defaults.set(before[key], forKey: key) }
        defaults.removeObject(forKey: kept)
    }
}

/// The last row of each part: puts back what that part shows, with Undo.
struct MacReaderReset: View {
    let part: ReaderPart
    @Environment(AppModel.self) private var model
    @AppStorage(MacPageScroll.turnsPagesKey) private var scrollTurnsPages = true
    @AppStorage(MacReadingWindowModel.hidesPointerKey) private var hidesPointer = true
    @AppStorage(MacReadingWindowModel.clickTurnsKey) private var clickTurnsPages = false
    @AppStorage(MacReadingWindowModel.keepsSmallOnTopKey) private var keepsSmallOnTop = true
    @State private var confirms = false

    /// All a reset can change, to compare and to put back.
    private struct Values: Equatable {
        var readers: ReaderDefaults
        var books: BookSettings
        /// This Mac's switches on All Readers.
        var switches: [Bool]
    }

    private var values: Values {
        get { Values(readers: model.readerDefaults, books: model.bookSettings,
                     switches: [clickTurnsPages, scrollTurnsPages, hidesPointer, keepsSmallOnTop]) }
        nonmutating set {
            if model.readerDefaults != newValue.readers { model.readerDefaults = newValue.readers }
            if model.bookSettings != newValue.books { model.setBookSettings(newValue.books) }
            clickTurnsPages = newValue.switches[0]
            scrollTurnsPages = newValue.switches[1]
            hidesPointer = newValue.switches[2]
            keepsSmallOnTop = newValue.switches[3]
        }
    }

    private var reset: Values {
        var new = values
        new.readers = new.readers.resetting(part, layout: .automatic)
        if part == .books { new.books = new.books.resettingDefaults() }
        // A guest doesn't see the last one.
        if part == .allReaders { new.switches = [false, true, true, model.isGuest ? keepsSmallOnTop : true] }
        return new
    }

    var body: some View {
        Section {
            Button("Reset \(part.title)…", role: .destructive) { confirms = true }
                .disabled(values == reset)
                .settingsRow("readerDefaults.reset")
                .alert("Reset \(part.title) to the defaults?", isPresented: $confirms) {
                    Button("Reset", role: .destructive) { act() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(message)
                }
                .returnCancels(confirms)
        }
    }

    private func act() {
        let before = values, after = reset
        values = after
        model.offerUndo("\(part.title) reset to the defaults", as: "Reset \(part.title)", while: { values }, redo: { values = $0 }) { values = before }
    }

    private var message: String {
        let own = switch part {
        case .allReaders: "Look Up and preloading stay as they are."
        case .manga: "Page Layout is this Mac's own. Series you changed yourself keep their own settings."
        case .pdf: "PDFs follow Manga again, left to right and except for Page Layout, until you change something here. Series you changed yourself keep their own settings."
        case .books: "Books you changed yourself keep their own settings."
        }
        return "Only what this page shows. It also resets your other devices that sync. " + own
    }
}

/// Click Zones, open under their switch: the page as clicks see it, then the
/// layouts. The layout is every device's; the switch above is this Mac's.
struct MacClickZones: View {
    @Binding var zones: TapZones
    @Binding var invert: TapZoneInvert
    let mode: ReadingMode
    @State private var preview: TapZonesPage.Preview

    init(settings: Binding<ReaderSettings>) {
        _zones = settings.tapZones
        _invert = settings.tapZoneInvert
        mode = settings.wrappedValue.mode
        _preview = State(initialValue: TapZonesPage.Preview(mode: settings.wrappedValue.mode, direction: settings.wrappedValue.direction))
    }

    private static let page = CGSize(width: 184, height: 184 * ReadingSpace.onePagePage.height / ReadingSpace.onePagePage.width)
    private static let card = CGSize(width: 56, height: 56 * ReadingSpace.onePagePage.height / ReadingSpace.onePagePage.width)
    private var layout: TapZones { zones.resolved(for: mode) }

    var body: some View {
        VStack(spacing: Space.m) {
            TapZoneDiagram(grid: preview.grid(layout, invert: layout.limiting(invert)), labeled: true, compact: true)
                .frame(width: Self.page.width, height: Self.page.height)
                .accessibilityIdentifier("tapZones.diagram")
            HStack(spacing: Space.s) {
                Text("Preview for:").foregroundStyle(.secondary).fixedSize()
                Picker("Preview for", selection: $preview) {
                    ForEach(TapZonesPage.Preview.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("tapZones.preview")
            }
            HStack(spacing: Space.s) {
                ForEach(TapZones.choices.filter { $0 != .disabled }) { card($0) }
            }
            if layout == .disabled {
                Text("Off on your other devices. Choosing a layout turns it on there too.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("tapZones.off")
            }
        }
        .font(TextStyle.detail)
        .padding(.vertical, Space.s)

        SettingsPicker("Invert", selection: Binding(get: { layout.limiting(invert) }, set: { invert = $0 }), options: TapZoneInvert.allCases,
                       isEnabled: { layout.allows($0) }) { $0.title }
            .disabled(layout == .disabled)
            .settingsRow("tapZones.invert")
    }

    private func card(_ choice: TapZones) -> some View {
        let on = choice == layout, shape = RoundedRectangle(cornerRadius: Radius.small)
        return Button {
            // A direction the new layout can't mirror goes first, as in `TapZonesPage`.
            let limited = choice.limiting(invert)
            if limited != invert { invert = limited }
            zones = choice
        } label: {
            VStack(spacing: Space.xs) {
                TapZoneDiagram(grid: preview.grid(choice, invert: choice.limiting(invert)), labeled: false)
                    .frame(width: Self.card.width, height: Self.card.height)
                Text(choice.title).lineLimit(1) // full-text: fixed label
            }
            .padding(Space.s)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .tertiarySystemFill), in: shape)
            .overlay { shape.strokeBorder(on ? Color.accentColor : .clear, lineWidth: 2) }
            .hoverFill(shape)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("tapZones.layout.\(choice.rawValue)")
    }
}

/// The books' size, spacing and fonts, on top of Settings > Reader > Books.
struct MacBookTextRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.bookSettings
        SettingsLink { MacBookFontsPage() } label: { Text("Fonts") }
            .settingsRow("readerDefaults.fonts")
        HStack(spacing: Space.s) {
            Text("Text Size")
            Spacer(minLength: 0)
            Text("\(Int((settings.fontSize * Double(BookPageGeometry.textScale)).rounded())) pt")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Stepper("Text Size", onIncrement: settings.canGrow ? { model.setBookSettings(settings.larger()) } : nil,
                    onDecrement: settings.canShrink ? { model.setBookSettings(settings.smaller()) } : nil)
                .labelsHidden()
        }
        .settingsRow("readerDefaults.textSize")
        SettingsPicker("Line Spacing", selection: Binding(get: { model.bookSettings.lineSpacing },
                                                          set: { var s = model.bookSettings; s.lineSpacing = $0; model.setBookSettings(s) }),
                       options: BookLineSpacing.allCases) { $0.title }
            .settingsRow("readerDefaults.lineSpacing")
    }
}

/// One font for each kind of writing: a book uses its own language's.
private struct MacBookFontsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let library = BookFontLibrary.shared, settings = model.bookSettings
        SettingsForm {
            Section {
                ForEach(BookScript.allCases) { script in
                    let faces = library.choices(for: script)
                    SettingsPicker(script.title, selection: Binding(
                        get: { (library.pending(for: script, settings: settings) ?? library.resolved(for: script, settings: settings)).id },
                        set: { id in
                            model.setBookSettings(model.bookSettings.withTypeface(id, for: script))
                            if let face = BookTypeface.choice(id: id, for: script), face.isDownloadable { library.download(face) }
                        }), options: faces.map(\.id)) { id in faces.first { $0.id == id }.map(library.menuTitle) ?? "" }
                }
            } footer: {
                SettingsFooter("A book uses the font of its own language.")
            }
        }
        .settingsPage("Fonts", systemImage: "textformat")
    }
}
#endif
