import SwiftUI
import MangaCore

/// The active profile's default reader settings. Series that were changed
/// from the in-reader menu keep their own settings.
struct ReaderDefaultsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    /// Apple TV: Reset to Defaults waits for OK.
    @State private var confirmsReset = false

    private static let widths: [Double] = [0.4, 0.5, 0.6, 0.75, 0.9, 1.0]
    private static let steps: [Double] = [0.5, 0.75, 0.9]
    #if os(iOS)
    @AppStorage(LookupHold.key) private var lookupHold = LookupHold.standard
    @AppStorage(LookupModelPick.key) private var lookupModelPick = LookupModelPick.standard
    @AppStorage(LookupChipColors.key) private var lookupChipColors = LookupChipColors.standard
    @AppStorage(LookupRecents.key) private var lookupRecents = LookupRecents.standard
    #endif

    private var settings: Binding<ReaderSettings> {
        Binding(get: { model.defaultReaderSettings }, set: { model.setDefaultReaderSettings($0) })
    }

    /// iPhone and iPad reset at once and offer Undo; Apple TV asks first.
    private func reset() {
        if Platform.isTV {
            confirmsReset = true
            return
        }
        let previous = model.defaultReaderSettings
        model.setDefaultReaderSettings(.default)
        model.undoCenter.post("Reader settings reset to defaults") { [model] in
            model.setDefaultReaderSettings(previous)
        }
    }

    /// Picture Presets (gated, `PicturePresetsPage`): its value is the
    /// preset the default picture settings match.
    @ViewBuilder
    private var picturePresetsRow: some View {
        if featureAccess.isUnlocked(.picturePresets) {
            NavigationLink {
                PicturePresetsPage()
            } label: {
                HStack {
                    Text("Picture Presets").lineLimit(1) // full-text: fixed label
                    Spacer()
                    Text(PicturePreset.matching(model.defaultReaderSettings.picture, in: model.picturePresets)?.name ?? "Custom")
                        .lineLimit(1) // full-text: the page lists it
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("readerDefaults.picturePresets")
        }
    }

    var body: some View {
        Form {
            #if os(tvOS)
            Section {
                SettingsPicker(ReaderMenuItem.mode.title, selection: settings.mode, options: ReadingMode.allCases,
                               systemImage: "book") { $0.title }
                    .accessibilityIdentifier("readerDefaults.mode")
                SettingsPicker(ReaderMenuItem.direction.title, selection: settings.direction, options: ReadingDirection.allCases,
                               systemImage: "arrow.left.arrow.right") { $0.title }
                    .accessibilityIdentifier("readerDefaults.direction")
                bookDirectionRow
                SettingsPicker(ReaderMenuItem.background.title, selection: settings.background, options: ReaderBackground.allCases,
                               systemImage: "circle.lefthalf.filled") { $0.title }
                    .accessibilityIdentifier("readerDefaults.background")
                Toggle(ReaderMenuItem.directionCue.title, isOn: settings.showsDirectionCue)
                    .accessibilityIdentifier("readerDefaults.directionCue")
            } header: {
                SettingsHeader("Reading")
            } footer: {
                SettingsFooter("Book Direction is for EPUB and text books; Automatic follows a Japanese book's own direction. Direction Arrow shows which way a book reads for a moment when it opens. Series you change in the reader keep their own setting.")
            }

            booksSection

            Section {
                SettingsPicker(ReaderMenuItem.layout.title, selection: settings.layout, options: PageLayout.options(touch: !Platform.isTV),
                               systemImage: "book.pages") { $0.title }
                    .accessibilityIdentifier("readerDefaults.layout")
                Toggle(ReaderMenuItem.firstPageAlone.title, isOn: settings.firstPageAlone)
                    .accessibilityIdentifier("readerDefaults.firstPageAlone")
                SettingsPicker(ReaderMenuItem.fit.title, selection: settings.fit, options: PageFit.allCases,
                               systemImage: "arrow.up.left.and.arrow.down.right") { $0.title }
                    .accessibilityIdentifier("readerDefaults.fit")
                Toggle(ReaderMenuItem.cropBorders.title, isOn: settings.cropBorders)
                    .accessibilityIdentifier("readerDefaults.cropBorders")
                // Half Page (`HalfPageZoom`) follows the magnifications.
                SettingsPicker(ReaderMenu.title(.zoom), selection: zoomChoice,
                               options: Self.zoomOptions(current: model.defaultReaderSettings),
                               systemImage: "plus.magnifyingglass",
                               footnote: ReaderMenuOptions.halfPageFootnote) { $0.title }
                    .accessibilityIdentifier("readerDefaults.zoomScale")
                // Apple TV for now: on touch screens a zoomed page doesn't turn.
                if Platform.isTV {
                    Toggle(ReaderMenuItem.keepZoom.title, isOn: settings.keepZoom)
                        .accessibilityIdentifier("readerDefaults.keepZoom")
                    Toggle(ReaderMenuItem.naturalScrolling.title, isOn: settings.naturalScrolling)
                        .accessibilityIdentifier("readerDefaults.naturalScrolling")
                }
                Toggle(ReaderMenuItem.splitWidePages.title, isOn: settings.splitWidePages)
                    .accessibilityIdentifier("readerDefaults.splitWidePages")
                SettingsPicker(ReaderMenuItem.fourKoma.title, selection: settings.fourKoma,
                               options: FourKoma.defaultChoices, systemImage: "rectangle.split.1x2") { $0.title }
                    .accessibilityIdentifier("readerDefaults.fourKoma")
                if model.defaultReaderSettings.fourKoma != .off {
                    SettingsPicker(ReaderMenuItem.komaView.title, selection: settings.komaView,
                                   options: KomaView.choices(tv: true), systemImage: "rectangle.split.2x1") { $0.title(tv: true) }
                        .accessibilityIdentifier("readerDefaults.komaView")
                }
                // The page timer's border (`PageTimerBorder`), Apple TV's
                // page reader only.
                SettingsPicker(ReaderMenuItem.pageTimerBorder.title, selection: settings.pageTimerBorder,
                               options: PageTimerBorder.allCases, systemImage: "timer",
                               footnote: ReaderMenuOptions.pageTimerBorderFootnote) { $0.title }
                    .accessibilityIdentifier("readerDefaults.pageTimerBorder")
            } header: {
                SettingsHeader("Paged")
            } footer: {
                SettingsFooter("The first page is usually the cover, so showing it alone keeps the spreads that follow paired correctly. Crop borders trims white or black margins. Fit Width fills the screen's width and scrolls with up and down. Click while reading to zoom; press Menu to zoom out. Keep Zoom stays zoomed in when the page turns. Split wide pages shows a scanned two-page spread one half at a time in single-page layout. 4-Koma Panels zooms in on two panels of a four-panel strip at a time in single-page layout (press down for the next two, up to go back): for series tagged 4-Koma on the server, for every series (Automatic), or never. 4-Koma View Side by Side (experimental) shows a whole strip as two columns of two panels. Timer Border fades in around the screen in the last 5 seconds of the page timer.")
            }

            Section {
                picturePresetsRow
                // Apple TV only: iPhone and iPad use the screen's own
                // brightness (a slide up or down on a paged page).
                if Platform.isTV {
                    SettingsPicker(PictureMenuItem.brightness.title, selection: settings.picture.brightness,
                                   options: Self.options(PictureSettings.brightnessSteps,
                                                         current: model.defaultReaderSettings.picture.brightness),
                                   systemImage: "sun.max") { PictureSettings.brightnessLabel($0) }
                        .accessibilityIdentifier("readerDefaults.brightness")
                }
                SettingsPicker(PictureMenuItem.contrast.title, selection: settings.picture.contrast,
                               options: Self.options(PictureSettings.contrastSteps,
                                                     current: model.defaultReaderSettings.picture.contrast),
                               systemImage: "circle.righthalf.filled") { PictureSettings.contrastLabel($0) }
                    .accessibilityIdentifier("readerDefaults.contrast")
                SettingsPicker(PictureMenuItem.color.title, selection: settings.picture.color,
                               options: PictureColorMode.allCases, systemImage: "paintpalette") { $0.title }
                    .accessibilityIdentifier("readerDefaults.color")
                SettingsPicker(PictureMenuItem.tint.title, selection: settings.picture.tint,
                               options: PageTint.allCases, systemImage: "drop.halffull",
                               footnote: PictureFootnotes.tint) { $0.title }
                    .accessibilityIdentifier("readerDefaults.tint")
                SettingsPicker(PictureMenuItem.tone.title, selection: settings.picture.tone,
                               options: PictureTone.allCases, systemImage: "doc.plaintext",
                               footnote: PictureFootnotes.tone) { $0.title }
                    .accessibilityIdentifier("readerDefaults.tone")
                SettingsPicker(PictureMenuItem.denoise.title, selection: settings.picture.denoise,
                               options: PictureDenoise.allCases, systemImage: "aqi.medium",
                               footnote: PictureFootnotes.denoise) { $0.title }
                    .accessibilityIdentifier("readerDefaults.denoise")
                SettingsPicker(PictureMenuItem.sharpen.title, selection: settings.picture.sharpen,
                               options: PictureSharpen.allCases, systemImage: "wand.and.stars") { $0.title }
                    .accessibilityIdentifier("readerDefaults.sharpen")
                SettingsPicker(PictureMenuItem.upscaling.title, selection: settings.picture.upscaling,
                               options: PictureUpscaling.allCases,
                               systemImage: "arrow.up.left.and.arrow.down.right.magnifyingglass") { $0.title }
                    .accessibilityIdentifier("readerDefaults.upscaling")
            } header: {
                SettingsHeader("Picture")
            } footer: {
                SettingsFooter(Platform.isTV
                     ? "Page Tone tints every page in both readers. Scan Clean-Up, Noise Reduction, Sharpen and Upscaling apply in the paged reader and work on this device; Scan Clean-Up only changes old scans with yellowed or gray paper. Sharp (Lanczos) enlarges low-resolution scans to fill a 4K screen."
                     : "Page Tone tints every page in both readers. Scan Clean-Up, Noise Reduction, Sharpen and Upscaling apply in the paged reader and work on this device; Scan Clean-Up only changes old scans with yellowed or gray paper. Sharp (Lanczos) enlarges low-resolution scans to fill the screen.")
            }

            Section(settingsHeader: "Vertical Scroll") {
                SettingsPicker(ReaderMenuItem.webtoonWidth.title, selection: settings.webtoonWidth,
                               options: Self.options(Self.widths, current: model.defaultReaderSettings.webtoonWidth),
                               systemImage: "arrow.left.and.right") { Self.percent($0) }
                    .accessibilityIdentifier("readerDefaults.webtoonWidth")
                SettingsPicker(Platform.isTV ? "Scroll per Click" : "Scroll per Tap", selection: settings.webtoonScrollStep,
                               options: Self.options(Self.steps, current: model.defaultReaderSettings.webtoonScrollStep),
                               systemImage: "arrow.down.to.line") { "\(Self.percent($0)) of the screen" }
                    .accessibilityIdentifier("readerDefaults.webtoonScrollStep")
            }
            #else
            // iPhone/iPad: the same groups, in the same order, as the
            // reader's options (MangaCore `ReaderMenuSection`), so a setting
            // is in the same place in both.
            Section {
                SettingsPicker(ReaderMenuItem.mode.title, selection: settings.mode, options: ReadingMode.allCases,
                               systemImage: "book") { $0.title }
                    .accessibilityIdentifier("readerDefaults.mode")
                SettingsPicker(ReaderMenuItem.direction.title, selection: settings.direction, options: ReadingDirection.allCases,
                               systemImage: "arrow.left.arrow.right") { $0.title }
                    .accessibilityIdentifier("readerDefaults.direction")
                bookDirectionRow
                SettingsPicker("Word by Word Speed",
                               selection: Binding(get: { model.bookSettings.wordsPerMinute },
                                                  set: { var s = model.bookSettings; s.wordsPerMinute = $0; model.setBookSettings(s) }),
                               options: WordByWord.speeds, systemImage: "text.word.spacing") { "\($0) wpm" }
                    .accessibilityIdentifier("readerDefaults.wordsPerMinute")
                Toggle("Timing by Word Length",
                       isOn: Binding(get: { model.bookSettings.timesWordLength },
                                     set: { var s = model.bookSettings; s.timesWordLength = $0; model.setBookSettings(s) }))
                    .accessibilityIdentifier("readerDefaults.timesWordLength")
                SettingsPicker("Book Writing",
                               selection: Binding(get: { model.bookSettings.writing },
                                                  set: { var s = model.bookSettings; s.writing = $0; model.setBookSettings(s) }),
                               options: BookWriting.allCases, systemImage: "character.textbox") { $0.title }
                    .accessibilityIdentifier("readerDefaults.bookWriting")
            } header: {
                SettingsHeader(ReaderMenuSection.reading.title)
            } footer: {
                SettingsFooter("Book Direction and Book Writing are for EPUB and text books; Automatic follows a Japanese book's own direction and vertical text, which turns right to left. Word by Word shows a book one word at a time; with Timing by Word Length, long words stay up longer. Series you change in the reader keep their own settings.")
            }

            booksSection

            Section {
                SettingsPicker(ReaderMenuItem.layout.title, selection: settings.layout, options: PageLayout.options(touch: true),
                               systemImage: "book.pages") { $0.title }
                    .accessibilityIdentifier("readerDefaults.layout")
                Toggle(ReaderMenuItem.firstPageAlone.title, isOn: settings.firstPageAlone)
                    .accessibilityIdentifier("readerDefaults.firstPageAlone")
                Toggle(ReaderMenuItem.splitWidePages.title, isOn: settings.splitWidePages)
                    .accessibilityIdentifier("readerDefaults.splitWidePages")
                SettingsPicker(ReaderMenuItem.fourKoma.title, selection: settings.fourKoma,
                               options: FourKoma.defaultChoices, systemImage: "rectangle.split.1x2") { $0.title }
                    .accessibilityIdentifier("readerDefaults.fourKoma")
                if Platform.isPad, model.defaultReaderSettings.fourKoma != .off {
                    SettingsPicker(ReaderMenuItem.komaView.title, selection: settings.komaView,
                                   options: KomaView.choices(tv: false), systemImage: "rectangle.split.2x1") { $0.title }
                        .accessibilityIdentifier("readerDefaults.komaView")
                }
            } header: {
                SettingsHeader(ReaderMenuSection.pages.title)
            } footer: {
                SettingsFooter("Automatic layout shows one page when the screen is upright and two side by side when it's turned. The first page is usually the cover, so showing it alone keeps the spreads that follow paired correctly. Split Wide Pages shows a scanned two-page spread one half at a time in single-page layout. 4-Koma Panels zooms in on two panels of a four-panel strip at a time in single-page layout: for series tagged 4-Koma on the server, for every series (Automatic; other pages show whole), or never. Each series can be turned on or off in the reader. On iPad, 4-Koma View shows a whole strip at a time with the one beside it faded, or two panels at a time.")
            }

            Section {
                SettingsPicker(ReaderMenuItem.fit.title, selection: settings.fit, options: PageFit.allCases,
                               systemImage: "arrow.up.left.and.arrow.down.right") { $0.title }
                    .accessibilityIdentifier("readerDefaults.fit")
                Toggle(ReaderMenuItem.cropBorders.title, isOn: settings.cropBorders)
                    .accessibilityIdentifier("readerDefaults.cropBorders")
                SettingsPicker(ReaderMenuItem.background.title, selection: settings.background, options: ReaderBackground.allCases,
                               systemImage: "circle.lefthalf.filled") { $0.title }
                    .accessibilityIdentifier("readerDefaults.background")
                Toggle(ReaderMenuItem.directionCue.title, isOn: settings.showsDirectionCue)
                    .accessibilityIdentifier("readerDefaults.directionCue")
                Toggle(ReaderMenuItem.progressStrip.title, isOn: settings.showsProgressStrip)
                    .accessibilityIdentifier("readerDefaults.progressStrip")
                if Platform.canLockOrientation {
                    SettingsPicker(ReaderMenuItem.orientationLock.title, selection: settings.orientationLock,
                                   options: OrientationLock.allCases, systemImage: "rectangle.portrait.rotate") { $0.title }
                        .accessibilityIdentifier("readerDefaults.orientationLock")
                }
            } header: {
                SettingsHeader(ReaderMenuSection.display.title)
            } footer: {
                SettingsFooter(Platform.canLockOrientation
                     ? "Fit Width fills the screen's width and scrolls up and down. Crop Borders trims white or black margins. Direction Arrow shows which way a book reads for a moment when it opens. Chapter Progress Bar shows a thin line at the bottom with how far you are in the chapter while the controls are hidden. Orientation keeps the reader upright or sideways while it's open."
                     : "Fit Width fills the screen's width and scrolls up and down. Crop Borders trims white or black margins. Direction Arrow shows which way a book reads for a moment when it opens. Chapter Progress Bar shows a thin line at the bottom with how far you are in the chapter while the controls are hidden.")
            }

            Section {
                // No "Default" (John, 2026-12-02); a saved one shows as the
                // layout it stands for.
                SettingsPicker(ReaderMenuItem.tapZones.title,
                               selection: Binding(get: { settings.tapZones.wrappedValue.resolved(for: model.defaultReaderSettings.mode) },
                                                  set: { settings.tapZones.wrappedValue = $0 }),
                               options: TapZones.choices, systemImage: "hand.tap") { $0.title }
                    .accessibilityIdentifier("readerDefaults.tapZones")
                    // A direction the new layout can't mirror leaves
                    // Invert Tap Zones, so no greyed-out choice stays picked.
                    .onChange(of: model.defaultReaderSettings.tapZones) { _, zones in
                        let limited = zones.resolved(for: model.defaultReaderSettings.mode)
                            .limiting(model.defaultReaderSettings.tapZoneInvert)
                        if limited != model.defaultReaderSettings.tapZoneInvert { settings.tapZoneInvert.wrappedValue = limited }
                    }
                // Nothing to mirror when every tap only shows the controls.
                if model.defaultReaderSettings.tapZones != .disabled {
                    // Greyed out where it would change nothing: Vertical
                    // with Right and Left, Horizontal with Edge (John,
                    // 2026-12-02).
                    let zones = model.defaultReaderSettings.tapZones.resolved(for: model.defaultReaderSettings.mode)
                    SettingsPicker(ReaderMenuItem.tapZoneInvert.title,
                                   selection: Binding(get: { zones.limiting(settings.tapZoneInvert.wrappedValue) },
                                                      set: { settings.tapZoneInvert.wrappedValue = $0 }),
                                   options: TapZoneInvert.allCases, systemImage: "arrow.left.and.right",
                                   isEnabled: { zones.allows($0) }) { $0.title }
                        .accessibilityIdentifier("readerDefaults.tapZoneInvert")
                }
                Toggle(ReaderMenuItem.brightnessSlide.title, isOn: settings.brightnessSlide)
                    .accessibilityIdentifier("readerDefaults.brightnessSlide")
                SettingsPicker(ReaderMenuItem.doubleTapZoom.title, selection: settings.doubleTapZoom,
                               options: DoubleTapZoom.allCases, systemImage: "hand.tap") { $0.title }
                    .accessibilityIdentifier("readerDefaults.doubleTapZoom")
                // How far a double tap zooms: nothing to set when it's off.
                if model.defaultReaderSettings.doubleTapZoom != .off {
                    SettingsPicker(ReaderMenuItem.zoom.touchTitle, selection: settings.zoomScale,
                                   options: Self.options(ReaderMenuOptions.zoomScales,
                                                         current: model.defaultReaderSettings.zoomScale),
                                   systemImage: "plus.magnifyingglass") { ReaderMenuOptions.zoomLabel($0) }
                        .accessibilityIdentifier("readerDefaults.zoomScale")
                }
            } header: {
                SettingsHeader(ReaderMenuSection.touch.title)
            } footer: {
                SettingsFooter("Tap Zones set where a tap turns back or forward; the rest of the page shows the controls. Default uses Right and Left for pages and L-Shape for vertical scrolling, mirrored for right-to-left books. Slide for Brightness (off by default): slide up or down along a page's side edge to set the screen's brightness. Double Tap to Zoom: Center Only keeps page turns instant, Everywhere makes them wait a moment for a second tap, Off leaves zooming to a pinch.")
            }

            // Japanese word lookup (docs/LOOKUP.md): iPhone and iPad only.
            Section {
                Toggle(ReaderMenuItem.lookUp.title, isOn: settings.lookUp)
                    .accessibilityIdentifier("readerDefaults.lookUp")
                SettingsPicker("Translate Into", selection: settings.lookUpLanguage,
                               options: [LookupLanguage.device] + LookupLanguage.targets(), systemImage: "globe") {
                    $0.isEmpty ? "Device Language (\(LookupLanguage.name(LookupLanguage.resolve($0))))" : LookupLanguage.name($0)
                }
                .accessibilityIdentifier("readerDefaults.lookUpLanguage")
                SettingsPicker("Hold Time", selection: Binding(get: { LookupHold.nearest(lookupHold) }, set: { lookupHold = $0 }), options: LookupHold.options,
                               systemImage: "hand.tap") { LookupHold.label($0) }
                    .accessibilityIdentifier("readerDefaults.lookUpHold")
                NavigationLink {
                    LookupChipColorsPage()
                } label: {
                    SettingsValueLabel("Word Chip Colors", panelImage: "paintpalette", value: lookupChipColors.title)
                }
                .accessibilityIdentifier("readerDefaults.lookUpChipColors")
                if LookupModelPick.isEligibleDevice {
                    Toggle(isOn: $lookupModelPick) {
                        Label("Apple Intelligence", panelImage: "apple.intelligence")
                    }
                    .accessibilityIdentifier("readerDefaults.lookUpModelPick")
                }
                Toggle(isOn: $lookupRecents) {
                    Label("Keep Recently Looked Up", panelImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("readerDefaults.lookUpRecents")
                NavigationLink {
                    LookupVoiceSettingsView()
                } label: {
                    Label("Voice", panelImage: "speaker.wave.2")
                }
                .accessibilityIdentifier("readerDefaults.lookUpVoice")
                NavigationLink {
                    LookupSettingsView()
                } label: {
                    Label("Dictionary", panelImage: "character.book.closed")
                }
                .accessibilityIdentifier("readerDefaults.lookUpDictionary")
            } header: {
                SettingsHeader("Japanese Look Up")
            } footer: {
                SettingsFooter("Hold a finger on Japanese text in a page to see the words of that speech bubble with their readings and meanings; only the text you hold is read. Word Chip Colors tints the word chips by JLPT level or part of speech, or leaves them grey; the ⓘ after the chips explains them. Taps still turn pages, and a hold anywhere else does nothing. Translate Into is the language for sentence translations, meanings and the panel's labels; a series you change it for keeps its own. Keep Recently Looked Up lists the words you look up under Collection > Word List > Recent, on this \(Platform.deviceName) only; turning it off keeps what's there until you clear it. It needs a dictionary, downloaded once." + (LookupModelPick.isEligibleDevice ? " Apple Intelligence (off unless you turn it on): Apple's on-device model reads the sentence and puts the meaning that likely fits first; nothing leaves this device." : ""))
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
                    SettingsFooter("Always draws the moment the Apple Pencil touches a page. While Annotating draws only while Annotate is on, so the Pencil turns pages and taps like a finger the rest of the time. Series you change in the reader keep their own setting.")
                }
            }

            Section(settingsHeader: ReaderMenuSection.verticalScroll.title) {
                SettingsPicker(ReaderMenuItem.webtoonWidth.title, selection: settings.webtoonWidth,
                               options: Self.options(Self.widths, current: model.defaultReaderSettings.webtoonWidth),
                               systemImage: "arrow.left.and.right") { Self.percent($0) }
                    .accessibilityIdentifier("readerDefaults.webtoonWidth")
                SettingsPicker(Platform.isTV ? "Scroll per Click" : "Scroll per Tap", selection: settings.webtoonScrollStep,
                               options: Self.options(Self.steps, current: model.defaultReaderSettings.webtoonScrollStep),
                               systemImage: "arrow.down.to.line") { "\(Self.percent($0)) of the screen" }
                    .accessibilityIdentifier("readerDefaults.webtoonScrollStep")
            }

            Section {
                picturePresetsRow
                SettingsPicker(PictureMenuItem.brightness.title, selection: settings.picture.brightness,
                               options: Self.options(PictureSettings.brightnessSteps,
                                                     current: model.defaultReaderSettings.picture.brightness),
                               systemImage: "sun.max") { PictureSettings.brightnessLabel($0) }
                    .accessibilityIdentifier("readerDefaults.brightness")
                SettingsPicker(PictureMenuItem.contrast.title, selection: settings.picture.contrast,
                               options: Self.options(PictureSettings.contrastSteps,
                                                     current: model.defaultReaderSettings.picture.contrast),
                               systemImage: "circle.righthalf.filled") { PictureSettings.contrastLabel($0) }
                    .accessibilityIdentifier("readerDefaults.contrast")
                SettingsPicker(PictureMenuItem.color.title, selection: settings.picture.color,
                               options: PictureColorMode.allCases, systemImage: "paintpalette") { $0.title }
                    .accessibilityIdentifier("readerDefaults.color")
                SettingsPicker(PictureMenuItem.tint.title, selection: settings.picture.tint,
                               options: PageTint.allCases, systemImage: "drop.halffull",
                               footnote: PictureFootnotes.tint) { $0.title }
                    .accessibilityIdentifier("readerDefaults.tint")
                SettingsPicker(PictureMenuItem.tone.title, selection: settings.picture.tone,
                               options: PictureTone.allCases, systemImage: "doc.plaintext",
                               footnote: PictureFootnotes.tone) { $0.title }
                    .accessibilityIdentifier("readerDefaults.tone")
                SettingsPicker(PictureMenuItem.denoise.title, selection: settings.picture.denoise,
                               options: PictureDenoise.allCases, systemImage: "aqi.medium",
                               footnote: PictureFootnotes.denoise) { $0.title }
                    .accessibilityIdentifier("readerDefaults.denoise")
                SettingsPicker(PictureMenuItem.sharpen.title, selection: settings.picture.sharpen,
                               options: PictureSharpen.allCases, systemImage: "wand.and.stars") { $0.title }
                    .accessibilityIdentifier("readerDefaults.sharpen")
                SettingsPicker(PictureMenuItem.upscaling.title, selection: settings.picture.upscaling,
                               options: PictureUpscaling.allCases,
                               systemImage: "arrow.up.left.and.arrow.down.right.magnifyingglass") { $0.title }
                    .accessibilityIdentifier("readerDefaults.upscaling")
            } header: {
                SettingsHeader("Picture")
            } footer: {
                SettingsFooter("Page Tone tints every page in both readers. Scan Clean-Up, Noise Reduction, Sharpen and Upscaling apply in the paged reader and work on this device; Scan Clean-Up only changes old scans with yellowed or gray paper. Sharp (Lanczos) enlarges low-resolution scans to fill a 4K screen.")
            }
            #endif

            if !model.isGuest {
                PreloadSettingsSection()
            }

            Section {
                Button("Reset to Defaults") { reset() }
                    // Greyed when there is nothing to reset (Apple TV keeps it
                    // focusable, the last stop on the page).
                    .disabled(!Platform.isTV && model.defaultReaderSettings == ReaderSettings.default.normalizedPairing)
                    .accessibilityIdentifier("readerDefaults.reset")
                    .alert("Reset reader settings to their defaults?", isPresented: $confirmsReset) {
                        Button("Reset", role: .destructive) { model.setDefaultReaderSettings(.default) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Series you changed yourself keep their own settings.")
                    }
            } footer: {
                SettingsFooter("Changes made while reading are saved for that series and win over these defaults.")
            }
        }
        .settingsPage("Default Reader Settings", systemImage: "book")
    }

    /// Books (EPUB and text) keep their own default direction: Left to
    /// Right, Right to Left, or Automatic (follows a Japanese book).
    private var bookDirectionRow: some View {
        SettingsPicker("Book Direction",
                       selection: Binding(get: { model.bookSettings.direction },
                                          set: { var s = model.bookSettings; s.direction = $0; model.setBookSettings(s) }),
                       options: BookDirection.allCases, systemImage: "arrow.left.arrow.right") { $0.title }
            .accessibilityIdentifier("readerDefaults.bookDirection")
    }

    /// How books (EPUB and text) look: the defaults for the reader's rows
    /// of the same names.
    private var booksSection: some View {
        Section {
            SettingsPicker("Theme", selection: book(\.themeChoice), options: BookThemeChoice.allCases,
                           systemImage: "circle.lefthalf.filled") { $0.title }
                .accessibilityIdentifier("readerDefaults.bookTheme")
            if model.bookSettings.automaticTheme {
                SettingsPicker("Light Theme", selection: book(\.lightTheme), options: BookTheme.lightThemes,
                               systemImage: "sun.max") { $0.title }
                    .accessibilityIdentifier("readerDefaults.bookLightTheme")
                SettingsPicker("Dark Theme", selection: book(\.darkTheme), options: BookTheme.darkThemes,
                               systemImage: "moon") { $0.title }
                    .accessibilityIdentifier("readerDefaults.bookDarkTheme")
            }
            Toggle("Bold Text", isOn: book(\.boldText))
                .accessibilityIdentifier("readerDefaults.bookBoldText")
            Toggle("Publisher Styles", isOn: book(\.publisherStyles))
                .accessibilityIdentifier("readerDefaults.bookPublisherStyles")
            SettingsPicker("Margins", selection: book(\.margins), options: BookMargins.allCases,
                           systemImage: "arrow.left.and.right") { $0.title }
                .accessibilityIdentifier("readerDefaults.bookMargins")
            SettingsPicker("First-line Indent", selection: book(\.firstLineIndent), options: BookIndent.allCases,
                           systemImage: "text.alignleft") { $0.title }
                .accessibilityIdentifier("readerDefaults.bookIndent")
            Toggle("Hyphenation", isOn: book(\.hyphenation))
                .accessibilityIdentifier("readerDefaults.bookHyphenation")
        } header: {
            SettingsHeader("Books")
        } footer: {
            SettingsFooter("Publisher Styles is the book's own look. Automatic follows the app's look for Theme, and the book for First-line Indent.")
        }
    }

    private func book<T>(_ key: WritableKeyPath<BookSettings, T>) -> Binding<T> {
        Binding(get: { model.bookSettings[keyPath: key] },
                set: { var s = model.bookSettings; s[keyPath: key] = $0; model.setBookSettings(s) })
    }

    /// Preset values, plus the current one if it isn't a preset, so the
    /// picker always has a matching row.
    #if os(tvOS)
    /// The zoom row on Apple TV: magnification or Half Page. One row sets
    /// both `settings.zoomScale` and `settings.halfPageZoom`.
    private var zoomChoice: Binding<ZoomChoice> {
        Binding(get: { model.defaultReaderSettings.zoomChoice(halfPageAvailable: true) },
                set: { model.setDefaultReaderSettings(model.defaultReaderSettings.with(zoomChoice: $0)) })
    }

    private static func zoomOptions(current: ReaderSettings) -> [ZoomChoice] {
        options(ReaderMenuOptions.zoomScales, current: current.zoomScale).map(ZoomChoice.scale) + [.halfPage]
    }
    #endif

    private static func options(_ presets: [Double], current: Double) -> [Double] {
        presets.contains(current) ? presets : (presets + [current]).sorted()
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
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
            .accessibilityIdentifier("readerDefaults.preload")
            SettingsPicker("Preload Cache", selection: Binding(get: { settings.cacheLimitMB }, set: { mb in
                settings.cacheLimitMB = mb
                settings.save()
                cache?.limit = settings.cacheLimitBytes
                refresh()
            }), options: Self.limits(current: settings.cacheLimitMB), systemImage: "internaldrive") {
                ChapterPreloadSettings.label(forLimit: $0)
            }
            .disabled(!settings.enabled)
            .accessibilityIdentifier("readerDefaults.preloadCache")
        } header: {
            SettingsHeader("Preloading")
        } footer: {
            SettingsFooter("Opening a chapter loads all of its pages and thumbnails, and the next chapter starts loading when you're 70% through. Pages stay until you've opened three other chapters. In use: \(Self.usageText(usage)).")
        }
        .onAppear(perform: refresh)
    }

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
