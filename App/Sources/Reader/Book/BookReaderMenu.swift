import AVFoundation
import SwiftUI
import MangaCore

/// The book reader's drawer, on the right like the image reader's menu so
/// the page stays in view and changes show behind it as they're made.
///
/// Settings, in three groups: text (size, language, font, bold, publisher
/// styles), color (theme, with Automatic following the app and its Light
/// and Dark Theme rows, text color) and layout (direction, margins,
/// indent, line, character and word spacing, columns, justification,
/// hyphenation). They
/// apply live and are saved for the profile. Fonts are kept per language
/// (the Font row picks for the book's language), text colors per theme,
/// and Language, Direction and the `BookSeriesStyle` rows per series
/// (Automatic follows the book;
/// Direction's Default is Settings > Default Reader Settings > Book
/// Direction). Contents (Apple
/// TV): the book's table of contents (or its sections when it has none);
/// picking one jumps there and closes the drawer. On iPhone and iPad the
/// chapter list is the bottom bar's Chapters panel instead (`BookPageBar`;
/// John, 2026-12-04: "not a fan of ... where you have to go to settings"),
/// so the options there are the settings alone, with no tabs.
///
/// Identifiers: rows are `book.menu.<row>` (value in the accessibility
/// value), their choices `book.menu.<row>.<option>` (for example
/// `book.menu.theme.sepia`), the stepper `book.menu.size.larger`, and
/// `book.toc.<n>`.
struct BookReaderMenu: View {
    let session: BookReaderSession

    /// Kept by the session, so the chapter bar (iPhone/iPad) and Down on
    /// the remote can open the drawer on Contents.
    private var tab: Tab {
        get { session.menuTab }
        nonmutating set { session.menuTab = newValue }
    }
    /// The settings row whose choices are open, if any (kept by the
    /// session so Menu can close it from `ReaderRemoteCatcher`).
    private var openPicker: String? {
        get { session.menuPicker }
        nonmutating set { session.menuPicker = newValue }
    }
    @FocusState private var focus: String?
    @Environment(\.dynamicTypeSize) private var textSize
    // Read Aloud's settings are the whole app's, not the book's.
    @AppStorage(LookupVoices.rateKey) private var speechRate = 1.0
    @AppStorage(ReadAloudHighlight.key) private var highlight = ReadAloudHighlight.sentences.rawValue
    /// The Voice row's value is kept per language, so no @AppStorage: a pick bumps this.
    @State private var voicePicks = 0

    typealias Tab = BookMenuTab

    /// As this series reads them, for what the rows show; edits start from
    /// `saved`, the profile's.
    private var settings: BookSettings { session.settings }
    private var saved: BookSettings { session.saved }

    /// tvOS: a drawer on the right. iPhone/iPad: the options popover/sheet.
    @ViewBuilder
    private var layout: some View {
        #if os(tvOS)
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            panel
                .frame(width: 900)
                .frame(maxHeight: .infinity, alignment: .top)
                .glassChromePanel()
                // Light and Sepia pages would show through the glass and
                // wash out the rows: a dark ground under it (John, 2026-12-04).
                // (tvOS has no systemBackground; this is its dark ground.)
                .background(settings.theme.isDark ? Color.clear : Color(white: 0.11))
                // A row's choices slide in over the drawer; the rows behind
                // keep their place, so focus returns to the same row.
                .choicePanel(isPresented: openSpec != nil) {
                    if let picker = openSpec {
                        PanelChoiceList(title: picker.title, choices: picker.choices, selected: picker.selected,
                                        identifierPrefix: "book.menu.\(picker.key)", focusPrefix: picker.key,
                                        focus: $focus) { key in
                            picker.pick(key)
                            closePicker()
                        }
                    }
                }
        }
        .ignoresSafeArea()
        .readableButtons()
        #else
        panel
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        #endif
    }

    var body: some View {
        layout
            .tvFocusSection()
            .defaultFocus($focus, "size.larger")
            // On Contents the pane puts focus on the current chapter.
            .onAppear { if tab == .settings { DispatchQueue.main.async { focus = "size.larger" } } }
            // Menu closes an open list of choices first, then the drawer
            // (`BookReaderSession.back()`). `ReaderRemoteCatcher` takes Menu
            // while the drawer is open, so this is only a fallback.
            .onRemoteExit { session.back() }
            .onChange(of: session.menuPicker) { old, new in
                guard new == nil, let old, tab == .settings else { return }
                // Again once the panel has slid away, in case focus landed
                // elsewhere while the rows were being enabled again.
                DispatchQueue.main.async { focus = old }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if session.menuPicker == nil, tab == .settings, focus != old { focus = old }
                }
            }
            .onChange(of: tab) { _, _ in openPicker = nil }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("book.menu")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: ReaderMenu.MenuMetrics.sectionSpacing) {
            // The Mac: the title is in the top bar.
            if !textSize.stacksRows, !Platform.isMac { header }
            #if os(tvOS)
            SectionTabBar(tabs: Tab.allCases, selection: Binding(get: { tab }, set: { tab = $0 }), title: \.title,
                          identifier: { "book.menu.tab.\($0.rawValue)" },
                          focus: $focus, focusKey: { "tab.\($0.rawValue)" },
                          trackIdentifier: "book.menu.tabs")
            switch tab {
            case .settings: settingsPane
            case .contents: BookContentsPane(session: session)
            case .bookmarks: BookBookmarksPane(session: session)
            case .search: BookSearchPane(session: session) { session.isMenuPresented = false }
            }
            #else
            settingsPane
            #endif
        }
        // The Mac's are inside the scroll view: its bar stands outside the rows.
        .padding(.horizontal, platformValue(tv: 60, touch: Platform.isMac ? 0 : 20))
        .padding(.top, platformValue(tv: 60, touch: Platform.isMac ? 0 : Space.m))
    }

    private var header: some View {
        #if os(iOS)
        // Share Book… at the header's trailing end, where the image reader
        // has Share Page.
        HStack(alignment: .top, spacing: Space.s) {
            headerText
            Spacer(minLength: 0)
            BookShareButton(chapter: session.chapter, seriesTitle: session.series.title)
        }
        #else
        headerText
        #endif
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(session.series.title).font(AppFont.ui(.headline)).fullTextWraps(1)
            Text(session.manifest?.title ?? session.chapter.title)
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .fullTextWraps(1)
        }
        .fullTextMenu(session.series.title, session.manifest?.title ?? session.chapter.title)
    }

    /// Text size keeps its stepper; every other setting is one row (name
    /// left, value right) that opens its choices on the slide-in panel (see
    /// `layout`), or flips with a click (Justify).
    private var settingsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Platform.isMac ? 0 : Space.s) {
                // Held above, it would leave the settings a line or two.
                if textSize.stacksRows, !Platform.isMac { header }
                #if os(tvOS)
                // iPhone and iPad have these on the page's bar.
                PanelValueRow(title: session.isReadingAloud ? "Pause Read Aloud" : "Read Aloud", value: "") {
                    session.isMenuPresented = false
                    session.toggleReadAloud()
                }
                .focused($focus, equals: "readAloud")
                .accessibilityIdentifier("book.menu.readAloud")
                PanelValueRow(title: "Word by Word", value: "") {
                    session.isMenuPresented = false
                    BookWordByWord.open(over: session)
                }
                .focused($focus, equals: "wordByWord")
                .accessibilityIdentifier("book.menu.wordByWord")
                groupDivider
                #endif
                #if targetEnvironment(macCatalyst)
                heading("Text")
                MacOptionRow(title: "Text Size") {
                    Text("\(Int((settings.fontSize * Double(BookPageGeometry.textScale)).rounded())) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("book.menu.size.value")
                    Stepper("Text Size", onIncrement: settings.canGrow ? { set(saved.larger()) } : nil,
                            onDecrement: settings.canShrink ? { set(saved.smaller()) } : nil)
                        .labelsHidden()
                        .accessibilityIdentifier("book.menu.size")
                }
                #else
                row("Text Size") {
                    Button { set(saved.smaller()) } label: {
                        Image(panelName: "textformat.size.smaller").lineHeightLabel()
                            // A 44 pt target on touch screens.
                            .frame(minWidth: RowMetrics.minHeight, minHeight: RowMetrics.minHeight)
                            .contentShape(Rectangle())
                    }
                    .disabled(!settings.canShrink)
                    .focused($focus, equals: "size.smaller")
                    .accessibilityLabel("Smaller text")
                    .accessibilityIdentifier("book.menu.size.smaller")
                    Text("\(Int((settings.fontSize * Double(BookPageGeometry.textScale)).rounded())) pt")
                        .font(AppFont.numbers(.callout))
                        .frame(minWidth: ReaderMenu.MenuMetrics.stepperValue)
                        .accessibilityIdentifier("book.menu.size.value")
                    Button { set(saved.larger()) } label: {
                        Image(panelName: "textformat.size.larger").lineHeightLabel()
                            // A 44 pt target on touch screens.
                            .frame(minWidth: RowMetrics.minHeight, minHeight: RowMetrics.minHeight)
                            .contentShape(Rectangle())
                    }
                    .disabled(!settings.canGrow)
                    .focused($focus, equals: "size.larger")
                    .accessibilityLabel("Larger text")
                    .accessibilityIdentifier("book.menu.size.larger")
                }
                .padding(.bottom, Space.xs)
                #endif
                pickerRow("language")
                pickerRow("font")
                fontFootnote
                pickerRow("boldText")
                pickerRow("publisherStyles")
                heading("Colors")
                pickerRow("theme")
                // Automatic's themes while the app is light and dark; only
                // shown under Automatic, below its switch (DESIGN_GUIDE).
                if settings.automaticTheme {
                    pickerRow("lightTheme")
                    pickerRow("darkTheme")
                }
                pickerRow("color")
                PanelValueRow(title: "Dim Pictures on Dark", isOn: settings.dimsPictures) {
                    var s = saved; s.dimsPictures.toggle(); set(s)
                }
                .focused($focus, equals: "dimPictures")
                .accessibilityIdentifier("book.menu.dimPictures")
                #if os(iOS) && !targetEnvironment(macCatalyst)
                // The screen's light, beside the page's colours; the same
                // setting as the page reader's (Default Reader Settings).
                PanelValueRow(title: ReaderMenuItem.brightnessSlide.title, isOn: session.brightnessSlide) {
                    session.setBrightnessSlide(!session.brightnessSlide)
                }
                .accessibilityIdentifier("book.menu.brightnessSlide")
                #endif
                heading("Page")
                pickerRow("direction")
                #if os(iOS)
                pickerRow("writing")
                #endif
                pickerRow("margins")
                pickerRow("firstLineIndent")
                pickerRow("spacing")
                pickerRow("characterSpacing")
                // Japanese and Chinese have no spaces between words.
                if session.script.spacesWords {
                    pickerRow("wordSpacing")
                }
                pickerRow("columns")
                PanelValueRow(title: "Justify", isOn: settings.justified) {
                    var s = saved; s.justified.toggle(); set(s)
                }
                .focused($focus, equals: "justify")
                .accessibilityIdentifier("book.menu.justify")
                // Chinese, Japanese and Korean lines don't hyphenate.
                if !session.script.isCJK {
                    pickerRow("hyphenation")
                }
                heading("Read Aloud")
                pickerRow("voice")
                footnote(voiceFootnote)
                    .accessibilityIdentifier("book.menu.voice.hint")
                pickerRow("speechRate")
                pickerRow("highlight")
                #if targetEnvironment(macCatalyst)
                macDefaults
                #endif
            }
            #if targetEnvironment(macCatalyst)
            .environment(\.isReaderOptions, true)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.m)
            #else
            .padding(.vertical, 20)
            .padding(.bottom, 40)
            #endif
            // A long name or value ("Dim Pictures on Dark", "Default:
            // Left to Right") shrinks a little before it would be cut.
            // On the Mac the value goes under it instead.
            .minimumScaleFactor(platformValue(tv: 1, touch: Platform.isMac ? 1 : 0.8))
        }
    }

    private var groupDivider: some View {
        Divider().padding(.vertical, Space.xs)
    }

    /// The Mac's groups have names, the others a line between them.
    private func heading(_ title: String) -> some View {
        #if targetEnvironment(macCatalyst)
        MacOptionHeading(title: title).padding(.top, title == "Text" ? 0 : Space.s)
        #else
        groupDivider
        #endif
    }

    @ViewBuilder
    private func footnote(_ text: String, helps: Bool = false) -> some View {
        #if targetEnvironment(macCatalyst)
        MacOptionHelp(text)
        #else
        if helps {
            PanelFootnote(text, leading: ReaderMenu.MenuMetrics.footnoteLeading).helpTextSpacing()
        } else {
            PanelFootnote(text, leading: ReaderMenu.MenuMetrics.footnoteLeading)
        }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// Six settings, Direction and Writing can be the series' own; the rest are
    /// every book's. Shown only when one is.
    @ViewBuilder
    private var macDefaults: some View {
        let series = session.series.ref
        if saved != saved.withoutSeriesStyle(for: series) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Some settings are for this series.").foregroundStyle(.secondary)
                Button("Use My Defaults") {
                    set(saved.withoutSeriesStyle(for: series))
                }
                .accessibilityIdentifier("book.menu.resetToDefault")
            }
            .font(TextStyle.detail)
            .buttonStyle(MacLinkStyle())
            .padding(.top, Space.l)
        }
    }
    #endif

    /// Under Font: which language it's for, and a download's progress.
    @ViewBuilder
    private var fontFootnote: some View {
        let library = BookFontLibrary.shared
        let script = session.script
        if let pending = library.pending(for: script, settings: settings) {
            switch library.downloads[pending.id] {
            case .failed?:
                footnote("Couldn't download \(pending.title). Pick it again to try again.", helps: true)
                    .accessibilityIdentifier("book.menu.font.hint")
            default:
                footnote("Downloading \(pending.title)… The page changes when it's ready.", helps: true)
                    .accessibilityIdentifier("book.menu.font.hint")
            }
        } else {
            // One short line on an iPhone; each language keeps its own pick.
            footnote(settings.language(for: session.series.ref) == nil
                     ? "Found: \(script.title). Fonts are kept per language."
                     : "Fonts are kept per language.", helps: true)
                .accessibilityIdentifier("book.menu.font.hint")
        }
    }

    private func set(_ s: BookSettings) {
        session.updateSettings(s)
    }

    private var voiceFootnote: String {
        #if os(tvOS)
        "Read Aloud in \(languageName). Each language keeps its own voice."
        #else
        "Read Aloud in \(languageName). Each language keeps its own voice; more in \(Platform.isMac ? "System Settings" : "Settings") > Accessibility > Read & Speak > Voices."
        #endif
    }

    private var languageName: String {
        Locale.current.localizedString(forLanguageCode: LookupLanguage.normalized(session.speechLanguage))
            ?? session.speechLanguage
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: ReaderMenu.MenuMetrics.titleToControl) {
            Text(title).font(AppFont.ui(.callout, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1) // full-text: fixed label
            HStack(spacing: platformValue(tv: 20, touch: Space.s)) { content() }
        }
        .tvFocusSection()
    }

    // MARK: Rows with choices

    private struct ChoiceSpec {
        let key: String
        let title: String
        let choices: [PanelChoice]
        let selected: String
        let pick: (String) -> Void
    }

    private var openSpec: ChoiceSpec? { openPicker.map { spec(for: $0) } }

    @ViewBuilder
    private func pickerRow(_ key: String) -> some View {
        let p = spec(for: key)
        #if os(tvOS)
        PanelValueRow(title: p.title, value: p.choices.first { $0.id == p.selected }?.title ?? "") {
            openPicker = key
            DispatchQueue.main.async { focus = "\(key).\(p.selected)" }
        }
        .focused($focus, equals: key)
        .accessibilityIdentifier("book.menu.\(key)")
        #else
        // iPhone/iPad: the system pop-up menu (MenuValueRow).
        let choices: [MenuChoice<String>] = p.choices.map { MenuChoice(id: $0.id, title: $0.title) }
        MenuValueRow(title: p.title, choices: choices, selected: p.selected,
                     pick: { p.pick($0) }, identifier: "book.menu.\(key)")
        #endif
    }

    private func closePicker() {
        guard openPicker != nil else { return }
        // onChange(of: menuPicker) puts focus back on the row.
        openPicker = nil
    }

    private func spec(for key: String) -> ChoiceSpec {
        switch key {
        case "language":
            // The value stays one short word: "Automatic (Traditional
            // Chinese)" cut the row's title off on iPhone. The footnote under
            // Font names the language found.
            let options: [(String, String, String)] = [("auto", "auto", "Automatic")]
                + BookScript.allCases.map { ($0.rawValue, $0.rawValue, $0.title) }
            return makeSpec(key, "Language", options, selected: settings.language(for: session.series.ref)?.rawValue ?? "auto") {
                session.setLanguage(BookScript(rawValue: $0))
            }
        case "direction":
            // This series; Default follows Settings > Default Reader
            // Settings > Book Direction.
            let options: [(String, String, String)] = [("default", "default", "Default: \(Platform.isMac && session.isVertical ? BookDirection.rightToLeft.title : settings.direction.title)")]
                + BookDirection.allCases.map { ($0.rawValue, $0.rawValue, $0.title) }
            return makeSpec(key, "Direction", options,
                            selected: settings.seriesDirection(for: session.series.ref)?.rawValue ?? "default") {
                session.setDirection(BookDirection(rawValue: $0))
            }
        case "writing":
            // This series; Default follows Settings > Default Reader
            // Settings > Book Writing. Vertical turns right to left.
            let options: [(String, String, String)] = [("default", "default", "Default: \(settings.writing.title)")]
                + BookWriting.allCases.map { ($0.rawValue, $0.rawValue, $0.title) }
            return makeSpec(key, "Writing", options,
                            selected: settings.seriesWriting(for: session.series.ref)?.rawValue ?? "default") {
                session.setWriting(BookWriting(rawValue: $0))
            }
        case "font":
            let library = BookFontLibrary.shared
            let script = session.script
            let selected = library.pending(for: script, settings: settings)?.id
                ?? library.resolved(for: script, settings: settings).id
            return makeSpec(key, "Font", library.choices(for: script).map { ($0.id, $0.id, library.menuTitle($0)) },
                            selected: selected) {
                session.setTypeface($0)
            }
        case "color":
            let options: [(String, String, String)] = [(BookTextColor.themeID, BookTextColor.themeID, "Theme")]
                + BookTextColor.choices(for: settings.theme).map { ($0.id, $0.id, $0.title) }
            return makeSpec(key, "Text Color", options,
                            selected: settings.textColor(for: settings.theme)?.id ?? BookTextColor.themeID) {
                set(saved.withTextColor($0, for: settings.theme))
            }
        case "spacing":
            return makeSpec(key, "Line Spacing", BookLineSpacing.allCases.map { ($0, $0.rawValue, $0.title) },
                          selected: settings.lineSpacing) {
                var s = saved; s.lineSpacing = $0; set(s)
            }
        case "characterSpacing":
            return makeSpec(key, "Character Spacing", BookTextSpacing.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.characterSpacing) {
                var s = saved; s.characterSpacing = $0; set(s)
            }
        case "wordSpacing":
            return makeSpec(key, "Word Spacing", BookTextSpacing.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.wordSpacing) {
                var s = saved; s.wordSpacing = $0; set(s)
            }
        case "theme":
            // Automatic follows the app: the Light Theme pick while it's
            // light, the Dark Theme pick while it's dark.
            return styleSpec(key, "Theme", BookThemeChoice.allCases.map { ($0, $0.rawValue, $0.title) },
                             \.theme, standard: saved.themeChoice)
        case "boldText":
            return styleSpec(key, "Bold Text", Self.onOff, \.boldText, standard: saved.boldText)
        case "publisherStyles":
            return styleSpec(key, "Publisher Styles", Self.onOff, \.publisherStyles, standard: saved.publisherStyles)
        case "hyphenation":
            return styleSpec(key, "Hyphenation", Self.onOff, \.hyphenation, standard: saved.hyphenation)
        case "margins":
            return styleSpec(key, "Margins", BookMargins.allCases.map { ($0, $0.rawValue, $0.title) },
                             \.margins, standard: saved.margins)
        case "firstLineIndent":
            return styleSpec(key, "First-line Indent", BookIndent.allCases.map { ($0, $0.rawValue, $0.title) },
                             \.firstLineIndent, standard: saved.firstLineIndent)
        case "darkTheme":
            return makeSpec(key, "Dark Theme", BookTheme.darkThemes.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.darkTheme) {
                var s = saved; s.darkTheme = $0; set(s)
            }
        case "lightTheme":
            return makeSpec(key, "Light Theme", BookTheme.lightThemes.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.lightTheme) {
                var s = saved; s.lightTheme = $0; set(s)
            }
        case "voice":
            // Best (the best installed voice) or one of the book's
            // language's installed voices; listed once they're read.
            _ = voicePicks
            let language = session.speechLanguage
            return makeSpec(key, "Voice", LookupVoices.choices(for: language), selected: LookupVoices.chosen(for: language)) {
                UserDefaults.standard.set($0, forKey: LookupVoices.voiceKey(for: language))
                voicePicks += 1
            }
        case "speechRate":
            return makeSpec(key, "Speaking Rate", LookupVoices.rates.map { ($0, "\($0)", LookupVoices.rateLabel($0)) },
                            selected: speechRate) { speechRate = $0 }
        case "highlight":
            return makeSpec(key, "Highlight", ReadAloudHighlight.allCases.map { ($0.rawValue, $0.rawValue, $0.title) },
                            selected: highlight) { highlight = $0 }
        default:
            return makeSpec(key, "Columns", [(BookSettings.automaticColumns, "auto", "Automatic"), (1, "1", "One"), (2, "2", "Two")],
                            selected: settings.columnsChoice) {
                var s = saved; s.columns = $0; set(s)
            }
        }
    }

    private static let onOff: [(Bool, String, String)] = [(true, "on", "On"), (false, "off", "Off")]

    /// A row for this series alone; Default follows Settings > Default
    /// Reader Settings > Books.
    private func styleSpec<T: Equatable>(_ key: String, _ title: String, _ options: [(T, String, String)],
                                         _ path: WritableKeyPath<BookSeriesStyle, T?>, standard: T) -> ChoiceSpec {
        let name = options.first { $0.0 == standard }?.2 ?? ""
        let all: [(T?, String, String)] = [(nil, "default", "Default: \(name)")] + options.map { ($0.0, $0.1, $0.2) }
        return makeSpec(key, title, all, selected: saved.seriesStyle(for: session.series.ref)[keyPath: path]) {
            set(saved.withSeriesStyle(path, $0, for: session.series.ref))
        }
    }

    private func makeSpec<T: Equatable>(_ key: String, _ title: String, _ options: [(T, String, String)], selected: T,
                                      pick: @escaping (T) -> Void) -> ChoiceSpec {
        ChoiceSpec(key: key, title: title,
               choices: options.map { PanelChoice(id: $0.1, title: $0.2) },
               selected: options.first { $0.0 == selected }?.1 ?? "",
               pick: { k in if let v = options.first(where: { $0.1 == k })?.0 { pick(v) } })
    }
}

/// The table of contents. Books without one list their sections. Opens
/// with the current chapter in the middle (and focused on Apple TV), so
/// the chapter before or after is one move away.
private struct BookContentsPane: View {
    let session: BookReaderSession
    @FocusState private var focused: Int?

    var body: some View {
        let stops = session.chapterStops
        let currentID = BookChapterNav.current(in: stops, at: session.cursor)?.index ?? stops.first?.index
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(session.manifest?.landmarkEntries ?? []) { entry in
                        row(entry).accessibilityIdentifier("book.toc.\(entry.title)")
                    }
                    ForEach(stops, id: \.index) { stop in
                        row(stop.entry, level: stop.level, isCurrent: stop.index == currentID)
                            .id(stop.index)
                            .focused($focused, equals: stop.index)
                            .accessibilityIdentifier("book.toc.\(stop.index)")
                    }
                }
                .padding(.vertical, 20)
            }
            .onAppear {
                guard let currentID else { return }
                proxy.scrollTo(currentID, anchor: .center)
                #if os(tvOS)
                DispatchQueue.main.async { focused = currentID }
                #endif
            }
        }
    }

    private func row(_ entry: BookTOCEntry, level: Int = 0, isCurrent: Bool = false) -> some View {
        Button {
            Task {
                await session.jump(to: entry)
                session.isMenuPresented = false
            }
        } label: {
            HStack(spacing: 16) {
                Image(panelName: isCurrent ? "bookmark.fill" : "text.alignleft")
                    .frame(width: 36)
                Text(entry.title).fullTextOnFocus(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, CGFloat(level) * 36)
            .font(AppFont.ui(.callout))
        }
        .fullTextMenu(entry.title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

#if os(tvOS)
/// The drawer's Bookmarks tab (Apple TV): this series' book bookmarks, each
/// with the first words of its page, its chapter and its note (notes are
/// read-only on Apple TV). Select opens the page with that text; a hold
/// offers Remove Bookmark.
private struct BookBookmarksPane: View {
    let session: BookReaderSession

    var body: some View {
        let bookmarks = session.seriesBookmarks
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if bookmarks.isEmpty {
                    Text("No bookmarks in this series yet. Press up on the remote to bookmark the page on screen.")
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("book.bookmarks.empty")
                }
                ForEach(bookmarks) { row($0) }
            }
            .padding(.vertical, 20)
        }
    }

    private func row(_ bookmark: Bookmark) -> some View {
        let available = session.chapters.contains { $0.id == bookmark.chapterID }
        return Button {
            Task { await session.open(bookmark) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Image(panelName: "bookmark.fill").foregroundStyle(.red).frame(width: 36)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(bookmark.pageLabel).fullTextOnFocus(2)
                    Text(chapterTitle(bookmark)).foregroundStyle(.secondary).fullTextOnFocus(1)
                    BookmarkNoteLine(note: bookmark.note)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(AppFont.ui(.callout))
        }
        .disabled(!available)
        .accessibilityIdentifier("book.bookmark.\(bookmark.page).\(bookmark.bookOffset ?? 0)")
        .contextMenu {
            FullTextSection(bookmark.pageLabel)
            Button("Remove Bookmark", role: .destructive) { session.model.removeBookmark(bookmark, undoable: true) }
        }
    }

    /// The book's own chapter name for a bookmark in the open book, else the
    /// book's title.
    private func chapterTitle(_ bookmark: Bookmark) -> String {
        if bookmark.chapterID == session.chapter.id,
           let stop = BookChapterNav.current(in: session.chapterStops, at: BookCursor(section: bookmark.page, page: 0)) {
            return stop.entry.title
        }
        return bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle
    }
}
#endif
