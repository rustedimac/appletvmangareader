import SwiftUI
import MangaCore

/// The active profile's default reader settings: what every reader shares,
/// then manga, PDFs and books on a page each (John, 2026-12-21). Series
/// that were changed from the in-reader menu keep their own settings.
struct ReaderDefaultsView: View {
    @Environment(AppModel.self) private var model
    /// Apple TV: Reset to Defaults waits for OK.
    @State private var confirmsReset = false

    /// iPhone and iPad reset at once and offer Undo; Apple TV asks first.
    private func reset() {
        if Platform.isTV {
            confirmsReset = true
            return
        }
        let previous = model.readerDefaults
        model.readerDefaults = ReaderDefaults()
        model.offerUndo("Reader settings reset to defaults", as: "Reset to Defaults", while: { [model] in model.readerDefaults }, redo: { [model] in model.readerDefaults = $0 }) { [model] in
            model.readerDefaults = previous
        }
    }

    private static let seriesHelp = "Changes made while reading apply to that series only."
    private static let resetHelp = "Resets All Readers, Manga and PDF. Books keep their settings."

    #if targetEnvironment(macCatalyst)
    @AppStorage(MacReaderPartPicker.key) private var part = ReaderPart.allReaders

    /// One page: the part's own, with the choice of part on top.
    var body: some View {
        switch part {
        case .allReaders: AllReadersDefaultsPage()
        case .manga: PageDefaultsPage(isPDF: false)
        case .pdf: PageDefaultsPage(isPDF: true)
        case .books: BookDefaultsPage()
        }
    }
    #else
    var body: some View {
        SettingsForm {
            Section {
                SettingsLink {
                    AllReadersDefaultsPage()
                } label: {
                    Label("All Readers", panelImage: "slider.horizontal.3").settingsLinkChevron()
                }
                .accessibilityIdentifier("readerDefaults.allReaders")
                .settingsHelp("All Readers", Self.seriesHelp)
                SettingsLink {
                    PageDefaultsPage(isPDF: false)
                } label: {
                    Label("Manga", panelImage: "book").settingsLinkChevron()
                }
                .accessibilityIdentifier("readerDefaults.manga")
                .settingsHelp("Manga", Self.seriesHelp)
                SettingsLink {
                    PageDefaultsPage(isPDF: true)
                } label: {
                    Label("PDF", panelImage: "doc").settingsLinkChevron()
                }
                .accessibilityIdentifier("readerDefaults.pdf")
                .settingsHelp("PDF", Self.seriesHelp)
                SettingsLink {
                    BookDefaultsPage()
                } label: {
                    Label("Books", panelImage: "character.book.closed").settingsLinkChevron()
                }
                .accessibilityIdentifier("readerDefaults.books")
                .settingsHelp("Books", Self.seriesHelp)
            } footer: {
                SettingsFooter(Self.seriesHelp)
            }

            Section {
                Button("Reset to Defaults") { reset() }
                    // Greyed when there is nothing to reset (Apple TV keeps it
                    // focusable, the last stop on the page).
                    .disabled(!Platform.isTV && model.readerDefaults == ReaderDefaults())
                    .settingsRow("readerDefaults.reset")
                    .settingsHelp("Reset to Defaults", Self.resetHelp)
                    .alert("Reset reader settings to their defaults?", isPresented: $confirmsReset) {
                        Button("Reset", role: .destructive) { model.readerDefaults = ReaderDefaults() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Series you changed yourself keep their own settings.")
                    }
                    .returnCancels(confirmsReset)
            } footer: {
                SettingsFooter(Self.resetHelp)
            }
        }
        .settingsPage("Default Reader Settings", systemImage: "book")
    }
    #endif
}

/// What manga, comics and PDFs share: taps and zoom, what shows around a
/// page, Look Up, Apple Pencil and preloading. Saved in the profile's
/// `defaultReaderSettings`; PDFs read these from there too
/// (`ReaderSettings.withPages(of:)`).
private struct AllReadersDefaultsPage: View {
    #if targetEnvironment(macCatalyst)
    @AppStorage(MacPageScroll.turnsPagesKey) private var scrollTurnsPages = true
    @AppStorage(MacReadingWindowModel.hidesPointerKey) private var hidesPointer = true
    @AppStorage(MacReadingWindowModel.clickTurnsKey) private var clickTurnsPages = false
    @AppStorage(MacReadingWindowModel.keepsSmallOnTopKey) private var keepsSmallOnTop = true
    #endif
    @Environment(AppModel.self) private var model
    #if os(iOS)
    @AppStorage(LookupHold.key) private var lookupHold = LookupHold.standard
    @AppStorage(LookupModelPick.key) private var lookupModelPick = LookupModelPick.standard
    @AppStorage(LookupChipColors.key) private var lookupChipColors = LookupChipColors.standard
    @AppStorage(LookupRecents.key) private var lookupRecents = LookupRecents.standard
    #endif

    private var settings: Binding<ReaderSettings> {
        Binding(get: { model.defaultReaderSettings }, set: { model.setDefaultReaderSettings($0) })
    }

    #if os(iOS)
    /// `ReaderSettings.tapsTurn`, live.
    private var clicksTurn: Bool {
        #if targetEnvironment(macCatalyst)
        clickTurnsPages
        #else
        true
        #endif
    }

    #if !targetEnvironment(macCatalyst)
    private var tapZonesRow: some View {
        // Layout and Invert on their own page with a live diagram
        // (John, 2026-12-21).
        SettingsLink {
            TapZonesPage(zones: settings.tapZones, invert: settings.tapZoneInvert,
                         mode: model.defaultReaderSettings.mode, direction: model.defaultReaderSettings.direction)
        } label: {
            HStack {
                Text(ReaderMenuItem.tapZones.title).lineLimit(1) // full-text: fixed label
                Spacer()
                Text(model.defaultReaderSettings.tapZonesSummary)
                    .lineLimit(1) // full-text: the page shows it in full
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("readerDefaults.tapZones")
    }
    #endif
    #endif

    var body: some View {
        SettingsForm {
            #if targetEnvironment(macCatalyst)
            MacReaderPartPicker()
            #endif
            #if os(tvOS)
            Section {
                // Half Page (`HalfPageZoom`) follows the magnifications.
                SettingsPicker(ReaderMenu.title(.zoom), selection: zoomChoice,
                               options: Self.zoomOptions(current: model.defaultReaderSettings),
                               systemImage: "plus.magnifyingglass",
                               footnote: ReaderMenuOptions.halfPageFootnote) { $0.title }
                    .settingsRow("readerDefaults.zoomScale")
                    .settingsHelp(ReaderMenu.title(.zoom), "Click to zoom, Menu to zoom out.")
                Toggle(ReaderMenuItem.keepZoom.title, isOn: settings.keepZoom)
                    .accessibilityIdentifier("readerDefaults.keepZoom")
                    .settingsHelp(.keepZoom, in: model.defaultReaderSettings)
                Toggle(ReaderMenuItem.naturalScrolling.title, isOn: settings.naturalScrolling)
                    .accessibilityIdentifier("readerDefaults.naturalScrolling")
                    .settingsHelp(.naturalScrolling, in: model.defaultReaderSettings)
            } header: {
                SettingsHeader(ReaderMenuGroup.touch.title(touch: false), systemImage: ReaderMenuGroup.touch.icon)
            }

            Section {
                Toggle(ReaderMenuItem.directionCue.title, isOn: settings.showsDirectionCue)
                    .settingsRow("readerDefaults.directionCue")
                    .settingsHelp(.directionCue, in: model.defaultReaderSettings)
                // The page timer's border (`PageTimerBorder`), Apple TV's
                // page reader only.
                SettingsPicker(ReaderMenuItem.pageTimerBorder.title, selection: settings.pageTimerBorder,
                               options: PageTimerBorder.allCases, systemImage: "timer",
                               footnote: ReaderMenuOptions.pageTimerBorderFootnote) { $0.title }
                    .accessibilityIdentifier("readerDefaults.pageTimerBorder")
                    .settingsHelp(ReaderMenuItem.pageTimerBorder.title, ReaderMenuOptions.pageTimerBorderFootnote)
            } header: {
                SettingsHeader(ReaderMenuSection.display.title, systemImage: ReaderMenuGroup.display.icon)
            }
            #else
            Section {
                #if targetEnvironment(macCatalyst)
                Toggle("Click to Turn Manga Pages", isOn: $clickTurnsPages)
                    .settingsRow("readerDefaults.clickTurnsPages")
                if clickTurnsPages { MacClickZones(settings: settings) }
                #else
                tapZonesRow
                #endif
                #if targetEnvironment(macCatalyst)
                Toggle("Two-Finger Swipe Turns Pages", isOn: $scrollTurnsPages)
                    .settingsRow("readerDefaults.scrollTurnsPages")
                Toggle("Hide Pointer While Reading", isOn: $hidesPointer)
                    .settingsRow("readerDefaults.hidesPointer")
                #else
                Toggle(ReaderMenuItem.brightnessSlide.title, isOn: settings.brightnessSlide)
                    .accessibilityIdentifier("readerDefaults.brightnessSlide")
                #endif
                SettingsPicker(ReaderMenuItem.doubleTapZoom.title, selection: settings.doubleTapZoom,
                               options: model.defaultReaderSettings.doubleTapChoices(tapsTurn: clicksTurn),
                               systemImage: "hand.tap") { $0.title(tapsTurn: clicksTurn) }
                    .settingsRow("readerDefaults.doubleTapZoom")
                // How far a double tap zooms: nothing to set when it's off.
                if model.defaultReaderSettings.doubleTapZoom != .off {
                    SettingsPicker(ReaderMenuItem.zoom.touchTitle, selection: settings.zoomScale,
                                   options: PageDefaultsPage.options(ReaderMenuOptions.zoomScales,
                                                         current: model.defaultReaderSettings.zoomScale),
                                   systemImage: "plus.magnifyingglass") { ReaderMenuOptions.zoomLabel($0) }
                        .settingsRow("readerDefaults.zoomScale")
                }
                // Only an open folding iPhone puts the bars on one half.
                if FoldLine.current != nil {
                    Toggle("Left-handed", isOn: Binding(get: { FoldLine.leftHanded }, set: { FoldLine.leftHanded = $0 }))
                        .accessibilityIdentifier("readerDefaults.leftHanded")
                }
            } header: {
                SettingsHeader(ReaderMenuSection.touch.title)
            } footer: {
                if !Platform.isMac || clicksTurn { SettingsFooter((Platform.isMac ? "For Double-Click to Zoom, Center Only keeps page turns instant."
                    : "Slide for Brightness works along the page's side edges. For Double Tap to Zoom, Center Only keeps page turns instant.")
                    + (FoldLine.current == nil ? "" : " Left-handed: held open wide, the reader's controls sit on the left half instead of the right.")) }
            }

            Section {
                Toggle(ReaderMenuItem.directionCue.title, isOn: settings.showsDirectionCue)
                    .settingsRow("readerDefaults.directionCue")
                Toggle(ReaderMenuItem.progressStrip.title, isOn: settings.showsProgressStrip)
                    .settingsRow("readerDefaults.progressStrip")
                #if targetEnvironment(macCatalyst)
                if !model.isGuest {
                    Toggle("Keep Small Windows on Top", isOn: $keepsSmallOnTop)
                        .settingsRow("readerDefaults.keepsSmallOnTop")
                }
                #endif
                if Platform.canLockOrientation {
                    SettingsPicker(ReaderMenuItem.orientationLock.title, selection: settings.orientationLock,
                                   options: OrientationLock.allCases, systemImage: "rectangle.portrait.rotate") { $0.title }
                        .accessibilityIdentifier("readerDefaults.orientationLock")
                }
            } header: {
                SettingsHeader(ReaderMenuSection.display.title)
            } footer: {
                SettingsFooter("Direction Arrow briefly shows which way to read when a book opens. Chapter Progress Bar shows while the controls are hidden.")
            }

            // Japanese word lookup (docs/LOOKUP.md): iPhone and iPad only.
            Section {
                Toggle(ReaderMenuItem.lookUp.title, isOn: settings.lookUp)
                    .settingsRow("readerDefaults.lookUp")
                SettingsPicker(ReaderMenuItem.lookUpPageLanguage.title, selection: settings.lookUpPageLanguage,
                               options: LookUpPageLanguage.allCases, systemImage: "text.viewfinder") { $0.title }
                    .settingsRow("readerDefaults.lookUpPageLanguage")
                SettingsPicker("Translate Into", selection: settings.lookUpLanguage,
                               options: [LookupLanguage.device] + LookupLanguage.targets(), systemImage: "globe") {
                    $0.isEmpty ? "\(Platform.isMac ? "System" : "Device") Language (\(LookupLanguage.name(LookupLanguage.resolve($0))))" : LookupLanguage.name($0)
                }
                .settingsRow("readerDefaults.lookUpLanguage")
                SettingsPicker(Platform.isMac ? "Click-and-Hold Time" : "Hold Time", selection: Binding(get: { LookupHold.nearest(lookupHold) }, set: { lookupHold = $0 }), options: LookupHold.options,
                               systemImage: "hand.tap") { LookupHold.label($0) }
                    .settingsRow("readerDefaults.lookUpHold")
                SettingsLink {
                    LookupChipColorsPage()
                } label: {
                    SettingsValueLabel("Word Chip Colors", panelImage: "paintpalette", value: lookupChipColors.title)
                }
                .settingsRow("readerDefaults.lookUpChipColors")
                if LookupModelPick.isEligibleDevice {
                    Toggle(isOn: $lookupModelPick) {
                        Label("Apple Intelligence", panelImage: "apple.intelligence")
                    }
                    .settingsRow("readerDefaults.lookUpModelPick")
                }
                Toggle(isOn: $lookupRecents) {
                    Label("Keep Recently Looked Up", panelImage: "clock.arrow.circlepath")
                }
                .settingsRow("readerDefaults.lookUpRecents")
                SettingsLink {
                    LookupVoiceSettingsView()
                } label: {
                    Label("Voice", panelImage: "speaker.wave.2")
                }
                .settingsRow("readerDefaults.lookUpVoice")
                SettingsLink {
                    LookupSettingsView()
                } label: {
                    Label(Platform.isMac ? "Dictionaries" : "Dictionary", panelImage: "character.book.closed")
                }
                .settingsRow("readerDefaults.lookUpDictionary")
            } header: {
                SettingsHeader(Platform.lookUpGroup)
            } footer: {
                SettingsFooter((Platform.isMac ? "Right-click Japanese or Korean text, or point at it and press ⌃⌘D, to see" : "Hold a finger on Japanese or Korean text to see") + DeviceName.words(" its words, readings and meanings. Page Language: Automatic tells Japanese from Korean. Each needs a dictionary, downloaded once.") + (LookupModelPick.isEligibleDevice ? " Apple Intelligence puts the likeliest meaning first, on this \(Platform.isMac ? "Mac" : "device")." : ""))
            }

            // Annotations (docs/ANNOTATIONS.md): the Pencil setting is for
            // iPad only; on iPhone a finger draws, only while annotating.
            if Platform.isPad {
                Section {
                    SettingsPicker(ReaderMenuItem.pencilDraws.title, selection: settings.pencilDraws,
                                   options: ApplePencilDraws.allCases, systemImage: "applepencil") { $0.title }
                        .accessibilityIdentifier("readerDefaults.pencilDraws")
                } header: {
                    SettingsHeader("Annotations")
                } footer: {
                    SettingsFooter("While Annotating draws only when Annotate is on, so the Pencil turns pages the rest of the time.")
                }
            }
            #endif

            if !model.isGuest {
                PreloadSettingsSection()
            }
            #if targetEnvironment(macCatalyst)
            MacReaderReset(part: .allReaders)
            #endif
        }
        .settingsPage(Platform.isMac ? "Reader" : "All Readers", systemImage: "slider.horizontal.3")
    }

    #if os(tvOS)
    /// The zoom row on Apple TV: magnification or Half Page. One row sets
    /// both `settings.zoomScale` and `settings.halfPageZoom`.
    private var zoomChoice: Binding<ZoomChoice> {
        Binding(get: { model.defaultReaderSettings.zoomChoice(halfPageAvailable: true) },
                set: { model.setDefaultReaderSettings(model.defaultReaderSettings.with(zoomChoice: $0)) })
    }

    private static func zoomOptions(current: ReaderSettings) -> [ZoomChoice] {
        PageDefaultsPage.options(ReaderMenuOptions.zoomScales, current: current.zoomScale).map(ZoomChoice.scale) + [.halfPage]
    }
    #endif
}

/// How pages open: manga and comics, or PDFs, which start as a copy of
/// manga's, left to right, and go their own way from the first change
/// (`AppState.pdfReaderSettings(profile:)`).
private struct PageDefaultsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    let isPDF: Bool

    private static let widths: [Double] = [0.4, 0.5, 0.6, 0.75, 0.9, 1.0]
    private static let steps: [Double] = [0.5, 0.75, 0.9]

    private var settings: Binding<ReaderSettings> {
        isPDF ? Binding(get: { model.pdfReaderSettings }, set: { model.setPDFReaderSettings($0) })
            : Binding(get: { model.defaultReaderSettings }, set: { model.setDefaultReaderSettings($0) })
    }

    /// Picture Presets (gated, `PicturePresetsPage`): its value is the
    /// preset these picture settings match.
    @ViewBuilder
    private var picturePresetsRow: some View {
        if featureAccess.isUnlocked(.picturePresets) {
            SettingsLink {
                PicturePresetsPage(picture: settings.picture)
            } label: {
                HStack {
                    Text("Picture Presets").lineLimit(1) // full-text: fixed label
                    Spacer()
                    Text(PicturePreset.matching(settings.wrappedValue.picture, in: model.picturePresets)?.name
                         ?? (Platform.isMac && settings.wrappedValue.picture.onThisDevice.isDefault ? "Original" : "Custom"))
                        .lineLimit(1) // full-text: the page lists it
                        .foregroundStyle(.secondary)
                }
                .settingsLinkChevron()
            }
            .settingsRow("readerDefaults.picturePresets")
        }
    }

    var body: some View {
        SettingsForm {
            #if targetEnvironment(macCatalyst)
            MacReaderPartPicker()
            #endif
            #if os(tvOS)
            // The same groups, in the same order, as the reader's menu
            // (MangaCore `ReaderMenuOptions.plan`); its Zoom is on All Readers.
            Section {
                SettingsPicker(ReaderMenuItem.mode.title, selection: settings.mode, options: ReadingMode.allCases,
                               systemImage: "book") { $0.title }
                    .settingsRow("readerDefaults.mode")
                SettingsPicker(ReaderMenuItem.layout.title, selection: settings.layout, options: PageLayout.options(touch: !Platform.isTV),
                               systemImage: "book.pages") { $0.title }
                    .settingsRow("readerDefaults.layout")
                SettingsPicker(ReaderMenuItem.direction.title, selection: settings.direction, options: ReadingDirection.allCases,
                               systemImage: "arrow.left.arrow.right") { $0.title }
                    .settingsRow("readerDefaults.direction")
                Toggle(ReaderMenuItem.firstPageAlone.title, isOn: settings.firstPageAlone)
                    .settingsRow("readerDefaults.firstPageAlone")
                    .settingsHelp(.firstPageAlone, in: settings.wrappedValue)
                SettingsPicker(ReaderMenuItem.fit.title, selection: settings.fit, options: PageFit.allCases,
                               systemImage: "arrow.up.left.and.arrow.down.right") { $0.title }
                    .settingsRow("readerDefaults.fit")
            } header: {
                SettingsHeader("Reading", systemImage: "book")
            }

            Section {
                Toggle(ReaderMenuItem.cropBorders.title, isOn: settings.cropBorders)
                    .settingsRow("readerDefaults.cropBorders")
                Toggle(ReaderMenuItem.splitWidePages.title, isOn: settings.splitWidePages)
                    .settingsRow("readerDefaults.splitWidePages")
                    .settingsHelp(.splitWidePages, in: settings.wrappedValue)
                // 4-koma strips are a manga thing.
                if !isPDF {
                    SettingsPicker(ReaderMenuItem.fourKoma.title, selection: settings.fourKoma,
                                   options: FourKoma.allCases, systemImage: "rectangle.split.1x2") { $0.title }
                        .settingsRow("readerDefaults.fourKoma")
                        .settingsHelp(ReaderMenuItem.fourKoma.title, FourKoma.help)
                    if settings.wrappedValue.fourKoma != .off {
                        SettingsPicker(ReaderMenuItem.komaView.title, selection: settings.komaView,
                                       options: KomaView.choices(tv: true), systemImage: "rectangle.split.2x1") { $0.title(tv: true) }
                            .settingsRow("readerDefaults.komaView")
                    }
                }
                SettingsPicker(ReaderMenuItem.background.title, selection: settings.background, options: ReaderBackground.allCases,
                               systemImage: "circle.lefthalf.filled") { $0.title }
                    .settingsRow("readerDefaults.background")
                Toggle(ReaderMenuItem.dimInDarkMode.title, isOn: settings.dimsInDarkMode)
                    .settingsRow("readerDefaults.dimInDarkMode")
                    .settingsHelp(.dimInDarkMode, in: settings.wrappedValue)
            } header: {
                SettingsHeader(ReaderMenuGroup.display.title(touch: false), systemImage: ReaderMenuGroup.display.icon)
            }

            pictureSection

            verticalScrollSection
            #else
            // iPhone/iPad: the same groups, in the same order, as the
            // reader's options (MangaCore `ReaderMenuSection`), so a setting
            // is in the same place in both.
            Section(settingsHeader: ReaderMenuSection.reading.title) {
                SettingsPicker(ReaderMenuItem.mode.title, selection: settings.mode, options: ReadingMode.allCases,
                               systemImage: "book") { $0.title }
                    .settingsRow("readerDefaults.mode")
                SettingsPicker(ReaderMenuItem.direction.title, selection: settings.direction, options: ReadingDirection.allCases,
                               systemImage: "arrow.left.arrow.right") { $0.title }
                    .settingsRow("readerDefaults.direction")
            }

            Section {
                SettingsPicker(ReaderMenuItem.layout.title, selection: settings.layout, options: PageLayout.options(touch: true),
                               systemImage: "book.pages") { $0.title }
                    .settingsRow("readerDefaults.layout")
                Toggle(ReaderMenuItem.firstPageAlone.title, isOn: settings.firstPageAlone)
                    .settingsRow("readerDefaults.firstPageAlone")
                Toggle(ReaderMenuItem.splitWidePages.title, isOn: settings.splitWidePages)
                    .settingsRow("readerDefaults.splitWidePages")
                // 4-koma strips are a manga thing.
                if !isPDF {
                    SettingsPicker(ReaderMenuItem.fourKoma.title, selection: settings.fourKoma,
                                   options: FourKoma.allCases, systemImage: "rectangle.split.1x2") { $0.title }
                        .settingsRow("readerDefaults.fourKoma")
                    if Platform.isPadOrMac, settings.wrappedValue.fourKoma != .off {
                        SettingsPicker(ReaderMenuItem.komaView.title, selection: settings.komaView,
                                       options: KomaView.choices(tv: false), systemImage: "rectangle.split.2x1") { $0.title }
                            .settingsRow("readerDefaults.komaView")
                    }
                }
            } header: {
                SettingsHeader(ReaderMenuSection.pages.title)
            } footer: {
                SettingsFooter("Automatic shows two pages side by side in \(Platform.isMac ? "a wide window" : "landscape"). Showing the first page alone keeps later spreads paired correctly."
                               + (Platform.isMac && !isPDF ? "\n\nPage Layout is this Mac's own." : "")
                               + (isPDF ? "" : "\n\nPanel by Panel: \(FourKoma.help)"))
            }

            Section {
                SettingsPicker(ReaderMenuItem.fit.title, selection: settings.fit, options: PageFit.allCases,
                               systemImage: "arrow.up.left.and.arrow.down.right") { $0.title }
                    .settingsRow("readerDefaults.fit")
                Toggle(ReaderMenuItem.cropBorders.title, isOn: settings.cropBorders)
                    .settingsRow("readerDefaults.cropBorders")
                SettingsPicker(ReaderMenuItem.background.title, selection: settings.background, options: ReaderBackground.allCases,
                               systemImage: "circle.lefthalf.filled") { $0.title }
                    .settingsRow("readerDefaults.background")
                Toggle(ReaderMenuItem.dimInDarkMode.title, isOn: settings.dimsInDarkMode)
                    .settingsRow("readerDefaults.dimInDarkMode")
            } header: {
                SettingsHeader(ReaderMenuSection.display.title)
            } footer: {
                SettingsFooter("Dim in Dark Mode draws pages a little darker while the app is dark.")
            }

            verticalScrollSection

            pictureSection
            #endif
            #if targetEnvironment(macCatalyst)
            MacReaderReset(part: isPDF ? .pdf : .manga)
            #endif
        }
        .settingsPage(Platform.isMac ? "Reader" : isPDF ? "PDF" : "Manga", systemImage: isPDF ? "doc" : "book")
    }

    private static let pagedOnly = " Works in the paged reader only."

    private var pictureSection: some View {
        Section {
            picturePresetsRow
            SettingsPicker(PictureMenuItem.brightness.title, selection: settings.picture.brightness,
                           options: Self.options(PictureSettings.brightnessSteps,
                                                 current: settings.wrappedValue.picture.brightness),
                           systemImage: "sun.max") { PictureSettings.brightnessLabel($0) }
                .settingsRow("readerDefaults.brightness")
            SettingsPicker(PictureMenuItem.contrast.title, selection: settings.picture.contrast,
                           options: Self.options(PictureSettings.contrastSteps,
                                                 current: settings.wrappedValue.picture.contrast),
                           systemImage: "circle.righthalf.filled") { PictureSettings.contrastLabel($0) }
                .settingsRow("readerDefaults.contrast")
            SettingsPicker(PictureMenuItem.color.title, selection: settings.picture.color,
                           options: PictureColorMode.allCases, systemImage: "paintpalette") { $0.title }
                .settingsRow("readerDefaults.color")
            SettingsPicker(PictureMenuItem.tint.title, selection: settings.picture.tint,
                           options: PageTint.allCases, systemImage: "drop.halffull",
                           footnote: PictureFootnotes.tint) { $0.title }
                .settingsRow("readerDefaults.tint")
                .settingsHelp(PictureMenuItem.tint.title, PictureFootnotes.tint)
            SettingsPicker(PictureMenuItem.tone.title, selection: settings.picture.tone,
                           options: PictureTone.allCases, systemImage: "doc.plaintext",
                           footnote: PictureFootnotes.tone) { $0.title }
                .settingsRow("readerDefaults.tone")
                .settingsHelp(PictureMenuItem.tone.title, PictureFootnotes.tone + Self.pagedOnly)
            SettingsPicker(PictureMenuItem.denoise.title, selection: settings.picture.denoise,
                           options: PictureDenoise.allCases, systemImage: "aqi.medium",
                           footnote: PictureFootnotes.denoise) { $0.title }
                .settingsRow("readerDefaults.denoise")
                .settingsHelp(PictureMenuItem.denoise.title, PictureFootnotes.denoise + Self.pagedOnly)
            SettingsPicker(PictureMenuItem.sharpen.title, selection: settings.picture.sharpen,
                           options: PictureSharpen.allCases, systemImage: "wand.and.stars") { $0.title }
                .settingsRow("readerDefaults.sharpen")
                .settingsHelp(PictureMenuItem.sharpen.title, "Makes line art and lettering crisper." + Self.pagedOnly)
            SettingsPicker(PictureMenuItem.upscaling.title, selection: settings.picture.upscaling,
                           options: PictureUpscaling.allCases,
                           systemImage: "arrow.up.left.and.arrow.down.right.magnifyingglass") { $0.title }
                .settingsRow("readerDefaults.upscaling")
                .settingsHelp(PictureMenuItem.upscaling.title, PictureFootnotes.upscaling + Self.pagedOnly)
        } header: {
            SettingsHeader("Picture", systemImage: ReaderMenuGroup.picture.icon)
        } footer: {
            SettingsFooter("Scan Clean-Up is for yellowed or gray scans. It, Noise Reduction, Sharpen and Upscaling work in the paged reader only.")
        }
    }

    private var verticalScrollSection: some View {
        Section {
            SettingsPicker(ReaderMenuItem.webtoonWidth.title, selection: settings.webtoonWidth,
                           options: Self.options(Self.widths, current: settings.wrappedValue.webtoonWidth),
                           systemImage: "arrow.left.and.right") { Self.percent($0) }
                .settingsRow("readerDefaults.webtoonWidth")
            SettingsPicker(Platform.isTV || Platform.isMac ? "Scroll per Click" : "Scroll per Tap", selection: settings.webtoonScrollStep,
                           options: Self.options(Self.steps, current: settings.wrappedValue.webtoonScrollStep),
                           systemImage: "arrow.down.to.line") { "\(Self.percent($0)) of the screen" }
                .settingsRow("readerDefaults.webtoonScrollStep")
        } header: {
            SettingsHeader(ReaderMenuSection.verticalScroll.title, systemImage: "square.grid.3x1.below.line.grid.1x2")
        }
    }

    /// Preset values, plus the current one if it isn't a preset, so the
    /// picker always has a matching row.
    static func options(_ presets: [Double], current: Double) -> [Double] {
        presets.contains(current) ? presets : (presets + [current]).sorted()
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

/// EPUB and text books: how they read and how the text looks. The defaults
/// for the reader's rows of the same names.
private struct BookDefaultsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsForm {
            #if targetEnvironment(macCatalyst)
            MacReaderPartPicker()
            booksSection
            #endif
            Section {
                bookDirectionRow
                SettingsPicker(Platform.isMac ? "One Word Speed" : "Word by Word Speed",
                               selection: Binding(get: { model.bookSettings.wordsPerMinute },
                                                  set: { var s = model.bookSettings; s.wordsPerMinute = $0; model.setBookSettings(s) }),
                               options: WordByWord.speeds, systemImage: "text.word.spacing") { "\($0.formatted()) wpm" }
                    .settingsRow("readerDefaults.wordsPerMinute")
                Toggle("Timing by Word Length",
                       isOn: Binding(get: { model.bookSettings.timesWordLength },
                                     set: { var s = model.bookSettings; s.timesWordLength = $0; model.setBookSettings(s) }))
                    .settingsRow("readerDefaults.timesWordLength")
                #if os(iOS)
                SettingsPicker("Book Writing",
                               selection: Binding(get: { model.bookSettings.writing },
                                                  set: { var s = model.bookSettings; s.writing = $0; model.setBookSettings(s) }),
                               options: BookWriting.allCases, systemImage: "character.textbox") { $0.title }
                    .settingsRow("readerDefaults.bookWriting")
                #endif
            } header: {
                SettingsHeader("Reading", systemImage: "book")
            } footer: {
                SettingsFooter("Automatic follows a book's own direction and writing. \(Platform.isMac ? "One Word" : "Word by Word") shows a book one word at a time.")
            }

            if !Platform.isMac { booksSection }
            #if targetEnvironment(macCatalyst)
            MacReaderReset(part: .books)
            #endif
        }
        .settingsPage(Platform.isMac ? "Reader" : "Books", systemImage: "character.book.closed")
    }

    /// Books (EPUB and text) keep their own default direction: Left to
    /// Right, Right to Left, or Automatic (follows a Japanese book).
    private var bookDirectionRow: some View {
        SettingsPicker("Book Direction",
                       selection: Binding(get: { model.bookSettings.direction },
                                          set: { var s = model.bookSettings; s.direction = $0; model.setBookSettings(s) }),
                       options: BookDirection.allCases, systemImage: "arrow.left.arrow.right") { $0.title }
            .settingsRow("readerDefaults.bookDirection")
            .settingsHelp("Book Direction", "Automatic follows a book's own direction.")
    }

    /// How books (EPUB and text) look: the defaults for the reader's rows
    /// of the same names.
    private var booksSection: some View {
        Section {
            #if targetEnvironment(macCatalyst)
            MacBookTextRows()
            #endif
            SettingsPicker("Theme", selection: book(\.themeChoice), options: BookThemeChoice.allCases,
                           systemImage: "circle.lefthalf.filled") { $0.title }
                .settingsRow("readerDefaults.bookTheme")
                .settingsHelp("Theme", "Automatic follows the app's look.")
            if model.bookSettings.automaticTheme {
                SettingsPicker("Light Theme", selection: book(\.lightTheme), options: BookTheme.lightThemes,
                               systemImage: "sun.max") { $0.title }
                    .settingsRow("readerDefaults.bookLightTheme")
                SettingsPicker("Dark Theme", selection: book(\.darkTheme), options: BookTheme.darkThemes,
                               systemImage: "moon") { $0.title }
                    .settingsRow("readerDefaults.bookDarkTheme")
            }
            Toggle("Bold Text", isOn: book(\.boldText))
                .settingsRow("readerDefaults.bookBoldText")
            Toggle("Publisher Styles", isOn: book(\.publisherStyles))
                .settingsRow("readerDefaults.bookPublisherStyles")
                .settingsHelp("Publisher Styles", "The book's own look.")
            SettingsPicker("Margins", selection: book(\.margins), options: BookMargins.allCases,
                           systemImage: "arrow.left.and.right") { $0.title }
                .settingsRow("readerDefaults.bookMargins")
            SettingsPicker("First-line Indent", selection: book(\.firstLineIndent), options: BookIndent.allCases,
                           systemImage: "text.alignleft") { $0.title }
                .settingsRow("readerDefaults.bookIndent")
                .settingsHelp("First-line Indent", "Automatic follows the book.")
            Toggle("Hyphenation", isOn: book(\.hyphenation))
                .settingsRow("readerDefaults.bookHyphenation")
        } header: {
            SettingsHeader("Text", systemImage: "textformat.size.larger")
        } footer: {
            SettingsFooter("Publisher Styles is the book's own look. Automatic follows the app's look for Theme, and the book for First-line Indent.")
        }
    }

    private func book<T>(_ key: WritableKeyPath<BookSettings, T>) -> Binding<T> {
        Binding(get: { model.bookSettings[keyPath: key] },
                set: { var s = model.bookSettings; s[keyPath: key] = $0; model.setBookSettings(s) })
    }
}

/// Chapter preloading (docs/PRELOADING.md). These belong to this device,
/// not the profile, because the cache does; guests don't see them.
private struct PreloadSettingsSection: View {
    @State private var settings = ChapterPreloadSettings.load()
    @State private var usage = 0

    private var cache: ChapterPageCache? { ImagePipeline.shared.chapterCache }

    var body: some View {
        Section {
            Toggle("Preload Chapters", isOn: Binding(get: { settings.enabled }, set: { on in
                settings.enabled = on
                settings.save()
                // Off: nothing stays cached for it.
                if !on { cache?.removeAll() }
                refresh()
            }))
            .settingsRow("readerDefaults.preload")
            .settingsHelp("Preload Chapters", Self.preloadHelp)
            .onAppear(perform: refresh)
            SettingsPicker("Preload Cache", selection: Binding(get: { settings.cacheLimitMB }, set: { mb in
                settings.cacheLimitMB = mb
                settings.save()
                cache?.limit = settings.cacheLimitBytes
                refresh()
            }), options: Self.limits(current: settings.cacheLimitMB), systemImage: "internaldrive") {
                ChapterPreloadSettings.label(forLimit: $0)
            }
            .disabled(!settings.enabled)
            .settingsRow("readerDefaults.preloadCache")
            .settingsHelp("Preload Cache", usageHelp)
        } header: {
            SettingsHeader("Preloading", systemImage: "internaldrive")
        } footer: {
            SettingsFooter("\(Self.preloadHelp) \(usageHelp)")
        }
    }

    private static let preloadHelp = "The next chapter loads when you're 70% through, and the last three stay cached."
    private var usageHelp: String { "In use: \(Self.usageText(usage))." }

    private func refresh() { usage = cache?.usage ?? 0 }

    /// "0 MB" when empty (the system formatter says "Zero KB").
    private static func usageText(_ bytes: Int) -> String {
        bytes == 0 ? "0 MB" : ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private static func limits(current: Int) -> [Int] {
        let presets = ChapterPreloadSettings.cacheLimits
        return presets.contains(current) ? presets : (presets + [current]).sorted()
    }
}

private extension View {
    /// The same help as this setting's row in the reader's options.
    func settingsHelp(_ item: ReaderMenuItem, in settings: ReaderSettings) -> some View {
        settingsHelp(item.title, item.help(in: settings))
    }
}
