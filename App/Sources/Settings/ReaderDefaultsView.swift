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
        model.undoCenter.post("Reader settings reset to defaults") { [model] in
            model.readerDefaults = previous
        }
    }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    AllReadersDefaultsPage()
                } label: {
                    Label("All Readers", panelImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("readerDefaults.allReaders")
                NavigationLink {
                    PageDefaultsPage(isPDF: false)
                } label: {
                    Label("Manga", panelImage: "book")
                }
                .accessibilityIdentifier("readerDefaults.manga")
                NavigationLink {
                    PageDefaultsPage(isPDF: true)
                } label: {
                    Label("PDF", panelImage: "doc")
                }
                .accessibilityIdentifier("readerDefaults.pdf")
                NavigationLink {
                    BookDefaultsPage()
                } label: {
                    Label("Books", panelImage: "character.book.closed")
                }
                .accessibilityIdentifier("readerDefaults.books")
            } footer: {
                SettingsFooter("Changes made while reading apply to that series only.")
            }

            Section {
                Button("Reset to Defaults") { reset() }
                    // Greyed when there is nothing to reset (Apple TV keeps it
                    // focusable, the last stop on the page).
                    .disabled(!Platform.isTV && model.readerDefaults == ReaderDefaults())
                    .accessibilityIdentifier("readerDefaults.reset")
                    .alert("Reset reader settings to their defaults?", isPresented: $confirmsReset) {
                        Button("Reset", role: .destructive) { model.readerDefaults = ReaderDefaults() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Series you changed yourself keep their own settings.")
                    }
            } footer: {
                SettingsFooter("Resets All Readers, Manga and PDF. Books keep their settings.")
            }
        }
        .settingsPage("Default Reader Settings", systemImage: "book")
    }
}

/// What manga, comics and PDFs share: taps and zoom, what shows around a
/// page, Look Up, Apple Pencil and preloading. Saved in the profile's
/// `defaultReaderSettings`; PDFs read these from there too
/// (`ReaderSettings.withPages(of:)`).
private struct AllReadersDefaultsPage: View {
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

    var body: some View {
        Form {
            #if os(tvOS)
            Section {
                // Half Page (`HalfPageZoom`) follows the magnifications.
                SettingsPicker(ReaderMenu.title(.zoom), selection: zoomChoice,
                               options: Self.zoomOptions(current: model.defaultReaderSettings),
                               systemImage: "plus.magnifyingglass",
                               footnote: ReaderMenuOptions.halfPageFootnote) { $0.title }
                    .accessibilityIdentifier("readerDefaults.zoomScale")
                Toggle(ReaderMenuItem.keepZoom.title, isOn: settings.keepZoom)
                    .accessibilityIdentifier("readerDefaults.keepZoom")
                Toggle(ReaderMenuItem.naturalScrolling.title, isOn: settings.naturalScrolling)
                    .accessibilityIdentifier("readerDefaults.naturalScrolling")
            } header: {
                SettingsHeader("Zoom")
            } footer: {
                SettingsFooter("Click to zoom, Menu to zoom out. Keep Zoom stays zoomed in when the page turns.")
            }

            Section {
                Toggle(ReaderMenuItem.directionCue.title, isOn: settings.showsDirectionCue)
                    .accessibilityIdentifier("readerDefaults.directionCue")
                // The page timer's border (`PageTimerBorder`), Apple TV's
                // page reader only.
                SettingsPicker(ReaderMenuItem.pageTimerBorder.title, selection: settings.pageTimerBorder,
                               options: PageTimerBorder.allCases, systemImage: "timer",
                               footnote: ReaderMenuOptions.pageTimerBorderFootnote) { $0.title }
                    .accessibilityIdentifier("readerDefaults.pageTimerBorder")
            } header: {
                SettingsHeader(ReaderMenuSection.display.title)
            } footer: {
                SettingsFooter("Direction Arrow briefly shows which way to read when a book opens. Timer Border fades in over the last 5 seconds of the page timer.")
            }
            #else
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
                                   options: PageDefaultsPage.options(ReaderMenuOptions.zoomScales,
                                                         current: model.defaultReaderSettings.zoomScale),
                                   systemImage: "plus.magnifyingglass") { ReaderMenuOptions.zoomLabel($0) }
                        .accessibilityIdentifier("readerDefaults.zoomScale")
                }
            } header: {
                SettingsHeader(ReaderMenuSection.touch.title)
            } footer: {
                SettingsFooter("Slide for Brightness works along the page's side edges. For Double Tap to Zoom, Center Only keeps page turns instant.")
            }

            Section {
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
                SettingsFooter("Direction Arrow briefly shows which way to read when a book opens. Chapter Progress Bar shows while the controls are hidden.")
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
                SettingsFooter("Hold a finger on Japanese text to see its words, readings and meanings. Needs a dictionary, downloaded once." + (LookupModelPick.isEligibleDevice ? " Apple Intelligence puts the likeliest meaning first, on this device." : ""))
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
        }
        .settingsPage("All Readers", systemImage: "slider.horizontal.3")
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
            NavigationLink {
                PicturePresetsPage(picture: settings.picture)
            } label: {
                HStack {
                    Text("Picture Presets").lineLimit(1) // full-text: fixed label
                    Spacer()
                    Text(PicturePreset.matching(settings.wrappedValue.picture, in: model.picturePresets)?.name ?? "Custom")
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
            // The same groups, in the same order, as the reader's menu
            // (MangaCore `ReaderMenuOptions.plan`); its Zoom is on All Readers.
            Section {
                SettingsPicker(ReaderMenuItem.mode.title, selection: settings.mode, options: ReadingMode.allCases,
                               systemImage: "book") { $0.title }
                    .accessibilityIdentifier("readerDefaults.mode")
                SettingsPicker(ReaderMenuItem.layout.title, selection: settings.layout, options: PageLayout.options(touch: !Platform.isTV),
                               systemImage: "book.pages") { $0.title }
                    .accessibilityIdentifier("readerDefaults.layout")
                SettingsPicker(ReaderMenuItem.direction.title, selection: settings.direction, options: ReadingDirection.allCases,
                               systemImage: "arrow.left.arrow.right") { $0.title }
                    .accessibilityIdentifier("readerDefaults.direction")
                Toggle(ReaderMenuItem.firstPageAlone.title, isOn: settings.firstPageAlone)
                    .accessibilityIdentifier("readerDefaults.firstPageAlone")
                SettingsPicker(ReaderMenuItem.fit.title, selection: settings.fit, options: PageFit.allCases,
                               systemImage: "arrow.up.left.and.arrow.down.right") { $0.title }
                    .accessibilityIdentifier("readerDefaults.fit")
            } header: {
                SettingsHeader("Reading")
            } footer: {
                SettingsFooter("Showing the first page alone keeps later spreads paired correctly.")
            }

            Section {
                Toggle(ReaderMenuItem.cropBorders.title, isOn: settings.cropBorders)
                    .accessibilityIdentifier("readerDefaults.cropBorders")
                Toggle(ReaderMenuItem.splitWidePages.title, isOn: settings.splitWidePages)
                    .accessibilityIdentifier("readerDefaults.splitWidePages")
                // 4-koma strips are a manga thing.
                if !isPDF {
                    SettingsPicker(ReaderMenuItem.fourKoma.title, selection: settings.fourKoma,
                                   options: FourKoma.defaultChoices, systemImage: "rectangle.split.1x2") { $0.title }
                        .accessibilityIdentifier("readerDefaults.fourKoma")
                    if settings.wrappedValue.fourKoma != .off {
                        SettingsPicker(ReaderMenuItem.komaView.title, selection: settings.komaView,
                                       options: KomaView.choices(tv: true), systemImage: "rectangle.split.2x1") { $0.title(tv: true) }
                            .accessibilityIdentifier("readerDefaults.komaView")
                    }
                }
                SettingsPicker(ReaderMenuItem.background.title, selection: settings.background, options: ReaderBackground.allCases,
                               systemImage: "circle.lefthalf.filled") { $0.title }
                    .accessibilityIdentifier("readerDefaults.background")
                Toggle(ReaderMenuItem.dimInDarkMode.title, isOn: settings.dimsInDarkMode)
                    .accessibilityIdentifier("readerDefaults.dimInDarkMode")
            } header: {
                SettingsHeader(ReaderMenuGroup.display.title(touch: false))
            } footer: {
                SettingsFooter((isPDF ? "" : "4-Koma Panels zooms in on two panels of a strip at a time. ")
                               + "Dim in Dark Mode draws pages a little darker while the app is dark.")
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
                    .accessibilityIdentifier("readerDefaults.mode")
                SettingsPicker(ReaderMenuItem.direction.title, selection: settings.direction, options: ReadingDirection.allCases,
                               systemImage: "arrow.left.arrow.right") { $0.title }
                    .accessibilityIdentifier("readerDefaults.direction")
            }

            Section {
                SettingsPicker(ReaderMenuItem.layout.title, selection: settings.layout, options: PageLayout.options(touch: true),
                               systemImage: "book.pages") { $0.title }
                    .accessibilityIdentifier("readerDefaults.layout")
                Toggle(ReaderMenuItem.firstPageAlone.title, isOn: settings.firstPageAlone)
                    .accessibilityIdentifier("readerDefaults.firstPageAlone")
                Toggle(ReaderMenuItem.splitWidePages.title, isOn: settings.splitWidePages)
                    .accessibilityIdentifier("readerDefaults.splitWidePages")
                // 4-koma strips are a manga thing.
                if !isPDF {
                    SettingsPicker(ReaderMenuItem.fourKoma.title, selection: settings.fourKoma,
                                   options: FourKoma.defaultChoices, systemImage: "rectangle.split.1x2") { $0.title }
                        .accessibilityIdentifier("readerDefaults.fourKoma")
                    if Platform.isPad, settings.wrappedValue.fourKoma != .off {
                        SettingsPicker(ReaderMenuItem.komaView.title, selection: settings.komaView,
                                       options: KomaView.choices(tv: false), systemImage: "rectangle.split.2x1") { $0.title }
                            .accessibilityIdentifier("readerDefaults.komaView")
                    }
                }
            } header: {
                SettingsHeader(ReaderMenuSection.pages.title)
            } footer: {
                SettingsFooter("Automatic shows two pages side by side in landscape. Showing the first page alone keeps later spreads paired correctly."
                               + (isPDF ? "" : " 4-Koma Panels zooms in on two panels of a strip at a time."))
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
                Toggle(ReaderMenuItem.dimInDarkMode.title, isOn: settings.dimsInDarkMode)
                    .accessibilityIdentifier("readerDefaults.dimInDarkMode")
            } header: {
                SettingsHeader(ReaderMenuSection.display.title)
            } footer: {
                SettingsFooter("Dim in Dark Mode draws pages a little darker while the app is dark.")
            }

            verticalScrollSection

            pictureSection
            #endif
        }
        .settingsPage(isPDF ? "PDF" : "Manga", systemImage: isPDF ? "doc" : "book")
    }

    private var pictureSection: some View {
        Section {
            picturePresetsRow
            SettingsPicker(PictureMenuItem.brightness.title, selection: settings.picture.brightness,
                           options: Self.options(PictureSettings.brightnessSteps,
                                                 current: settings.wrappedValue.picture.brightness),
                           systemImage: "sun.max") { PictureSettings.brightnessLabel($0) }
                .accessibilityIdentifier("readerDefaults.brightness")
            SettingsPicker(PictureMenuItem.contrast.title, selection: settings.picture.contrast,
                           options: Self.options(PictureSettings.contrastSteps,
                                                 current: settings.wrappedValue.picture.contrast),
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
            SettingsFooter("Scan Clean-Up is for yellowed or gray scans. It, Noise Reduction, Sharpen and Upscaling work in the paged reader only.")
        }
    }

    private var verticalScrollSection: some View {
        Section(settingsHeader: ReaderMenuSection.verticalScroll.title) {
            SettingsPicker(ReaderMenuItem.webtoonWidth.title, selection: settings.webtoonWidth,
                           options: Self.options(Self.widths, current: settings.wrappedValue.webtoonWidth),
                           systemImage: "arrow.left.and.right") { Self.percent($0) }
                .accessibilityIdentifier("readerDefaults.webtoonWidth")
            SettingsPicker(Platform.isTV ? "Scroll per Click" : "Scroll per Tap", selection: settings.webtoonScrollStep,
                           options: Self.options(Self.steps, current: settings.wrappedValue.webtoonScrollStep),
                           systemImage: "arrow.down.to.line") { "\(Self.percent($0)) of the screen" }
                .accessibilityIdentifier("readerDefaults.webtoonScrollStep")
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
        Form {
            Section {
                bookDirectionRow
                #if os(iOS)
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
                #endif
            } header: {
                SettingsHeader("Reading")
            } footer: {
                SettingsFooter(Platform.isTV ? "Automatic follows a book's own direction."
                               : "Automatic follows a book's own direction and writing. Word by Word shows a book one word at a time.")
            }

            booksSection
        }
        .settingsPage("Books", systemImage: "character.book.closed")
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
            SettingsHeader("Text")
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
            SettingsFooter("The next chapter loads when you're 70% through, and the last three stay cached. In use: \(Self.usageText(usage)).")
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
