import SwiftUI
import MangaCore
#if os(iOS)
import GameController
#endif

/// In-reader settings menu. A drawer on the right side of the screen, shown
/// over the page while `session.isMenuPresented` is true, so the page stays
/// visible and every change shows up behind it straight away.
///
/// Siri Remote: holding Play/Pause opens it in every reader (and closes
/// it), caught by `ReaderRemoteCatcher`; a Play/Pause press also closes it.
/// Every setting is one row (name left, value right), in one card per
/// section (`SettingsCard`); the focused row's help shows in the strip at
/// the bottom. A click on a row with
/// a chevron slides its choices in on a panel from the right
/// (`.choicePanel`), over the rows, which stay where they are; a click on an
/// On/Off row flips it. Menu closes the choices, then the drawer
/// (`ReaderSession.back()`). The bottom of the settings tab lists every
/// control for the reader on screen (`ReaderControls`).
///
/// Changes apply live through `session.updateSettings(_:)`, which saves them
/// for this series. "Set as Default" copies them to the profile default that
/// series without their own settings use.
///
/// Modeled on Mihon's reading-mode sheet (rows change with the mode) and
/// Kavita's reader settings drawer, laid out like a tvOS settings form.
struct ReaderMenu: View {
    let session: ReaderSession

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var tab: Tab = .settings
    @FocusState private var focus: String?
    /// iPhone and iPad: the default that Set as Default replaced, while its
    /// Undo shows in place of the buttons.
    @State private var replacedDefault: ReaderDefaults?
    /// Apple TV: Set as Default waits for OK.
    @State private var confirmsMakeDefault = false
    /// The groups that are open under the everyday rows (`ReaderMenuGroup`
    /// raw values). They stay as they were left, on this device.
    @State private var openGroups = ReaderMenuGroups.initial
    @Environment(\.featureAccess) private var featureAccess
    /// Save as Preset… asks for a name.
    @State private var savesPreset = false
    #if targetEnvironment(macCatalyst)
    @State private var deletesPreset: PicturePreset?
    #endif
    #if os(iOS)
    /// The open chapter's ink (docs/ANNOTATIONS.md). Nil in the book reader;
    /// its session is nil in the tutorial and the vertical reader.
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    /// Pages pushed over the options (iPhone/iPad): the layers page.
    @State private var pages: [ReaderMenuPage] = []
    // Read Aloud's settings are the whole app's, not the series'.
    @AppStorage(LookupVoices.rateKey) private var speechRate = 1.0
    @AppStorage(ReadAloudHighlight.key) private var highlight = ReadAloudHighlight.sentences.rawValue
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif
    /// Bumped by a Voice pick, whose key depends on the language.
    @State private var voicePicks = 0
    #endif

    enum Tab: String, CaseIterable, Identifiable {
        case settings
        case chapters
        case bookmarks
        /// Apple TV, PDF chapters: search in the PDF's words.
        case search

        var id: String { rawValue }
        var title: String {
            switch self {
            case .settings: return "Settings"
            case .chapters: return "Chapters"
            case .bookmarks: return "Bookmarks"
            case .search: return "Search"
            }
        }
    }

    /// Search is a tab on Apple TV, for a PDF chapter. iPhone and iPad
    /// search a PDF from the Pages panel's magnifier: four tabs didn't fit
    /// an iPhone sheet.
    private var tabs: [Tab] {
        #if os(tvOS)
        if session.canSearchText { return Tab.allCases }
        #endif
        return Tab.allCases.filter { $0 != .search }
    }


    private var settings: ReaderSettings { session.settings }

    /// `settings` as the page follows them: the Mac's Two Pages space asks for two
    /// pages whatever is saved. For what the rows show, never for saving.
    private var shownSettings: ReaderSettings {
        #if targetEnvironment(macCatalyst)
        if session.windowAsksTwoPages { return settings.with(\.layout, .double) }
        #endif
        return settings
    }

    var body: some View {
        #if os(iOS)
        // A stack so the Layers row can push its page inside the popover /
        // sheet. The options themselves keep no bar (and the system glass
        // shows through every page).
        NavigationStack(path: $pages) {
            menu
                .navigationTitle("Options")
                .toolbar(.hidden, for: .navigationBar)
                .containerBackground(.clear, for: .navigation)
                // The top bar Layers panel's "Layers…" opens the options on the layers page.
                .onAppear { openRequestedLayers() }
                .onChange(of: annotations?.layersPageRequested) { _, _ in openRequestedLayers() }
                .navigationDestination(for: ReaderMenuPage.self) { page in
                    switch page {
                    case .layers:
                        if let annotations {
                            ReaderLayersPage(annotations: annotations, session: session)
                        }
                    case .tapZones:
                        TapZonesPage(zones: Binding(get: { settings.tapZones }, set: { set(\.tapZones, $0) }),
                                     invert: Binding(get: { settings.tapZoneInvert }, set: { set(\.tapZoneInvert, $0) }),
                                     mode: settings.mode, direction: settings.direction,
                                     defaults: session.isTutorial ? nil : seriesDefaults, inReader: true)
                    }
                }
        }
        // Its diagram and choices don't fit half a sheet (John, 2026-12-25).
        .preference(key: ReaderOptionsFullHeight.self, value: pages.last == .tapZones)
        #else
        menu
        #endif
    }

    #if os(iOS)
    private func openRequestedLayers() {
        guard let annotations, annotations.layersPageRequested else { return }
        annotations.layersPageRequested = false
        #if targetEnvironment(macCatalyst)
        window?.open(.options) // the closed panel is still built, and may hear it first
        #endif
        if pages.last != .layers { pages = [.layers] }
    }
    #endif

    private var menu: some View {
        layout
            .tvFocusSection()
            .defaultFocus($focus, initialFocus)
            .onAppear {
                if let asked = session.menuTab.flatMap(Tab.init) {
                    tab = asked
                    session.menuTab = nil
                } else {
                    setFocus(initialFocus)
                }
            }
            // Menu closes an open list of choices first, then the drawer
            // (`ReaderSession.back()`). `ReaderRemoteCatcher` takes Menu while
            // the drawer is open, so this works whatever has focus, even none;
            // the handler here is only a fallback. Play/Pause is the catcher's.
            .onRemoteExit { session.back() }
            // However the choices close (Menu, a pick), focus goes back to
            // their row. A tab switch closes them too; focus stays on the tab.
            .onChange(of: session.menuPicker) { old, new in
                guard new == nil, let old, tab == .settings else { return }
                returnFocus(to: pickerSpec(old).key)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reader.menu")
    }

    /// tvOS: a drawer on the right over the page. iPhone/iPad: the content
    /// of the options popover (a sheet on iPhone), see ReaderTouchChrome.
    @ViewBuilder
    private var layout: some View {
        #if os(tvOS)
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                panel
                if tab == .settings { helpStrip }
            }
                .frame(width: 900)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(SettingsCardColor.ground)
                // A row's choices slide in over the drawer; the rows behind
                // keep their place, so focus returns to the same row.
                .choicePanel(isPresented: session.menuPicker != nil) {
                    if let picker = session.menuPicker {
                        choiceList(picker)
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

    #if os(tvOS)
    /// What the focused row does, always in the same place at the bottom of
    /// the drawer, so no help text sits between the rows. Its height is
    /// fixed (three lines), so the rows never move with it.
    private var helpStrip: some View {
        FocusReader($focus) { key in Text(key.flatMap { helpText(key: $0) } ?? "") }
            .font(TextStyle.detail)
            .foregroundStyle(SettingsCardColor.detail)
            .accessibilityIdentifier("reader.menu.help")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, Space.m)
            .padding(.leading, MenuMetrics.leadingInset + RowMetrics.textLeading)
            .padding(.trailing, MenuMetrics.trailingInset + RowMetrics.textLeading)
            .frame(height: 190)
            .overlay(alignment: .top) {
                Rectangle().fill(SettingsCardColor.line).frame(height: SettingsCardMetrics.line)
            }
    }

    /// Help for the row with this focus key.
    private func helpText(key: String) -> String? {
        switch key {
        case "picture.upscaling": return PictureFootnotes.upscaling
        case "makeDefault", "resetToDefault": return Self.defaultsHelp
        default: return ReaderMenuItem(rawValue: key)?.help(in: settings)
        }
    }
    #endif

    private static let defaultsHelp =
        "Changes are saved for this series. Series you haven't changed use your default."

    private var initialFocus: String { (session.offersKoma ? ReaderMenuItem.fourKoma : .mode).rawValue }

    /// Focus changes made in the same pass a view appears are dropped on
    /// tvOS, so set it on the next turn of the run loop.
    private func setFocus(_ key: String) {
        DispatchQueue.main.async { focus = key }
    }

    /// Back to a row when its choices panel closes. The rows are enabled
    /// again in the same pass, and a pick that swaps the reader (paged to
    /// vertical) can have the new reader take focus first, so check again
    /// once the panel has slid away.
    private func returnFocus(to key: String) {
        setFocus(key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if session.menuPicker == nil, tab == .settings, focus != key { focus = key }
        }
    }

    // MARK: Layout

    /// Header, tabs and the open pane all live in one ScrollView, so the
    /// title and tabs scroll away with the options instead of staying pinned
    /// while the rows slide underneath them. The scroll view clips (no
    /// `.scrollClipDisabled()`); the padding inside it leaves room for
    /// focused buttons to grow.
    private var panel: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: MenuMetrics.sectionSpacing) {
                    // The Mac: the title is in the top bar, the tabs are in Contents.
                    if !Platform.isMac {
                    header
                        .id(Self.topID)
                        // Up from any tab lands on Bookmark This Page, even
                        // from the right-hand tabs, which have nothing
                        // directly above them inside the scroll view.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tvFocusSection()
                    SectionTabBar(tabs: tabs, selection: $tab, title: \.title,
                                  identifier: { "reader.menu.tab.\($0.rawValue)" },
                                  focus: $focus, focusKey: { "tab.\($0.rawValue)" },
                                  trackIdentifier: "reader.menu.tabs")
                    }
                    switch tab {
                    case .settings:
                        settingsPane
                    case .chapters:
                        if session.hasOutline {
                            // A PDF with chapters of its own: those first
                            // (where you are, focused), then the series'
                            // books. Four tabs didn't fit an iPhone sheet.
                            OutlineListPane(session: session, focus: $focus, proxy: proxy)
                            ChapterListPane(session: session, focus: $focus, proxy: proxy,
                                            title: "All Chapters", focusesCurrent: false)
                        } else {
                            ChapterListPane(session: session, focus: $focus, proxy: proxy)
                        }
                    case .bookmarks:
                        BookmarkListPane(session: session, focus: $focus)
                    case .search:
                        // Inside the drawer's own scroll view.
                        ReaderTextSearchPane(session: session, scrolls: false)
                    }
                }
                .padding(.leading, MenuMetrics.leadingInset)
                .padding(.trailing, MenuMetrics.trailingInset)
                .padding(.vertical, MenuMetrics.verticalInset)
                #if targetEnvironment(macCatalyst)
                .environment(\.isReaderOptions, true)
                #endif
            }
            // An open list of choices belongs to the Settings tab.
            .onChange(of: tab) { _, _ in session.menuPicker = nil }
            // Search goes when the open chapter isn't a PDF any more.
            .onChange(of: session.canSearchText) { _, can in if !can, tab == .search { tab = .settings } }
            .background {
                FocusReader($focus) { key in
                    Color.clear.onChange(of: key) { _, key in
                        // Focus moving up onto the tabs only scrolls them
                        // into view; bring the title back too.
                        guard key?.hasPrefix("tab.") == true else { return }
                        withMotion { proxy.scrollTo(Self.topID, anchor: .top) }
                    }
                }
            }
            #if os(iOS)
            // Opened while annotating: straight to the Annotations group
            // (John, 2026-12-03), opened and at the top of what shows. The
            // group isn't saved as open for next time.
            #if targetEnvironment(macCatalyst)
            .onChange(of: window?.isOpen(.options), initial: true) { if $1 == true { showAnnotations(proxy) } }
            #else
            .onAppear { showAnnotations(proxy) }
            #endif
            #endif
        }
    }

    #if os(iOS)
    private func showAnnotations(_ proxy: ScrollViewProxy) {
        guard annotations?.isAnnotating == true else { return }
        openGroups.insert(ReaderMenuGroup.annotations.rawValue)
        DispatchQueue.main.async { proxy.scrollTo(Self.annotationsID, anchor: .top) }
    }
    #endif

    private static let topID = "reader.menu.top"
    private static let annotationsID = "reader.menu.annotations.group"

    /// The drawer's spacing on the TV canvas, and the touch values for the
    /// iPhone sheet and iPad popover (iOS form margins, 44 pt targets).
    /// Steppers must fit a 375 pt phone: the Page Timer row is the widest.
    enum MenuMetrics {
        static let leadingInset = platformValue(tv: Space.xl, touch: Platform.isMac ? Space.l : 20)
        /// Help text under a row starts where the row titles do: the text
        /// line inside the platter on tvOS; on iPhone and iPad the rows
        /// have no platter, so their titles (and the Page Timer note) sit
        /// on the edge, and the help text does too.
        static let footnoteLeading = platformValue(tv: RowMetrics.textLeading, touch: 0)
        static let trailingInset = platformValue(tv: Layout.safeSide, touch: Platform.isMac ? Space.l : 20)
        static let verticalInset = platformValue(tv: Layout.safeTop, touch: Space.m)
        static let sectionSpacing = platformValue(tv: 32, touch: Space.l)
        static let paneTop = platformValue(tv: 20, touch: Platform.isMac ? 0 : Space.xs) // the Mac's first heading, as in a book
        static let titleToControl = platformValue(tv: 14, touch: Space.xs)
        static let stepperSpacing = platformValue(tv: 28, touch: Space.s)
        static let stepperButton = platformValue(tv: 50, touch: Size.minTarget)
        static let stepperValue = platformValue(tv: 110, touch: 64)
        /// Touch: the − glyph sits at its target's leading edge and the +
        /// at its trailing edge, so a stepper row's last glyph ends on the
        /// rows' trailing line like the values and chevrons.
        static let lessGlyph: Alignment = .leading
        static let moreGlyph: Alignment = .trailing
        /// Captions between the drawer's rows start on the rows' text line
        /// on the TV (`RowMetrics.textLeading`); the touch form keeps them
        /// on its own margin.
        static let captionLeading = platformValue(tv: RowMetrics.textLeading, touch: 0)
    }

    private var header: some View {
        #if os(iOS)
        // Share Page at the header's trailing end, on the line the rows'
        // values end on (John, 2026-11-30; it left the hold menu).
        HStack(alignment: .top, spacing: Space.s) {
            headerText
            Spacer(minLength: 0)
            ReaderShareButton(session: session)
        }
        #else
        headerText
        #endif
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(session.series.title)
                .font(AppFont.ui(.headline))
                .fullTextWraps(1)
                .accessibilityIdentifier("reader.menu.title")
            ValueRowStack(spacing: 16) {
                Text(session.chapter.title)
                let position = ReaderMenuOptions.positionLabel(visiblePages: session.visiblePages,
                                                               pageCount: session.pageCount)
                if !position.isEmpty {
                    if !textSize.stacksRows { Text("·") }
                    Text(position).accessibilityIdentifier("reader.menu.position")
                }
            }
            .font(AppFont.ui(.callout))
            .foregroundStyle(.secondary)
            .fullTextWraps(1)
            // iPhone/iPad: the top bar has Bookmark and the page bar has
            // Pages (John, 2026-11-29), so the options don't repeat them.
            #if os(tvOS)
            // No note button: Apple TV shows notes written on iPhone or iPad
            // but doesn't add or edit them (John, 2026-12-08). One under
            // the other at the large text sizes.
            let row = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.l))
            row {
                bookmarkButton
                browsePagesButton
            }
            .padding(.top, 12)
            #endif
        }
        // Full width and its own focus section, so pressing up from any tab
        // (even the right-most) reaches the bookmark button.
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
        .fullTextMenu(session.series.title, session.chapter.title)
    }

    /// Bookmarks the page on screen, or removes its bookmark.
    private var bookmarkButton: some View {
        let on = session.isShowingBookmarkedPage
        return Button {
            session.toggleBookmark()
        } label: {
            Label(on ? "Remove Bookmark" : "Bookmark This Page", panelImage: on ? "bookmark.fill" : "bookmark")
                .font(AppFont.ui(.callout))
                .lineLimit(1) // full-text: fixed label
                .padding(.vertical, RowMetrics.textInset)
        }
        .disabled(session.loadState != .loaded || session.edge != nil)
        .focused($focus, equals: "bookmark")
        .accessibilityIdentifier("reader.menu.bookmark")
        .accessibilityValue(on ? "on" : "off")
    }

    /// Closes the menu and opens the page scrubber.
    private var browsePagesButton: some View {
        Button {
            session.openScrubber()
        } label: {
            Label("Pages", panelImage: "square.grid.3x1.below.line.grid.1x2")
                .font(AppFont.ui(.callout))
                .lineLimit(1) // full-text: fixed label
                .padding(.vertical, RowMetrics.textInset)
        }
        .disabled(session.loadState != .loaded || session.pageCount == 0)
        .focused($focus, equals: "browsePages")
        .accessibilityIdentifier("reader.menu.browsePages")
    }

    // MARK: Settings

    /// One row per setting, laid out like a settings form: the setting's
    /// name on the left and its value on the right. A row with a chevron
    /// opens its choices on the slide-in panel (`PanelChoiceList` on
    /// `.choicePanel`, see `layout`); an On/Off row flips with a click.
    /// On iPhone and iPad, column width, auto-scroll and contrast are
    /// − value + steppers; on Apple TV they open their choices like the rest.
    private var settingsPane: some View {
        let plan = ReaderMenuOptions.plan(for: shownSettings, touch: !Platform.isTV, koma: session.offersKoma)
        return VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Platform.isMac ? 0 : Space.s)) {
            // The first screen: what people change while reading. The rest
            // sits in groups that open in place (John, 2026-12-04), the
            // same on Apple TV, iPhone and iPad.
            #if os(iOS)
            sectionTitle(ReaderMenuSection.reading.title, identifier: "reader.menu.section.reading",
                         changed: ReaderMenuOptions.differs(plan.everyday, settings: settings, defaults: seriesDefaults))
            ForEach(plan.everyday) { item in
                row(item)
            }
            ReaderSeriesWordsRow(series: session.series.ref) { session.isMenuPresented = false }
            if !Platform.isMac { Divider().padding(.vertical, Space.s) }
            #else
            SettingsCard {
                ForEach(plan.everyday) { item in
                    row(item)
                }
                // iPhone and iPad use the screen's own brightness instead.
                pictureRow(.brightness)
            }
            #endif
            ForEach(plan.groups) { group in
                settingsGroup(group)
            }
            #if os(iOS)
            // The page reader's ink, its own group between the reading
            // rows and Picture (settings stay grouped, John): never in the
            // tutorial or the vertical reader.
            if let annotations, annotations.session != nil {
                annotationsPane(annotations)
            }
            #endif
            picturePane
            #if os(iOS)
            if let pdf = session.readAloudPDF {
                groupSection(.readAloud, changed: false) {
                    pickerRow(.readAloud(.voice))
                    helpText("Reads in \(pdf.languageName). Each language keeps its own voice; more in \(Platform.isMac ? "System Settings" : "Settings") > Accessibility > Read & Speak > Voices.")
                    pickerRow(.readAloud(.speechRate))
                    pickerRow(.readAloud(.highlight))
                }
            }
            #endif
            // The tutorial saves no settings, so no Set as Default there.
            if !session.isTutorial {
                #if os(iOS)
                if !Platform.isMac { Divider().padding(.vertical, Space.s) }
                #endif
                defaultsSection
                    // Apple TV only (iPhone and iPad offer Undo instead).
                    .alert("Use these settings for every \(defaultScope)?", isPresented: $confirmsMakeDefault) {
                        Button("Set as Default") { model.setDefaultReaderSettings(settings, from: session.series) }
                            .accessibilityIdentifier("reader.menu.makeDefault.confirm")
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Series you changed yourself keep their own settings.")
                    }
            }
            #if os(iOS)
            // Only what's connected, closed like the other groups (John,
            // 2026-12-25).
            // The Mac: Help > Keyboard Shortcuts.
            if ReaderControlsLegend.hasSomethingToShow, !Platform.isMac {
                Divider().padding(.vertical, Space.s)
                groupSection(.controls, changed: false) { ReaderControlsLegend(mode: settings.mode) }
            }
            #else
            ReaderControlsLegend(mode: settings.mode)
            #endif
        }
        .padding(.top, MenuMetrics.paneTop)
        #if os(tvOS)
        // `.secondary` is too faint on the solid light ground.
        .foregroundStyle(Color.primary, SettingsCardColor.detail)
        #endif
    }

    private func settingsGroup(_ group: ReaderMenuOptions.Plan.Group) -> some View {
        groupSection(group.group,
                     changed: ReaderMenuOptions.differs(group.items, settings: settings, defaults: seriesDefaults)) {
            ForEach(group.items.filter {
                ($0 != .orientationLock || Platform.canLockOrientation) && $0 != .pageTimerBorder
            }) { item in
                row(item)
            }
            // The page timer turns pages: with the page rows, as
            // Auto-Scroll sits with the vertical reader's.
            if group.group == .display, settings.mode == .paged {
                row(.autoScroll)
                // Its border's colour, right under the timer's speed.
                if group.items.contains(.pageTimerBorder) {
                    row(.pageTimerBorder)
                }
            }
        }
    }

    /// One closed group of setting rows: its title row, and its rows while
    /// it is open. One card on Apple TV, a rail on iPhone and iPad.
    @ViewBuilder
    private func groupSection<Rows: View>(_ group: ReaderMenuGroup, changed: Bool,
                                          @ViewBuilder rows: () -> Rows) -> some View {
        let isOpen = openGroups.contains(group.rawValue)
        #if os(tvOS)
        SettingsCard {
            if isOpen { rows() }
        } header: {
            groupHeader(group, changed: changed)
        }
        #else
        groupHeader(group, changed: changed)
        if isOpen {
            SettingsGroupRows { rows() }
        }
        #endif
    }

    /// A group's title as a row: a click or tap opens the group in place
    /// and closes it again. The chevron points down while it is closed and
    /// up while it is open. `changed`: the series has its own value for
    /// one of the group's rows, so "This Series" sits before the chevron
    /// (Reset to Default clears it). Never in the tutorial, which saves
    /// nothing.
    private func groupHeader(_ group: ReaderMenuGroup, changed: Bool = false) -> some View {
        let isOpen = openGroups.contains(group.rawValue)
        let marked = changed && !session.isTutorial
        let title = group.title(touch: !Platform.isTV)
        let toggle = {
            if isOpen { openGroups.remove(group.rawValue) } else { openGroups.insert(group.rawValue) }
            ReaderMenuGroups.save(openGroups)
        }
        #if targetEnvironment(macCatalyst)
        return MacOptionHeading(title: title, isOpen: isOpen, isChanged: marked, toggle: toggle)
            .padding(.top, Space.s)
            .accessibilityLabel(title)
            .accessibilityValue((isOpen ? "Open" : "Closed") + (marked ? ", changed for this series" : ""))
            .accessibilityIdentifier(ReaderMenuGroups.identifier(group))
        #else
        return Button(action: toggle) {
            HStack(spacing: Space.s) {
                // The title sits on the rows' text line.
                Image(panelName: group.icon)
                    .font(AppFont.ui(.body))
                    .tvLargestText(.accessibility1)
                    .frame(width: textSize.stacksRows ? nil : Self.groupIconWidth)
                    .accessibilityHidden(true)
                ValueRowStack(spacing: Space.s) {
                    Text(title)
                        // The rows' size on Apple TV: weight, icon and band set
                        // it apart, never size (John, 2026-12-21).
                        .font(Platform.isTV ? AppFont.ui(.body, weight: .semibold) : AppFont.ui(.headline))
                        .rowLines()
                    Spacer(minLength: 0)
                    if marked {
                        Text("This Series")
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: fixed label
                    }
                }
                Image(panelName: isOpen ? "chevron.up" : "chevron.down")
                    .font(AppFont.ui(.body, weight: .semibold))
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, RowMetrics.textInset)
            .frame(maxWidth: .infinity, minHeight: RowMetrics.minHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .focused($focus, equals: "group.\(group.rawValue)")
        .accessibilityLabel(title)
        .accessibilityValue((isOpen ? "Open" : "Closed") + (marked ? ", changed for this series" : ""))
        .accessibilityIdentifier(ReaderMenuGroups.identifier(group))
        #endif
    }

    #if os(tvOS)
    private static let groupIconWidth = SettingsCardMetrics.iconWidth
    #else
    private static let groupIconWidth = SettingsGroupMetrics.iconWidth
    #endif

    @ViewBuilder
    private func row(_ item: ReaderMenuItem) -> some View {
        #if os(tvOS)
        control(item).accessibilityHint(item.help(in: settings) ?? "")
        #elseif targetEnvironment(macCatalyst)
        let help = item.help(in: settings)
        control(item).help(help ?? "")
        if let help, showsHelp(item) {
            MacOptionHelp(help).accessibilityIdentifier("reader.menu.\(item.rawValue).hint")
        }
        #else
        control(item)
        if let help = item.help(in: settings) {
            PanelFootnote(help, leading: MenuMetrics.footnoteLeading).helpTextSpacing()
                .accessibilityIdentifier("reader.menu.\(item.rawValue).hint")
        }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// Under the row only while it says something about the value it's on;
    /// the rest is the row's tooltip.
    private func showsHelp(_ item: ReaderMenuItem) -> Bool {
        switch item {
        case .fourKoma: session.komaIsOn
        case .splitWidePages: settings.splitWidePages
        case .dimInDarkMode: settings.dimsInDarkMode
        case .lookUp: settings.lookUp
        case .doubleTapZoom: true
        default: false
        }
    }
    #endif

    /// Help for a row that isn't a `ReaderMenuItem`.
    private func helpText(_ text: String) -> some View {
        #if targetEnvironment(macCatalyst)
        MacOptionHelp(text)
        #else
        PanelFootnote(text, leading: MenuMetrics.footnoteLeading)
        #endif
    }

    @ViewBuilder
    private func control(_ item: ReaderMenuItem) -> some View {
        switch item {
        case .mode, .layout, .direction, .fit, .zoom, .background, .orientationLock,
             .pencilDraws, .pageTimerBorder, .doubleTapZoom, .lookUpPageLanguage:
            pickerRow(.setting(item))
        case .tapZones:
            // Touch screens only: layout and Invert on their own page with
            // a live diagram (John, 2026-12-21).
            #if os(iOS)
            if ReaderSettings.tapsTurn {
                PanelValueRow(title: item.title, value: settings.tapZonesSummary) { pages.append(.tapZones) }
                    .accessibilityIdentifier("reader.menu.tapZones")
            }
            #else
            EmptyView()
            #endif
        case .komaView:
            // iPad, Mac and Apple TV; an iPhone always shows two panels.
            if Platform.isPadOrMac || Platform.isTV { pickerRow(.setting(item)) }
        case .fourKoma:
            toggleRow(item, isOn: session.komaIsOn) { set(\.fourKoma, session.komaIsOn ? .off : .automatic) }
        case .firstPageAlone:
            // The one pairing control. It is saved per series, so it also
            // fixes a book whose spreads come out split (the old "Shift by
            // one" did the same thing and was folded into it).
            toggleRow(item, isOn: settings.showsFirstPageAlone) {
                session.updateSettings(settings.withFirstPageAlone(!settings.showsFirstPageAlone))
            }
        case .cropBorders:
            toggleRow(item, isOn: settings.cropBorders) { set(\.cropBorders, !settings.cropBorders) }
        case .dimInDarkMode:
            toggleRow(item, isOn: settings.dimsInDarkMode) { set(\.dimsInDarkMode, !settings.dimsInDarkMode) }
        case .keepZoom:
            toggleRow(item, isOn: settings.keepZoom) { set(\.keepZoom, !settings.keepZoom) }
        case .naturalScrolling:
            toggleRow(item, isOn: settings.naturalScrolling) { set(\.naturalScrolling, !settings.naturalScrolling) }
        case .splitWidePages:
            toggleRow(item, isOn: settings.splitWidePages) { set(\.splitWidePages, !settings.splitWidePages) }
        case .directionCue:
            toggleRow(item, isOn: settings.showsDirectionCue) {
                set(\.showsDirectionCue, !settings.showsDirectionCue)
            }
        case .progressStrip:
            toggleRow(item, isOn: settings.showsProgressStrip) {
                set(\.showsProgressStrip, !settings.showsProgressStrip)
            }
        case .brightnessSlide:
            toggleRow(item, isOn: settings.brightnessSlide) {
                set(\.brightnessSlide, !settings.brightnessSlide)
            }
        case .lookUp:
            toggleRow(item, isOn: settings.lookUp) { set(\.lookUp, !settings.lookUp) }
        case .webtoonWidth, .autoScroll:
            #if os(tvOS)
            pickerRow(.setting(item))
            #elseif targetEnvironment(macCatalyst)
            if item == .autoScroll {
                MacOptionSlider(title: autoScrollTitle, steps: WebtoonAutoScroll.steps.count,
                                index: WebtoonAutoScroll.stepIndex(session.autoScrollLevel),
                                label: WebtoonAutoScroll.label(session.autoScrollLevel), identifier: "reader.menu.autoScroll") {
                    session.setAutoScrollLevel(WebtoonAutoScroll.steps[$0])
                }
            } else {
                MacOptionSlider(title: item.title, steps: ReaderMenuOptions.webtoonWidths.count,
                                index: ReaderMenuOptions.nearestWidthIndex(settings.webtoonWidth),
                                label: ReaderMenuOptions.widthLabel(settings.webtoonWidth), identifier: "reader.menu.webtoonWidth") {
                    set(\.webtoonWidth, ReaderMenuOptions.webtoonWidths[$0])
                }
            }
            #else
            stepperSection(item == .autoScroll ? autoScrollTitle : item.title) {
                if item == .autoScroll { playControls } else { widthStepper }
            }
            #endif
        }
    }

    /// The same speed turns pages in the page reader.
    private var autoScrollTitle: String {
        settings.mode == .paged ? "Page Timer" : ReaderMenuItem.autoScroll.title
    }

    private func toggleRow(_ item: ReaderMenuItem, isOn: Bool, toggle: @escaping () -> Void) -> some View {
        PanelValueRow(title: item.title, isOn: isOn, toggle: toggle)
            .focused($focus, equals: item.rawValue)
            .accessibilityIdentifier("reader.menu.\(item.rawValue)")
    }

    /// A row that opens its choices: on the slide-in panel on tvOS, as the
    /// system pop-up menu on iPhone and iPad (MenuValueRow).
    @ViewBuilder
    private func pickerRow(_ picker: ReaderMenuPicker) -> some View {
        let spec = pickerSpec(picker)
        #if os(tvOS)
        let value = spec.choices.first { $0.id == spec.selected }?.title ?? ""
        PanelValueRow(title: spec.title, value: value) {
            session.previewedPicture = nil
            session.menuPicker = picker
            setFocus("\(spec.key).\(spec.selected)")
        }
        .focused($focus, equals: spec.key)
        .accessibilityIdentifier("reader.menu.\(spec.key)")
        #else
        let choices: [MenuChoice<String>] = spec.choices.map { MenuChoice(id: $0.id, title: $0.title, isEnabled: $0.isEnabled) }
        MenuValueRow(title: spec.title, choices: choices, selected: spec.selected,
                     pick: { spec.pick($0) }, identifier: "reader.menu.\(spec.key)")
        #endif
    }

    /// The open row's choices, on the slide-in panel.
    private func choiceList(_ picker: ReaderMenuPicker) -> some View {
        let spec = pickerSpec(picker)
        return PanelChoiceList(title: spec.title, choices: spec.choices, selected: spec.selected,
                               identifierPrefix: "reader.menu.\(spec.key)", focusPrefix: spec.key,
                               focus: $focus, footnote: spec.footnote) { key in
            spec.pick(key)
            closePicker()
        }
        .onAppear { setFocus("\(spec.key).\(spec.selected)") }
        // Live preview (John 2026-12-20): the highlighted choice shows on
        // the page; Select keeps it, Menu goes back to the value the list
        // opened with (the preview is dropped with the list, see
        // `ReaderSession.shownPicture`).
        .background {
            FocusReader($focus) { key in
                Color.clear.onChange(of: key) { _, key in
                    guard let preview = spec.preview, let key, key.hasPrefix(spec.key + ".") else { return }
                    session.previewedPicture = preview(String(key.dropFirst(spec.key.count + 1)))
                }
            }
        }
    }

    /// Back to the rows, with focus on the row that was open.
    private func closePicker() {
        guard session.menuPicker != nil else { return }
        // onChange(of: menuPicker) puts focus back on the row.
        session.menuPicker = nil
    }

    private struct PickerSpec {
        /// Focus key of the row; identifiers are `reader.menu.<key>`.
        let key: String
        let title: String
        let choices: [PanelChoice]
        let selected: String
        var footnote: String? = nil
        let pick: (String) -> Void
        /// Picture rows: the picture settings a choice would give, shown on
        /// the page while it's highlighted on Apple TV.
        var preview: ((String) -> PictureSettings?)? = nil

        func previewing(_ preview: @escaping (String) -> PictureSettings?) -> PickerSpec {
            var spec = self
            spec.preview = preview
            return spec
        }
    }

    private func pickerSpec(_ picker: ReaderMenuPicker) -> PickerSpec {
        switch picker {
        case .setting(let item):
            switch item {
            case .mode:
                return spec(item, ReadingMode.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.mode) { set(\.mode, $0) }
            case .layout:
                return spec(item, PageLayout.options(touch: !Platform.isTV).map { ($0, $0.rawValue, $0.title) },
                            selected: shownSettings.layout) {
                    #if targetEnvironment(macCatalyst)
                    window?.asksTwoPages = false
                    session.windowAsksTwoPages = false
                    #endif
                    set(\.layout, $0)
                }
            case .direction:
                return spec(item, ReadingDirection.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.direction) { set(\.direction, $0) }
            case .fit:
                return spec(item, PageFit.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.fit) { set(\.fit, $0) }
            case .zoom:
                // Apple TV adds Half Page after the magnifications
                // (`HalfPageZoom`, John 2026-12-02).
                let choices = ReaderMenuOptions.zoomChoices(tv: Platform.isTV)
                let selected = settings.zoomChoice(halfPageAvailable: Platform.isTV)
                return spec(item.rawValue, Self.title(item), choices.map { ($0, $0.id, $0.title) },
                            selected: selected,
                            footnote: selected == .halfPage ? ReaderMenuOptions.halfPageFootnote : nil) { choice in
                    session.updateSettings(settings.with(zoomChoice: choice).normalizedPairing)
                }
            case .background:
                return spec(item, ReaderBackground.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.background) { set(\.background, $0) }
            case .orientationLock:
                return spec(item, OrientationLock.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.orientationLock) { set(\.orientationLock, $0) }
            case .doubleTapZoom:
                return spec(item, settings.doubleTapChoices().map { ($0, $0.rawValue, $0.title()) },
                            selected: settings.doubleTapZoom) { set(\.doubleTapZoom, $0) }
            case .pencilDraws:
                return spec(item, ApplePencilDraws.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.pencilDraws) { set(\.pencilDraws, $0) }
            case .komaView:
                return spec(item, KomaView.choices(tv: Platform.isTV).map { ($0, $0.rawValue, $0.title(tv: Platform.isTV)) },
                            selected: Platform.isTV && settings.komaView == .pair ? .strip : settings.komaView) { set(\.komaView, $0) }
            case .lookUpPageLanguage:
                return spec(item, LookUpPageLanguage.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.lookUpPageLanguage) { set(\.lookUpPageLanguage, $0) }
            case .pageTimerBorder:
                return spec(item, PageTimerBorder.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: settings.pageTimerBorder,
                            footnote: ReaderMenuOptions.pageTimerBorderFootnote) { set(\.pageTimerBorder, $0) }
            case .webtoonWidth:
                return steps(item.rawValue, item.title, ReaderMenuOptions.webtoonWidths,
                             selected: settings.webtoonWidth, label: ReaderMenuOptions.widthLabel) { set(\.webtoonWidth, $0) }
            case .autoScroll:
                return spec(item.rawValue, autoScrollTitle, WebtoonAutoScroll.steps.map { ($0, "\($0)", WebtoonAutoScroll.label($0)) },
                            selected: WebtoonAutoScroll.nearestStep(session.autoScrollLevel)) { session.setAutoScrollLevel($0) }
            case .fourKoma, .firstPageAlone, .cropBorders, .dimInDarkMode, .keepZoom, .naturalScrolling, .splitWidePages, .directionCue,
                 .progressStrip, .brightnessSlide, .tapZones, .lookUp:
                // Toggles and Tap Zones' page never open a list.
                return PickerSpec(key: item.rawValue, title: item.title, choices: [], selected: "", pick: { _ in })
            }
        case .picture(let item):
            let key = "picture.\(item.rawValue)"
            switch item {
            case .color:
                return spec(key, item.title, PictureColorMode.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: picture.color) { set(\.picture.color, $0) }.previewing(previewer(\.color))
            case .tint:
                return spec(key, item.title, PageTint.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: picture.tint,
                            footnote: PictureFootnotes.tint) { set(\.picture.tint, $0) }.previewing(previewer(\.tint))
            case .tone:
                return spec(key, item.title, PictureTone.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: picture.tone,
                            footnote: PictureFootnotes.tone) { set(\.picture.tone, $0) }.previewing(previewer(\.tone))
            case .denoise:
                return spec(key, item.title, PictureDenoise.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: picture.denoise,
                            footnote: PictureFootnotes.denoise) { set(\.picture.denoise, $0) }.previewing(previewer(\.denoise))
            case .sharpen:
                return spec(key, item.title, PictureSharpen.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: picture.sharpen) { set(\.picture.sharpen, $0) }.previewing(previewer(\.sharpen))
            case .upscaling:
                return spec(key, item.title, PictureUpscaling.allCases.map { ($0, $0.rawValue, $0.title) },
                            selected: picture.upscaling,
                            footnote: PictureFootnotes.upscaling) {
                    set(\.picture.upscaling, $0)
                }.previewing(previewer(\.upscaling))
            case .brightness:
                return steps(key, item.title, PictureSettings.brightnessSteps, selected: picture.brightness,
                             label: PictureSettings.brightnessLabel, preview: \.brightness) { set(\.picture.brightness, $0) }
            case .contrast:
                return steps(key, item.title, PictureSettings.contrastSteps, selected: picture.contrast,
                             label: PictureSettings.contrastLabel, preview: \.contrast) { set(\.picture.contrast, $0) }
            }
        #if os(iOS)
        case .readAloud(.voice):
            _ = voicePicks
            let language = session.readAloudPDF?.language ?? "en"
            return spec("readAloud.voice", "Voice", LookupVoices.choices(for: language),
                        selected: LookupVoices.chosen(for: language)) {
                UserDefaults.standard.set($0, forKey: LookupVoices.voiceKey(for: language))
                voicePicks += 1
            }
        case .readAloud(.speechRate):
            return spec("readAloud.speechRate", "Speaking Rate", LookupVoices.rates.map { ($0, "\($0)", LookupVoices.rateLabel($0)) },
                        selected: speechRate) { speechRate = $0 }
        case .readAloud(.highlight):
            return spec("readAloud.highlight", "Highlight",
                        ReadAloudHighlight.allCases.map { ($0.rawValue, $0.rawValue, $0.title) },
                        selected: highlight) { highlight = $0 }
        #endif
        case .picturePreset:
            // Picking copies the preset (no link, John 2026-12-20). A picture
            // that matches none shows as Custom, which keeps it as it is.
            let presets = model.picturePresets
            let match = PicturePreset.matching(picture, in: presets)
            var choices = presets.map { PanelChoice(id: $0.id, title: $0.name) }
            // On the Mac Original until something is changed.
            let own = Platform.isMac && picture.onThisDevice.isDefault ? "Original" : "Custom"
            if match == nil { choices.insert(PanelChoice(id: Self.customPreset, title: own), at: 0) }
            return PickerSpec(key: "picture.preset", title: "Preset", choices: choices,
                              selected: match?.id ?? Self.customPreset,
                              footnote: "Picking a preset copies its picture settings to this series.",
                              pick: { id in
                                  if let preset = presets.first(where: { $0.id == id }) { set(\.picture, preset.applied(to: picture)) }
                              },
                              preview: { id in presets.first { $0.id == id }?.applied(to: picture) ?? picture })
        }
    }

    private static let customPreset = "custom"

    /// A picture row's preview: the saved picture with the highlighted choice.
    private func previewer<V: RawRepresentable>(_ path: WritableKeyPath<PictureSettings, V>) -> (String) -> PictureSettings?
    where V.RawValue == String {
        let picture = self.picture
        return { id in
            guard let value = V(rawValue: id) else { return nil }
            var preview = picture
            preview[keyPath: path] = value
            return preview
        }
    }

    /// Apple TV: a stepped amount as a list. Choices are named by their
    /// percent ("picture.brightness.-10"). `label` snaps to the nearest step,
    /// so a value between two steps picks that one.
    private func steps(_ key: String, _ title: String, _ steps: [Double], selected: Double,
                       label: (Double) -> String, preview: WritableKeyPath<PictureSettings, Double>? = nil,
                       select: @escaping (Double) -> Void) -> PickerSpec {
        let options = steps.map { ($0, "\(Int(($0 * 100).rounded()))", label($0)) }
        let list = spec(key, title, options, selected: steps.first { label($0) == label(selected) } ?? selected,
                        select: select)
        guard let preview else { return list }
        let picture = self.picture
        return list.previewing { id in
            guard let value = options.first(where: { $0.1 == id })?.0 else { return nil }
            var shown = picture
            shown[keyPath: preview] = value
            return shown
        }
    }

    private func spec<V: Hashable>(_ item: ReaderMenuItem, _ options: [(V, String, String)], selected: V,
                                   footnote: String? = nil, enabled: (V) -> Bool = { _ in true },
                                   select: @escaping (V) -> Void) -> PickerSpec {
        spec(item.rawValue, Self.title(item), options, selected: selected, footnote: footnote,
             enabled: enabled, select: select)
    }

    /// The row's name on this device: on touch screens the zoom row is how
    /// far a double tap zooms ("Zoom Level", under Double Tap to Zoom).
    static func title(_ item: ReaderMenuItem) -> String {
        Platform.isTV ? item.title : item.touchTitle
    }

    /// A group's title in the options (and Picture's), on the rows' margin.
    /// A group's title. `changed`: the series has its own value for one of
    /// the group's rows, so "This Series" sits at the trailing end of the
    /// title's line, on the rows' trailing line (Reset to Default at the
    /// bottom clears it). Never in the tutorial, which saves nothing.
    private func sectionTitle(_ title: String, identifier: String, changed: Bool = false) -> some View {
        #if targetEnvironment(macCatalyst)
        MacOptionHeading(title: title, isChanged: changed && !session.isTutorial).accessibilityIdentifier(identifier)
        #else
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(title)
                .font(AppFont.ui(.headline))
                .lineLimit(1) // full-text: fixed label
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier)
            Spacer(minLength: 0)
            if changed, !session.isTutorial {
                Text("This Series")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
                    .accessibilityLabel("Changed for this series")
                    .accessibilityIdentifier("\(identifier).changed")
            }
        }
        #endif
    }

    /// The defaults this series' settings are compared with ("This Series").
    private var seriesDefaults: ReaderSettings {
        model.libraryDefaultReaderSettings(for: session.series)
    }

    private func spec<V: Hashable>(_ key: String, _ title: String, _ options: [(V, String, String)], selected: V,
                                   footnote: String? = nil, enabled: (V) -> Bool = { _ in true },
                                   select: @escaping (V) -> Void) -> PickerSpec {
        PickerSpec(key: key, title: title,
                   choices: options.map { PanelChoice(id: $0.1, title: $0.2, isEnabled: enabled($0.0)) },
                   selected: options.first { $0.0 == selected }?.1 ?? "",
                   footnote: footnote,
                   pick: { k in if let value = options.first(where: { $0.1 == k })?.0 { select(value) } })
    }

    #if os(iOS)
    /// A stepper row, one row like the others: the title on the left and
    /// − value + on the right, ending on the rows' trailing line, so a thumb
    /// reaches it and it takes one row (John, 2026-11-30). Apple TV opens a
    /// list instead (`steps`).
    private func stepperSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        ValueRowStack {
            Text(title)
                .rowLines()
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            content()
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, minHeight: Size.minTarget)
    }

    private var widthStepper: some View {
        let width = settings.webtoonWidth
        return HStack(spacing: MenuMetrics.stepperSpacing) {
            Button {
                set(\.webtoonWidth, ReaderMenuOptions.steppedWidth(width, by: -1))
            } label: {
                Image(panelName: "minus").frame(width: MenuMetrics.stepperButton, alignment: MenuMetrics.lessGlyph).lineHeightLabel()
            }
            .disabled(!ReaderMenuOptions.canStepWidth(width, by: -1))
            .focused($focus, equals: "webtoonWidth.decrease")
            .accessibilityLabel("Narrower")
            .accessibilityIdentifier("reader.menu.webtoonWidth.decrease")

            Text(ReaderMenuOptions.widthLabel(width))
                .font(AppFont.numbers(.callout))
                .frame(minWidth: MenuMetrics.stepperValue)
                .accessibilityIdentifier("reader.menu.webtoonWidth.value")

            Button {
                set(\.webtoonWidth, ReaderMenuOptions.steppedWidth(width, by: 1))
            } label: {
                Image(panelName: "plus").frame(width: MenuMetrics.stepperButton, alignment: MenuMetrics.moreGlyph).lineHeightLabel()
            }
            .disabled(!ReaderMenuOptions.canStepWidth(width, by: 1))
            .focused($focus, equals: "webtoonWidth.increase")
            .accessibilityLabel("Wider")
            .accessibilityIdentifier("reader.menu.webtoonWidth.increase")
        }
    }

    /// Auto-scroll (vertical) or page-timer (paged) speed, as a named step
    /// (saved for the profile, not the series). The same speed drives both.
    /// No Start button (John, 2026-11-28): Play/Pause in the reader starts
    /// and stops it, and the paged reader shows a countdown ring while it
    /// runs. The same − value + stepper as Column Width (playing is the
    /// chrome's Play button).
    private var playControls: some View {
        let level = session.autoScrollLevel
        return HStack(spacing: MenuMetrics.stepperSpacing) {
                Button {
                    session.setAutoScrollLevel(WebtoonAutoScroll.stepped(level, by: -1))
                } label: {
                    Image(panelName: "minus").frame(width: MenuMetrics.stepperButton, alignment: MenuMetrics.lessGlyph).lineHeightLabel()
                }
                .disabled(!WebtoonAutoScroll.canStep(level, by: -1))
                .accessibilityLabel("Slower")
                .accessibilityIdentifier("reader.menu.autoScroll.slower")

                Text(WebtoonAutoScroll.label(level))
                    .font(AppFont.ui(.callout))
                    .frame(minWidth: MenuMetrics.stepperValue)
                    .accessibilityIdentifier("reader.menu.autoScroll.value")

                Button {
                    session.setAutoScrollLevel(WebtoonAutoScroll.stepped(level, by: 1))
                } label: {
                    Image(panelName: "plus").frame(width: MenuMetrics.stepperButton, alignment: MenuMetrics.moreGlyph).lineHeightLabel()
                }
                .disabled(!WebtoonAutoScroll.canStep(level, by: 1))
                .accessibilityLabel("Faster")
                .accessibilityIdentifier("reader.menu.autoScroll.faster")
        }
    }
    #endif

    /// What Set as Default reaches: PDFs have a default of their own.
    private var defaultScope: String { session.series.format == .pdf ? "PDF" : "series" }

    /// Set as Default: iPhone and iPad save it and offer Undo in place;
    /// Apple TV asks first.
    private func makeDefault() {
        if Platform.isTV {
            confirmsMakeDefault = true
            return
        }
        let previous = model.readerDefaults
        model.setDefaultReaderSettings(settings, from: session.series)
        replacedDefault = previous
        Task { @MainActor in
            try? await Task.sleep(for: UndoCenter.duration)
            if replacedDefault == previous { replacedDefault = nil }
        }
    }

    /// Nothing to reset. A layout of the series' own can equal the default.
    private func follows(_ mine: ReaderSettings) -> Bool {
        settings == mine && model.state.profileData[model.activeProfile.id.uuidString]?.readerOverrides[session.series.ref.storageKey]?.layout == nil
    }

    private func resetToDefault(_ mine: ReaderSettings) {
        session.updateSettings(mine)
        // Also a layout of the series' own that equals this device's.
        if !session.isTutorial { model.removeReaderSettings(for: session.series) }
    }

    private var defaultsSection: some View {
        #if targetEnvironment(macCatalyst)
        macDefaults
        #else
        allDefaults
        #endif
    }

    private var allDefaults: some View {
        let profileDefault = model.libraryDefaultReaderSettings(for: session.series)
        return VStack(alignment: .leading, spacing: 18) {
            #if os(tvOS)
            // Never disabled, so focus never jumps.
            SettingsCard {
                Button("Set as Default") { makeDefault() }
                    .focused($focus, equals: "makeDefault")
                    .accessibilityHint(Self.defaultsHelp)
                    .accessibilityIdentifier("reader.menu.makeDefault")
                Button("Reset to Default") { resetToDefault(profileDefault) }
                    .focused($focus, equals: "resetToDefault")
                    .accessibilityHint(Self.defaultsHelp)
                    .accessibilityIdentifier("reader.menu.resetToDefault")
            }
            #else
            Text(Self.defaultsHelp)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, MenuMetrics.captionLeading)
                .accessibilityIdentifier("reader.menu.defaults.hint")
            if let replaced = replacedDefault {
                // Set as Default changes every series that has no settings
                // of its own, so it can be taken back right here, where the
                // finger already is (audit 2026-12-04).
                HStack(spacing: Space.s) {
                    Text("Now the default for every \(defaultScope)")
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Undo") {
                        model.readerDefaults = replaced
                        replacedDefault = nil
                    }
                        .font(AppFont.ui(.callout))
                        .frame(minHeight: Size.minTarget)
                        .accessibilityIdentifier("reader.menu.undoDefault")
                }
                .padding(.leading, MenuMetrics.captionLeading)
                .accessibilityIdentifier("reader.menu.defaultSaved")
            } else {
                ValueRowStack(spacing: 20) {
                    Button { makeDefault() } label: {
                        Text("Set as Default").lineLimit(1).padding(.vertical, RowMetrics.textInset) // full-text: fixed label
                            .frame(minHeight: Size.minTarget)
                    }
                        .focused($focus, equals: "makeDefault")
                        .accessibilityIdentifier("reader.menu.makeDefault")
                        .disabled(profileDefault == settings)
                    Button { resetToDefault(profileDefault) } label: {
                        Text("Reset to Default").lineLimit(1).padding(.vertical, RowMetrics.textInset) // full-text: fixed label
                            .frame(minHeight: Size.minTarget)
                    }
                        .focused($focus, equals: "resetToDefault")
                        .accessibilityIdentifier("reader.menu.resetToDefault")
                        .disabled(follows(profileDefault))
                }
                // Nothing to set or reset when this series already uses the
                // default: greyed out rather than a tap that does nothing.
                .font(AppFont.ui(.callout))
            }
            #endif
            if profileDefault == settings {
                // Text first, checkmark after it: a symbol's ink starts 3 pt
                // inside its frame, so a leading checkmark (or a Label) sat
                // 3 pt off the line of the captions above.
                HStack(spacing: Space.xs) {
                    Text("Same as your default")
                    Image(panelName: "checkmark").accessibilityHidden(true)
                }
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, MenuMetrics.captionLeading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("reader.menu.isDefault")
            }
        }
    }

    // MARK: Annotations

    #if os(iOS)
    /// Show Annotations, the Layers page and (iPad) Apple Pencil Draws. The
    /// first two belong to the chapter's annotations (`AnnotationBook`);
    /// Apple Pencil Draws is a reader setting, saved per series with the
    /// rest and covered by Set as Default.
    private func annotationsPane(_ annotations: ReaderAnnotations) -> some View {
        let _ = annotations.revision
        return VStack(alignment: .leading, spacing: Platform.isMac ? 0 : Space.s) {
            groupSection(.annotations,
                         changed: ReaderMenuOptions.differs(ReaderMenuOptions.annotationItems(for: settings, pad: Platform.isPad),
                                                            settings: settings, defaults: seriesDefaults)) {
                PanelValueRow(title: "Show Annotations", isOn: annotations.showsAnnotations) {
                    annotations.setShowsAnnotations(!annotations.showsAnnotations)
                }
                .accessibilityIdentifier("reader.menu.showAnnotations")
                PanelValueRow(title: "Layers", value: annotations.layersSummary) { pages.append(.layers) }
                    .accessibilityIdentifier("reader.menu.layers")
                // What fingers do.
                if !Platform.isMac {
                    PanelValueRow(title: "Show Annotation Gestures", value: "") { annotations.showsDemo = true }
                        .accessibilityIdentifier("reader.menu.annotationGestures")
                }
                ForEach(ReaderMenuOptions.annotationItems(for: settings, pad: Platform.isPad)) { item in
                    pickerRow(.setting(item))
                    PanelFootnote("While Annotating draws only when Annotate is on.",
                                  leading: MenuMetrics.footnoteLeading).helpTextSpacing()
                        .accessibilityIdentifier("reader.menu.\(item.rawValue).hint")
                }
            }
        }
        .id(Self.annotationsID)
    }
    #endif

    // MARK: Picture

    private var picture: PictureSettings { settings.picture }

    /// Brightness, contrast, color, sharpening and upscaling, below the
    /// layout settings in the same pane.
    private var picturePane: some View {
        VStack(alignment: .leading, spacing: Platform.isMac ? 0 : Space.s) {
            groupSection(.picture, changed: picture.onThisDevice != seriesDefaults.picture.onThisDevice) {
                if featureAccess.isUnlocked(.picturePresets) {
                    #if targetEnvironment(macCatalyst)
                    presetMenu
                    #else
                    pickerRow(.picturePreset)
                    #endif
                }
                // Brightness isn't here: Apple TV has it with the everyday
                // rows, and on iPhone and iPad a slide up or down on the
                // page sets the screen's brightness (ReaderBrightness.swift).
                ForEach(ReaderMenuOptions.pictureItems(for: settings, brightness: false)) { item in
                    pictureRow(item)
                }
                #if targetEnvironment(macCatalyst)
                pictureButtons
                #else
                if featureAccess.isUnlocked(.picturePresets), !session.isTutorial {
                    pictureActionButton("Save as Preset…", key: "picture.savePreset") { savesPreset = true }
                }
                #if os(iOS)
                CompareButton(session: session)
                    .disabled(picture.onThisDevice.isDefault)
                #endif
                Button {
                    // iPhone and iPad have no Brightness row; the value saved
                    // for Apple TV stays as it is.
                    var reset = PictureSettings.default
                    if !Platform.isTV { reset.brightness = picture.brightness }
                    set(\.picture, reset)
                } label: {
                    Text("Reset Picture").lineLimit(1).padding(.vertical, RowMetrics.textInset) // full-text: fixed label
                }
                    .disabled(picture.onThisDevice.isDefault)
                    .font(AppFont.ui(.callout))
                    .focused($focus, equals: "picture.reset")
                    .accessibilityIdentifier("reader.menu.picture.reset")
                    // A full-width section, so pressing down from any option
                    // above (even the right-most) lands here rather than on
                    // the defaults buttons further down.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tvFocusSection()
                #endif
            }
        }
        #if targetEnvironment(macCatalyst)
        // On one view: the group's rows would each open them.
        .background {
            Color.clear.accessibilityHidden(true)
                .picturePresetNamePrompt(isPresented: $savesPreset, picture: picture)
                .confirmsPresetDeletion($deletesPreset)
        }
        #else
        .picturePresetNamePrompt(isPresented: $savesPreset, picture: picture)
        #endif
    }

    #if targetEnvironment(macCatalyst)
    private var presetMenu: some View {
        let spec = pickerSpec(.picturePreset), own = model.picturePresets.first { $0.id == spec.selected && !$0.isBuiltIn }
        return MacOptionMenu(title: spec.title, choices: spec.choices.map { MenuChoice(id: $0.id, title: $0.title) }, selected: spec.selected, pick: spec.pick,
                             act: own.map { own in ("Delete \u{201C}\(own.name)\u{201D}…", { deletesPreset = own }) })
            .accessibilityIdentifier("reader.menu.\(spec.key)")
    }

    private var pictureButtons: some View {
        let isChanged = !picture.onThisDevice.isDefault
        return VStack(alignment: .leading, spacing: Space.s) {
            CompareButton(session: session).disabled(!isChanged)
            if isChanged {
                HStack(spacing: Space.s) {
                    if featureAccess.isUnlocked(.picturePresets), !session.isTutorial {
                        Button("Save as Preset…") { savesPreset = true }.accessibilityIdentifier("reader.menu.picture.savePreset")
                    }
                    Button("Reset Picture") {
                        // The value saved for Apple TV stays as it is.
                        var reset = PictureSettings.default
                        reset.brightness = picture.brightness
                        set(\.picture, reset)
                    }
                    .accessibilityIdentifier("reader.menu.picture.reset")
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.small)
        .padding(.top, Space.xs)
    }

    /// The last line. Its buttons only when the series has something of its own.
    @ViewBuilder
    private var macDefaults: some View {
        let mine = model.libraryDefaultReaderSettings(for: session.series)
        VStack(alignment: .leading, spacing: Space.s) {
            if let replaced = replacedDefault {
                HStack(spacing: Space.s) {
                    Text("Now the default for every \(defaultScope).").foregroundStyle(.secondary)
                    Button("Undo") {
                        model.readerDefaults = replaced
                        replacedDefault = nil
                    }
                    .accessibilityIdentifier("reader.menu.undoDefault")
                }
            } else if follows(mine) {
                Text("These are your defaults.").foregroundStyle(.secondary).accessibilityIdentifier("reader.menu.isDefault")
            } else {
                HStack(spacing: Space.xs) {
                    Text("For this series.").foregroundStyle(.secondary)
                    Button("Use My Defaults") { resetToDefault(mine) }
                        .accessibilityIdentifier("reader.menu.resetToDefault")
                }
                if mine != settings {
                    Button("Set as Default for Every \(defaultScope == "PDF" ? "PDF" : "Series")") { makeDefault() }
                        .accessibilityIdentifier("reader.menu.makeDefault")
                }
            }
        }
        .font(TextStyle.detail)
        .buttonStyle(MacLinkStyle())
        .padding(.top, Space.l)
    }
    #endif

    /// A text button in the Picture group, styled like Reset Picture.
    private func pictureActionButton(_ title: String, key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).lineLimit(1).padding(.vertical, RowMetrics.textInset) // full-text: fixed label
        }
        .font(AppFont.ui(.callout))
        .focused($focus, equals: key)
        .accessibilityIdentifier("reader.menu.\(key)")
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
    }

    @ViewBuilder
    private func pictureRow(_ item: PictureMenuItem) -> some View {
        #if targetEnvironment(macCatalyst)
        if item == .contrast {
            MacOptionSlider(title: item.title, steps: PictureSettings.contrastSteps.count,
                            index: PictureSettings.nearestIndex(picture.contrast, in: PictureSettings.contrastSteps),
                            label: PictureSettings.contrastLabel(picture.contrast), identifier: "reader.menu.picture.contrast") {
                set(\.picture.contrast, PictureSettings.contrastSteps[$0])
            }
        } else {
            pickerRow(.picture(item))
            if let help = pictureHelp(item) { MacOptionHelp(help) }
        }
        #else
        pictureControl(item)
        #endif
    }

    /// The value it's on, and nothing about the other rows.
    private func pictureHelp(_ item: PictureMenuItem) -> String? {
        switch item {
        case .tint: picture.tint == .warm ? "Soft cream paper." : picture.tint == .sepia ? "Browner, like an old print." : nil
        case .tone: picture.tone == .whitenPaper ? "Clears yellowed or gray paper."
            : picture.tone == .restoreFaded ? "Clears the paper and darkens faded ink." : nil
        case .denoise: picture.denoise == .off ? nil : PictureFootnotes.denoise
        case .upscaling: picture.upscaling == .lanczos ? "Enlarges low-resolution scans with crisper line art." : nil
        default: nil
        }
    }

    @ViewBuilder
    private func pictureControl(_ item: PictureMenuItem) -> some View {
        switch item {
        case .contrast:
            #if os(tvOS)
            pickerRow(.picture(item))
            #else
            stepperSection(item.title) {
                pictureStepper(item, value: picture.contrast, steps: PictureSettings.contrastSteps,
                               label: PictureSettings.contrastLabel(picture.contrast),
                               less: ("minus", "Less Contrast"), more: ("plus", "More Contrast")) {
                    set(\.picture.contrast, $0)
                }
            }
            #endif
        case .brightness, .color, .tone, .sharpen:
            pickerRow(.picture(item))
        case .tint:
            pickerRow(.picture(item))
            #if os(iOS)
            // The system pop-up menu has no room for the footnote.
            PanelFootnote(PictureFootnotes.tint, leading: MenuMetrics.footnoteLeading).helpTextSpacing()
            #endif
        case .denoise:
            pickerRow(.picture(item))
            #if os(iOS)
            // The system pop-up menu has no room for the choice panel's
            // footnotes, so iPhone and iPad explain both clean-up rows here.
            PanelFootnote(PictureFootnotes.cleanUp, leading: MenuMetrics.footnoteLeading).helpTextSpacing()
            #endif
        case .upscaling:
            #if os(tvOS)
            pickerRow(.picture(item)).accessibilityHint(PictureFootnotes.upscaling)
            #else
            pickerRow(.picture(item))
            PanelFootnote(PictureFootnotes.upscaling, leading: MenuMetrics.footnoteLeading).helpTextSpacing()
            #endif
        }
    }

    #if os(iOS)
    private func pictureStepper(_ item: PictureMenuItem, value: Double, steps: [Double], label: String,
                                less: (String, String), more: (String, String),
                                set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: MenuMetrics.stepperSpacing) {
            Button {
                set(PictureSettings.stepped(value, in: steps, by: -1))
            } label: {
                Image(panelName: less.0).frame(width: MenuMetrics.stepperButton, alignment: MenuMetrics.lessGlyph).lineHeightLabel()
            }
            .disabled(!PictureSettings.canStep(value, in: steps, by: -1))
            .focused($focus, equals: "picture.\(item.rawValue).decrease")
            .accessibilityLabel(less.1)
            .accessibilityIdentifier("reader.menu.picture.\(item.rawValue).decrease")

            Text(label)
                .font(AppFont.numbers(.callout))
                .frame(minWidth: MenuMetrics.stepperValue)
                .accessibilityIdentifier("reader.menu.picture.\(item.rawValue).value")

            Button {
                set(PictureSettings.stepped(value, in: steps, by: 1))
            } label: {
                Image(panelName: more.0).frame(width: MenuMetrics.stepperButton, alignment: MenuMetrics.moreGlyph).lineHeightLabel()
            }
            .disabled(!PictureSettings.canStep(value, in: steps, by: 1))
            .focused($focus, equals: "picture.\(item.rawValue).increase")
            .accessibilityLabel(more.1)
            .accessibilityIdentifier("reader.menu.picture.\(item.rawValue).increase")
        }
    }
    #endif

    private func set<V>(_ keyPath: WritableKeyPath<ReaderSettings, V>, _ value: V) {
        session.updateSettings(settings.with(keyPath, value).normalizedPairing)
    }
}

/// The series' chapters, with the open one marked and in view. Picking one
/// opens it and closes the menu. Lives inside the menu's ScrollView, below
/// the header and tabs; `proxy` is that scroll view's reader.
private struct ChapterListPane: View {
    let session: ReaderSession
    var focus: FocusState<String?>.Binding
    let proxy: ScrollViewProxy
    /// A heading over the list (when the PDF's own chapters come first).
    var title: String? = nil
    /// Scroll to and focus the open chapter when the pane appears.
    var focusesCurrent = true

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            if let title { PaneHeading(title: title) }
            ForEach(session.chapters) { chapter in
                row(chapter).id(chapter.id)
            }
        }
        .padding(.top, ReaderMenu.MenuMetrics.paneTop)
        .onAppear {
            guard focusesCurrent else { return }
            let current = session.chapter.id
            proxy.scrollTo(current, anchor: .center)
            DispatchQueue.main.async { focus.wrappedValue = "chapter.\(current)" }
        }
    }

    private func row(_ chapter: Chapter) -> some View {
        let isCurrent = chapter.id == session.chapter.id
        return Button {
            session.isMenuPresented = false
            guard !isCurrent else { return }
            Task { await session.load(chapter: chapter) }
        } label: {
            HStack(spacing: 20) {
                Text(chapter.title)
                    .fullTextOnFocus(1)
                    .foregroundStyle(chapter.isRead && !isCurrent ? .secondary : .primary)
                Spacer(minLength: 20)
                if isCurrent {
                    Text("Reading").foregroundStyle(.secondary)
                } else if chapter.isRead {
                    Image(panelName: "checkmark").foregroundStyle(.secondary)
                }
            }
            .font(AppFont.ui(.callout))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focused(focus, equals: "chapter.\(chapter.id)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("reader.menu.chapter.\(chapter.id)")
        .fullTextMenu(chapter.title)
    }
}

/// A small heading inside the Chapters tab.
private struct PaneHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(AppFont.ui(.callout, weight: .semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A PDF's outline (its own chapters). Picking one opens its first page
/// and closes the options; the chapter you're in is marked and focused.
private struct OutlineListPane: View {
    let session: ReaderSession
    var focus: FocusState<String?>.Binding
    let proxy: ScrollViewProxy

    var body: some View {
        let stops = session.outlineStops
        let current = session.currentOutlineStop?.index ?? stops.first?.index
        LazyVStack(alignment: .leading, spacing: 16) {
            PaneHeading(title: "In This Book")
            ForEach(stops, id: \.index) { stop in
                Button {
                    session.jump(toPage: stop.page)
                } label: {
                    HStack(spacing: 20) {
                        Text(stop.title).fullTextOnFocus(1)
                        Spacer(minLength: 20)
                        if stop.index == current {
                            Text("Reading").foregroundStyle(.secondary)
                        } else {
                            Text("\(stop.page + 1)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, CGFloat(min(stop.level, 4)) * platformValue(tv: 36, touch: 16))
                    .font(AppFont.ui(.callout))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id("outline.\(stop.index)")
                .focused(focus, equals: "outline.\(stop.index)")
                .accessibilityAddTraits(stop.index == current ? .isSelected : [])
                .accessibilityIdentifier("reader.menu.outline.\(stop.index)")
                .fullTextMenu(stop.title)
            }
        }
        .padding(.top, ReaderMenu.MenuMetrics.paneTop)
        .onAppear {
            guard let current else { return }
            // The first chapter is already in view: centring it would scroll
            // the menu's title row away in a short landscape popover.
            if current != stops.first?.index {
                proxy.scrollTo("outline.\(current)", anchor: .center)
            }
            DispatchQueue.main.async { focus.wrappedValue = "outline.\(current)" }
        }
    }
}

/// This series' bookmarks. Picking one turns to its page (opening its
/// chapter if needed) and closes the menu; on iPhone and iPad the note button
/// beside it adds or edits its note (Apple TV shows notes read-only, whole
/// on the focused row), and the search box filters by note, chapter and page.
/// Lives inside the menu's ScrollView, below the header and tabs.
private struct BookmarkListPane: View {
    let session: ReaderSession
    var focus: FocusState<String?>.Binding
    @State private var query = ""
    @State private var noteTarget: BookmarkNoteTarget?

    var body: some View {
        let all = session.seriesBookmarks
        let bookmarks = all.filter { $0.matches(query) }
        LazyVStack(alignment: .leading, spacing: 16) {
            if !all.isEmpty {
                BookmarkSearchField(query: $query, identifier: "reader.menu.bookmarks.search")
                if bookmarks.isEmpty {
                    Text("No bookmarks match \u{201C}\(query)\u{201D}.")
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("reader.menu.bookmarks.noMatch")
                }
            }
            if all.isEmpty {
                Text(Platform.isTV ? "No bookmarks in this series yet. Choose Bookmark This Page, or in the page reader press up on the remote."
                                   : DeviceName.words("No bookmarks in this series yet. Choose Bookmark This Page, or tap the bookmark at the top of the reader."))
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reader.menu.bookmarks.empty")
            }
            ForEach(bookmarks) { bookmark in
                HStack(spacing: platformValue(tv: Space.s, touch: Space.xs)) {
                    row(bookmark)
                    if BookmarkNotes.canEdit { noteButton(bookmark) }
                }
            }
        }
        .padding(.top, ReaderMenu.MenuMetrics.paneTop)
        .bookmarkNoteEditor(item: $noteTarget)
        .onChange(of: noteTarget?.id) { _, id in session.isEditingNote = id != nil }
    }

    private func noteButton(_ bookmark: Bookmark) -> some View {
        Button {
            noteTarget = BookmarkNoteTarget(bookmark: bookmark)
        } label: {
            Image(panelName: bookmark.note.isEmpty ? "square.and.pencil" : "note.text")
                .font(AppFont.ui(.callout))
                .frame(minWidth: Size.minTarget, minHeight: Size.minTarget)
        }
        #if os(iOS)
        .buttonStyle(.borderless)
        #endif
        .focused(focus, equals: "bookmarkNote.\(bookmark.id)")
        .accessibilityLabel(bookmark.note.isEmpty ? "Add Note" : "Edit Note")
        .accessibilityIdentifier("reader.menu.bookmarkNote.\(bookmark.chapterID).\(bookmark.page)")
    }

    private func row(_ bookmark: Bookmark) -> some View {
        let available = session.chapters.contains { $0.id == bookmark.chapterID }
        return Button {
            session.open(bookmark)
        } label: {
            HStack(spacing: 20) {
                Image(panelName: "bookmark.fill").foregroundStyle(.red)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle).fullTextOnFocus(1)
                    BookmarkNoteLine(note: bookmark.note)
                }
                Spacer(minLength: 20)
                Text(bookmark.pageLabel).foregroundStyle(.secondary)
            }
            .font(AppFont.ui(.callout))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!available)
        .focused(focus, equals: "bookmark.\(bookmark.id)")
        .accessibilityIdentifier("reader.menu.bookmark.\(bookmark.chapterID).\(bookmark.page)")
        .contextMenu {
            FullTextSection(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle)
            if BookmarkNotes.canEdit {
                Button(bookmark.note.isEmpty ? "Add Note" : "Edit Note") {
                    noteTarget = BookmarkNoteTarget(bookmark: bookmark)
                }
            }
            Button("Remove Bookmark", role: .destructive) { session.model.removeBookmark(bookmark, undoable: true) }
        }
    }
}


/// "Controls" at the bottom of the settings tab, as the same plain-text
/// legend as Settings > Remote and Controller (`ControlsLegend`), so it
/// always matches the readers. Apple TV: every Siri Remote control for the
/// reader on screen, plus the game controller's when one is connected.
/// iPhone and iPad (touch is on screen): inside the Controls group, the game
/// controller's buttons and the keyboard and page turner keys, each only
/// while one is connected. The legend is cut into focus stops with no action,
/// only so the drawer can scroll down through it.
struct ReaderControlsLegend: View {
    let mode: ReadingMode

    /// Rows per focus stop. The legend is taller than the screen, and the
    /// drawer scrolls by focus, so it is cut into stops short enough to be
    /// on screen whole (six two-line rows are about 770 pt).
    static let rowsPerStop = 6

    /// `-connectedInputs gamepad,keyboard` (or `none`) stands in for real
    /// ones: the Simulator reports a controller of its own.
    private static func isConnected(_ input: String, _ real: Bool) -> Bool {
        UserDefaults.standard.string(forKey: "connectedInputs")?.contains(input) ?? real
    }
    private static var hasGamepad: Bool { isConnected("gamepad", GameControllerHub.shared.hasExtendedGamepad) }
    #if os(iOS)
    private static var hasKeyboard: Bool { isConnected("keyboard", GCKeyboard.coalesced != nil) }
    static var hasSomethingToShow: Bool { hasGamepad || hasKeyboard }
    #endif

    var body: some View {
        // The heading sits on the drawer's leading edge like "Picture";
        // the legend's highlight is a platter the width of a row, with its
        // text on the rows' text line.
        VStack(alignment: .leading, spacing: Space.xs) {
            #if os(tvOS)
            Text("Controls")
                .font(AppFont.ui(.headline))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("reader.menu.controls")
            #endif
            // No spacing: each stop pads itself by half a row gap, so the
            // rows keep one even rhythm across stops.
            VStack(alignment: .leading, spacing: 0) {
                if Platform.isTV {
                    stops(title: "Siri Remote", entries: ReaderControls.remote(for: mode), id: "reader.remote")
                }
                if Self.hasGamepad {
                    stops(title: "Game Controller", entries: ReaderControls.gamepad, id: "reader.gamepad")
                }
                #if os(iOS)
                if Self.hasKeyboard {
                    stops(title: "Keyboard and Page Turner", entries: ReaderControls.keyboard(for: mode),
                          id: "reader.keyboard")
                }
                #endif
            }
        }
        .focusEffectDisabled()
    }

    @ViewBuilder
    private func stops(title: String, entries: [ReaderControls.Entry], id: String) -> some View {
        let chunks = stride(from: 0, to: entries.count, by: Self.rowsPerStop).map {
            Array(entries[$0..<min($0 + Self.rowsPerStop, entries.count)])
        }
        ForEach(Array(chunks.enumerated()), id: \.offset) { index, chunk in
            ReaderControlsLegendStop(title: index == 0 ? title : nil, entries: chunk, id: id)
        }
    }
}

/// One focus stop of the legend: a run of rows, the first with its
/// section's name over it.
private struct ReaderControlsLegendStop: View {
    let title: String?
    let entries: [ReaderControls.Entry]
    let id: String
    @FocusState private var focused: Bool

    var body: some View {
        // A section's name sits nearer its own rows (one row gap) than the
        // rows above it (a row gap and a half).
        VStack(alignment: .leading, spacing: Space.s) {
            if let title {
                Text(title)
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            ControlsLegend(entries: entries, id: id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // On iPhone and iPad the group's rail already puts it on the text line.
        .padding(.horizontal, Platform.isTV ? RowMetrics.textLeading : 0)
        .padding(.top, title == nil ? Space.s / 2 : Space.s)
        .padding(.bottom, Space.s / 2)
        .background(focused ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: Radius.card))
        .tvFocusable()
        .focused($focused)
    }
}

#if os(iOS)
/// Pages the reader options push on iPhone and iPad.
enum ReaderMenuPage: Hashable {
    /// The chapter's annotation layers (`ReaderLayersPage`).
    case layers
    /// Tap Zones for this series (`TapZonesPage`).
    case tapZones
}
#endif

/// Which groups of the reader options are open (`ReaderMenuGroup`). Kept
/// on this device, so a group someone uses stays open for them.
enum ReaderMenuGroups {
    static let key = "readerMenu.openGroups"

    /// UI tests start with every group open, so a test reaches any row
    /// without opening its group first; `-readerMenuGroups` starts them
    /// closed, as on a new install. Tests never read or write the saved
    /// value.
    static var initial: Set<String> {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTesting") {
            return arguments.contains("-readerMenuGroups") ? [] : Set(ReaderMenuGroup.allCases.map(\.rawValue))
        }
        let saved = UserDefaults.standard.string(forKey: key) ?? ""
        return Set(saved.split(separator: ",").map(String.init))
    }

    static func save(_ open: Set<String>) {
        guard !ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        UserDefaults.standard.set(open.sorted().joined(separator: ","), forKey: key)
    }

    /// The title rows keep the identifiers the group titles had.
    static func identifier(_ group: ReaderMenuGroup) -> String {
        switch group {
        case .display, .touch: return "reader.menu.section.\(group.rawValue)"
        case .annotations: return "reader.menu.annotations"
        case .picture: return "reader.menu.picture"
        case .readAloud: return "reader.menu.readAloud"
        case .controls: return "reader.menu.controls"
        }
    }
}

extension ReaderMenuGroup {
    /// The Panel icon on the group's title row.
    var icon: String {
        switch self {
        case .display: return "square.grid.2x2"      // panel.pages
        // "Zoom" on Apple TV, "Taps and Zoom" on touch screens.
        case .touch: return Platform.isTV ? "plus.magnifyingglass" : "hand.tap" // panel.zoom, panel.tap
        case .annotations: return "pencil"           // panel.pencil
        case .picture: return "photo.on.rectangle"   // panel.image
        case .readAloud: return "speaker.wave.2"     // panel.speaker
        case .controls: return "gamecontroller"      // hardware keeps Apple's glyph
        }
    }
}

extension ReaderSettings {
    /// Where a tap turns the page. On the Mac nowhere, unless Settings > Reader
    /// > Click to Turn Manga Pages is on.
    var activeTapZones: TapZones { Self.tapsTurn ? tapZones : .disabled }

    static var tapsTurn: Bool {
        #if targetEnvironment(macCatalyst)
        UserDefaults.standard.bool(forKey: MacReadingWindowModel.clickTurnsKey)
        #else
        true
        #endif
    }

    /// Double Tap to Zoom's choices. Where no tap turns it works anywhere on the
    /// page, so it's only on or off.
    func doubleTapChoices(tapsTurn: Bool = Self.tapsTurn) -> [DoubleTapZoom] {
        tapsTurn ? DoubleTapZoom.allCases : [.off, doubleTapZoom == .everywhere ? .everywhere : .center]
    }
}

extension DoubleTapZoom {
    func title(tapsTurn: Bool = ReaderSettings.tapsTurn) -> String { tapsTurn || self == .off ? title : "On" }
}

extension ReaderMenuItem {
    /// What a row does, where its name doesn't say it: under the row on
    /// iPhone and iPad, in the strip at the bottom on Apple TV
    /// (`helpStrip`), and under the page's title in Apple TV's Default
    /// Reader Settings.
    func help(in settings: ReaderSettings) -> String? {
        switch self {
        case .doubleTapZoom:
            return ReaderSettings.tapsTurn ? settings.doubleTapZoom.detail : nil
        case .fourKoma:
            return Platform.isTV ? "Zooms in on this series' 4-koma pages, two panels at a time."
                : "4-koma pages in this series"
        case .firstPageAlone:
            return "If the two halves of a spread land on different screens, switch this."
        case .keepZoom:
            return "Stays zoomed in when the page turns, starting the next page at its first corner."
        case .naturalScrolling:
            return settings.naturalScrolling
                ? "A swipe on a zoomed page drags the page with your finger, like a phone."
                : "A swipe on a zoomed page moves the view the way your finger goes."
        case .splitWidePages:
            return "Shows a scanned two-page spread one half at a time, in reading order."
        case .directionCue:
            return "Shows which way the book reads for a moment when it opens."
        case .progressStrip:
            return "A thin line at the bottom shows how far you are in the chapter while the controls are hidden."
        case .dimInDarkMode:
            return "Pages are a little darker while the app is dark."
        case .lookUp:
            return Platform.isMac ? "Right-click Japanese or Korean text on a page, or point at it and press ⌃⌘D."
                : "Hold Japanese or Korean text on a page to look up its words."
        case .autoScroll:
            let webtoon = settings.mode == .webtoon
            if Platform.isTV {
                return webtoon
                    ? "Play/Pause starts and stops it. While it runs, swipe up or down to change speed."
                    : "Play/Pause starts and stops it. It stops at the end of the chapter."
            }
            if webtoon, Platform.isMac {
                return "Start it with ▶ in the reader controls. While it runs, press ↑ or ↓"
                    + (ReaderSettings.tapsTurn ? ", or click the sides," : "") + " to change speed."
            }
            return webtoon
                ? "Start it with ▶ in the reader controls. While it runs, tap the sides to change speed."
                : "Start it with ▶ in the reader controls. It stops at the end of the chapter."
        default:
            return nil
        }
    }
}
