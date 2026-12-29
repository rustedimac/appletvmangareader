import SwiftUI
import MangaCore

/// The tvOS Settings layout: the page's symbol and title in a fixed column on
/// the leading side, and the form in a column of at most `Size.formColumn` on
/// the trailing side, so rows aren't stretched across the whole TV. See
/// docs/DESIGN_GUIDE.md §7.
///
/// The title lives in the hero column instead of `.navigationTitle`: a
/// navigation title above a scrolling form stays put on tvOS and ends up on
/// top of the rows, and it's centered on the screen rather than on the form.
///
/// ```swift
/// Form { … }
///     .settingsPage("Library Defaults", systemImage: "square.grid.3x3")
/// ```
struct SettingsPage<Hero: View, Content: View>: View {
    #if os(iOS)
    /// This page is a tab's root (`tabRootTitle()`), not a pushed page.
    @Environment(\.isTabRoot) private var isTabRoot
    #endif
    private let title: String
    private let hero: Hero
    private let content: Content
    @State private var navigator = SettingsNavigator()

    init(_ title: String, @ViewBuilder hero: () -> Hero, @ViewBuilder content: () -> Content) {
        self.title = title
        self.hero = hero()
        self.content = content()
    }

    var body: some View {
        #if os(tvOS)
        tvBody
        #else
        // iOS: a plain inset-grouped form. A pushed page has its name as
        // the small title in the bar beside Back (John 2026-12-08). A tab
        // root has no title of its own (`SettingsTitleMode`). No hero column.
        content
            // Pages pushed from this one are never tab roots.
            .environment(\.isTabRoot, false)
            .formStyle(.grouped)
            .formRowTrailingLine()
            #if targetEnvironment(macCatalyst)
            // Every row's name on one line: some had icons, some none.
            .labelStyle(.titleOnly)
            .listSectionSpacing(MacWindowMetrics.settingsGroups)
            .modifier(MacSettingsScroll())
            // On every page: a list resets it for the pages its rows open.
            .environment(\.defaultMinListRowHeight, MacWindowMetrics.settingsRow)
            #endif
            .modifier(LargeTextRowLabels())
            .iPadReadingFormColumn()
            // Before the title mode: an identifier set after it also
            // renamed the tab root's VoiceOver heading overlay.
            .accessibilityIdentifier("settingsPage.form")
            .navigationTitle(title)
            .modifier(SettingsTitleMode(title: title, isTabRoot: isTabRoot))
            // iPad: the title sits on the reading column's edge. The Mac's
            // Settings has no column.
            .environment(\.titleOnReadingColumn, !Platform.isMac)
            .settingsNavigation(navigator)
        #endif
    }

    #if os(tvOS)
    private var tvBody: some View {
        HStack(alignment: .center, spacing: Space.xxl) {
            VStack(spacing: Space.l) {
                // Bottom-aligned so the gap to the title is the same whatever
                // the symbol's shape.
                hero
                    .frame(width: Size.heroColumn, height: Size.heroSymbol * 0.75, alignment: .bottom)
                    .accessibilityHidden(true)
                VStack(spacing: Space.s) {
                    Text(title)
                        .font(AppFont.ui(.title3, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .fullTextWraps(3)
                        .fullTextMenu(title)
                        // "ato。Reader" is read as "Ato Reader".
                        .accessibilityLabel(AppName.spoken(title))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("settingsPage.title")
                }
            }
            .frame(width: Size.heroColumn)
            // Hangs below the title, so the title never moves with it.
            .overlay(alignment: .bottom) {
                SettingsHelpText(navigator: navigator)
                    .alignmentGuide(.bottom) { $0[.top] - Space.l }
            }
            .frame(maxHeight: .infinity)

            content
                .readableRows()
                .labelStyle(.settingsRow)
                // A focused row grows about 10 %; the list would clip it at
                // its own edges. The mask below does the clipping instead.
                .scrollClipDisabled() // pinned-header-ok: nothing sits above the form (title is in the side column) and the mask below fades rows at the top
                .frame(maxWidth: Size.formColumn, maxHeight: .infinity)
                // Rows scrolled up fade out at the top of the form instead
                // of sliding under the tab bar. The mask reaches past the
                // sides and bottom so focused rows are never cut off.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: Space.l)
                        Rectangle()
                    }
                    .padding(.horizontal, -Space.xl)
                    .padding(.bottom, -Space.xxl)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("settingsPage.form")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .settingsNavigation(navigator)
    }
    #endif
}

#if os(tvOS)
/// What the focused row of a `SettingsForm` does, under the page's title.
/// Its own view, so only this text redraws as focus moves.
private struct SettingsHelpText: View {
    let navigator: SettingsNavigator

    var body: some View {
        if let help = navigator.help {
            VStack(spacing: Space.xs) {
                Text(help.title)
                    .font(AppFont.ui(.body, weight: .semibold))
                Text(help.text)
                    .font(TextStyle.detail)
                    .foregroundStyle(SettingsCardColor.detail)
                    .accessibilityIdentifier("settingsPage.help")
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif

/// A settings page's sections. A plain `Form` on iPhone and iPad. On Apple
/// TV each section is a `SettingsCard`: give its header an icon
/// (`SettingsHeader(_:systemImage:)`) and put help on the rows
/// (`settingsHelp`), because section footers aren't shown there. See
/// docs/DESIGN_GUIDE.md, "Section cards on Apple TV".
struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(tvOS)
        ScrollView {
            VStack(spacing: Space.l) {
                Group(sections: content) { sections in
                    ForEach(sections) { section in
                        if section.header.isEmpty {
                            SettingsCard(leading: SettingsCardMetrics.titleLeading) { section.content }
                        } else {
                            SettingsCard { section.content } header: { section.header }
                        }
                    }
                }
            }
            .padding(.vertical, 40)
        }
        // Here and not only on the card: a section's rows take their styles
        // from where the sections are read.
        .buttonStyle(SettingsCardRowStyle(leading: SettingsCardMetrics.titleLeading))
        .toggleStyle(SettingsCardToggleStyle())
        .labelStyle(SettingsCardLabelStyle())
        .settingsRowsOutsideForm()
        #else
        Form { content }
        #endif
    }
}

/// A settings row's name and what it does.
struct SettingsHelp: Equatable {
    let title: String
    let text: String
}

private struct SettingsHelpKey: EnvironmentKey {
    static let defaultValue: SettingsHelp? = nil
}

extension EnvironmentValues {
    var settingsHelp: SettingsHelp? {
        get { self[SettingsHelpKey.self] }
        set { self[SettingsHelpKey.self] = newValue }
    }
}

extension View {
    /// Apple TV: help for this row of a `SettingsForm`, shown under the
    /// page's title while the row has focus. iPhone and iPad show the
    /// section's footer instead.
    @ViewBuilder
    func settingsHelp(_ title: String, _ text: String?) -> some View {
        #if os(tvOS)
        environment(\.settingsHelp, text.map { SettingsHelp(title: title, text: $0) })
            .accessibilityHint(text ?? "")
        #else
        self
        #endif
    }

    /// The chevron of a `NavigationLink`'s label in a `SettingsForm`. A
    /// `Form` draws its own.
    @ViewBuilder
    func settingsLinkChevron() -> some View {
        #if os(tvOS)
        HStack(spacing: Space.s) {
            frame(maxWidth: .infinity, alignment: .leading)
            SettingsChevron()
        }
        #else
        self
        #endif
    }
}

extension View {
    /// Names a row of Settings. The Mac's search finds it by that name
    /// (`MacSettingsEntry`), scrolls to it and lights it up.
    @ViewBuilder func settingsRow(_ identifier: String) -> some View {
        #if targetEnvironment(macCatalyst)
        accessibilityIdentifier(identifier).modifier(MacSettingsRow(row: identifier))
        #else
        accessibilityIdentifier(identifier)
        #endif
    }
}

/// A settings row that opens a page. The Mac draws its arrow: the system's is
/// white there in Dark. Elsewhere it's a plain `NavigationLink`.
/// `isAction`: it does something ("Add Server…"), so no arrow there.
struct SettingsLink<Page: View, Row: View>: View {
    var isAction = false
    @ViewBuilder let destination: () -> Page
    @ViewBuilder let label: () -> Row

    var body: some View {
        #if targetEnvironment(macCatalyst)
        NavigationLink(destination: destination) { if isAction { label() } else { label().macLinkArrow() } }
            .navigationLinkIndicatorVisibility(.hidden)
        #else
        NavigationLink(destination: destination, label: label)
        #endif
    }
}

#if targetEnvironment(macCatalyst)
extension View {
    func macLinkArrow() -> some View {
        HStack(spacing: Space.s) {
            frame(maxWidth: .infinity, alignment: .leading)
            SettingsChevron(inButton: true)
        }
    }
}
#endif

extension SettingsPage where Hero == SettingsHeroSymbol {
    init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.init(title, hero: { SettingsHeroSymbol(systemImage: systemImage) }, content: content)
    }
}

/// The default hero: a large secondary SF Symbol.
struct SettingsHeroSymbol: View {
    let systemImage: String

    var body: some View {
        // Same height for every symbol (wide ones get wider, not shorter),
        // so the gap to the title matches on every page.
        Image(panelName: systemImage)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: Size.heroSymbol * 1.4, maxHeight: Size.heroSymbol * 0.75)
            .foregroundStyle(.secondary)
    }
}

extension View {
    /// Puts this form in a `SettingsPage` with a large symbol and the title
    /// beside it. A modifier rather than a wrapper so screens don't need
    /// re-indenting. Use it instead of `.navigationTitle`.
    func settingsPage(_ title: String, systemImage: String) -> some View {
        SettingsPage(title, systemImage: systemImage) { self }
    }

    /// Same, with a custom hero such as a profile avatar.
    func settingsPage<Hero: View>(_ title: String, @ViewBuilder hero: () -> Hero) -> some View {
        SettingsPage(title, hero: hero) { self }
    }
}

#if os(iOS)
/// At the accessibility text sizes rows show no icon: it left the name's
/// first line too short for one word ("Customi" / "ze Home").
private struct LargeTextRowLabels: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        if textSize.stacksRows {
            content.labelStyle(.titleOnly)
        } else {
            content
        }
    }
}
#endif

/// Settings rows: the icon in a fixed `Size.avatarRow` column with `Space.m`
/// before the title, so icons never touch their labels and every row's text
/// starts at the same x as rows that show an avatar.
struct SettingsRowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.m) {
            configuration.icon
                .tvLargestText(.accessibility1)
                #if targetEnvironment(macCatalyst)
                .foregroundStyle(.tint)
                #endif
                .frame(width: Size.avatarRow)
            configuration.title
        }
    }
}

extension LabelStyle where Self == SettingsRowLabelStyle {
    static var settingsRow: SettingsRowLabelStyle { SettingsRowLabelStyle() }
}

/// A section header in a settings form. The same size, case and spacing on
/// every page, whether the screen is a `Form` or a `List`: `Space.m` above
/// it, so sections are clearly apart, and `Space.s` below, so the header
/// sits with its own rows.
///
/// `systemImage`: the section is a card's (`SettingsForm`), and on Apple TV
/// its header is the card's band: the icon, then the title at the rows' size.
struct SettingsHeader: View {
    let title: String
    let systemImage: String?

    init(_ title: String, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        #if os(iOS)
        // iPhone and iPad: Apple's own group header, as the Look update's
        // frames draw it: 13 pt capitals in the secondary label colour.
        // The colour is concrete: `.secondary` inside a section header is
        // dimmed twice and came out paler than the footers.
        Text(title)
            .font(TextStyle.fineDetail)
            .textCase(.uppercase)
            .tracking(0.26)
            .foregroundStyle(Color(uiColor: .supportingLabel))
            .fullTextWraps(1)
            .fullTextMenu(title)
            .accessibilityAddTraits(.isHeader)
        #else
        if let systemImage {
            Label(title, panelImage: systemImage)
                .labelStyle(SettingsCardLabelStyle())
                .font(AppFont.ui(.body, weight: .semibold))
                .lineLimit(1) // full-text: fixed label
                .padding(.leading, SettingsCardMetrics.titleLeading)
                .frame(maxWidth: .infinity, minHeight: SettingsCardMetrics.rowHeight, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
        } else {
            formHeader
        }
        #endif
    }

    #if os(tvOS)
    private var formHeader: some View {
        Text(title)
            .font(AppFont.ui(.callout, weight: .semibold))
            // A concrete color: Form headers otherwise get the system's dim
            // header style, which is hard to read across a room.
            .foregroundColor(Color(uiColor: .label).opacity(0.8))
            .textCase(nil)
            .fullTextWraps(1)
            .fullTextMenu(title)
            .padding(.top, Space.m)
            .padding(.bottom, Space.s)
            .accessibilityAddTraits(.isHeader)
    }
    #endif
}

/// A section footer in a settings form. On Apple TV it's body size
/// (`TextStyle.detail`, 29 pt): the system footer style is caption size,
/// too small to read from the couch (John, 2026-11-30). The color stays the
/// system's footer color, so `.foregroundStyle(.red)` still works for an
/// error.
struct SettingsFooter: View {
    private let text: Text
    /// Set when the footer names the app, so "ato。Reader" is read as
    /// "Ato Reader". Pass such text as a `String` (`"…" as String`): a
    /// localized key can't be read back.
    private var spokenLabel: String?

    init(_ key: LocalizedStringKey) {
        text = Text(key)
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ string: S) {
        text = Text(string)
        let plain = String(string)
        if plain.contains(AppName.mark) { spokenLabel = AppName.spoken(plain) }
    }

    /// 29 pt on Apple TV (`TextStyle.detail`; the system footer is caption
    /// size there). iPhone and iPad: 13 pt (`TextStyle.fineDetail`), the
    /// size the Look update's signed-off frames give footers (2026-12-07;
    /// before, subheadline, after "footnote read too small", 2026-12-01).
    var body: some View {
        if let spokenLabel {
            text.font(Self.font).accessibilityLabel(spokenLabel)
        } else {
            text.font(Self.font)
        }
    }

    private static var font: Font {
        #if os(iOS)
        // The Look update's group footer: 13 pt, under the card.
        TextStyle.fineDetail
        #else
        TextStyle.detail
        #endif
    }
}

extension Section where Parent == SettingsHeader, Footer == EmptyView, Content: View {
    /// `Section(settingsHeader: "Reading") { … }`
    init(settingsHeader title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { SettingsHeader(title) })
    }
}

#if os(iOS)
/// The header of a section whose rows belong to a piece of information: a
/// credit with its licence page and links, a dictionary source with its
/// links. The words stay plain text on the page, like `settingsInfoText()`,
/// and the section's rows are one rounded card right under them.
///
/// A cleared text row with real rows after it in the same section doesn't
/// do this on iPhone and iPad: the grouped form rounds only a section's
/// first and last rows, so the rows after the text came out as square
/// strips, a divider under each (Acknowledgements, John 2026-12-14).
///
/// `title` is the `SettingsHeader` above the words, when the section starts
/// a group or has a name of its own. Plain `Text` in `info` is body size in
/// the label color; set supporting lines in `TextStyle.detail` and
/// `Color(uiColor: .supportingLabel)` (a header dims `.secondary` further).
struct SettingsInfoHeader<Info: View>: View {
    private let title: String?
    private let info: Info

    init(_ title: String? = nil, @ViewBuilder info: () -> Info) {
        self.title = title
        self.info = info()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                SettingsHeader(title)
            }
            info
                .font(AppFont.ui(.body))
                // Concrete, like `SettingsHeader`: a form header is dim
                // otherwise.
                .foregroundStyle(Color(uiColor: .label))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                // The same gap to the rows as under a `SettingsHeader`.
                .padding(.bottom, Space.s)
        }
        .textCase(nil)
    }
}
#endif

extension View {
    /// A text field row in a settings form. The row's own platter is
    /// removed so the field's capsule is the only outline, filling the row
    /// with its text lined up with the section header.
    ///
    /// The font matches Apple's own tvOS text fields (Settings sign-in:
    /// 38 pt regular, the headline size). Measured on the simulator at 4K:
    /// with it, placeholder, typed text and password dots match Settings in
    /// every state; `.body` drew them about 0.76x Apple's size, and no font
    /// let typed text grow 1.7x past its own placeholder.
    ///
    /// iOS keeps the normal row (platter and insets): there a cleared,
    /// zero-inset field sat on the page background at the screen edge while
    /// headers, separators and footers kept the form inset (John,
    /// 2026-11-28, Add Server).
    @ViewBuilder
    func settingsTextFieldRow() -> some View {
        #if os(tvOS)
        font(SettingsFieldFont.text)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        #else
        font(SettingsFieldFont.text)
        #endif
    }

    /// A segmented picker row in a settings form. Like
    /// `settingsTextFieldRow()`, it removes the row platter: otherwise tvOS
    /// draws the row's rounded platter behind the picker's own track, a third
    /// layer whose corners don't match the track or the selected segment.
    /// The track then spans the row, lined up with the text fields below.
    /// iOS keeps the normal row, so the track sits inside the form inset
    /// like every other row.
    /// On iOS the track's own height (plus the form's row padding) made
    /// segmented rows 61 pt beside 52 pt rows; the row's vertical inset is
    /// trimmed so the row is as tall as every other form row
    /// (`FormRowMetrics.segmentedTrim`).
    ///
    /// `ownSection`: the picker is its section's only row (Add Server's
    /// Server Type). iOS then drops the platter too, like tvOS: a white
    /// card behind the track was a layer under a layer (John, 2026-12-01,
    /// iPad). The track spans the card width, so its edges line up with
    /// the cards below. A picker sharing a card with other rows keeps the
    /// platter, or the card would lose a row.
    @ViewBuilder
    func settingsSegmentedRow(ownSection: Bool = false) -> some View {
        #if os(tvOS)
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        #else
        if ownSection {
            listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
        } else {
            padding(.vertical, -FormRowMetrics.segmentedTrim)
        }
        #endif
    }

    /// Text that only informs (what a source is, how much is in it) in a
    /// settings form: no row platter and no focus, so it reads as text on
    /// the page and not as a button. The default row insets stay, so it
    /// lines up with the section header and the row text around it
    /// (DESIGN_GUIDE "Information isn't focusable").
    func settingsInfoText() -> some View {
        fixedSize(horizontal: false, vertical: true)
            .macTextRow()
            .listRowBackground(Color.clear)
            .focusable(false)
    }

    /// Room over and under a row that is text: the Mac's rows have none of their own.
    func macTextRow() -> some View { padding(.vertical, Platform.isMac ? Space.xs : 0) }

    /// Like `settingsInfoText()`, for text below a page's last control
    /// (credits, licenses). tvOS only scrolls a form by moving focus, so on
    /// tvOS the text takes focus, with no platter or highlight, purely so
    /// Down from the last control brings it into view. Select does nothing.
    /// Nothing changes on iOS, where the form scrolls by touch.
    func settingsTrailingInfoText() -> some View {
        fixedSize(horizontal: false, vertical: true)
            .macTextRow()
            .listRowBackground(Color.clear)
            .tvFocusable()
    }
}

/// The text style of every settings text field and secure field.
enum SettingsFieldFont {
    static let text: Font = .headline.weight(.regular)
}

#if os(iOS)
#if targetEnvironment(macCatalyst)
/// The PIN pad where a page of the Settings window will be: its ground, and
/// Back. Sync asks as a part of the window, with its title and nothing behind it.
struct MacSettingsPINPage: ViewModifier {
    @Environment(\.isMacSettings) private var isMacSettings
    @Environment(\.isTabRoot) private var isPart

    func body(content: Content) -> some View {
        if isMacSettings {
            let page = content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            if isPart { page.browseBar(MacSettingsPage.sync.title) } else { page.macSettingsTitle("") }
        } else { content }
    }
}
#endif

/// A settings page's title. A tab's root (Settings) has its name in the bar
/// row like every other tab (`browseBar`, John 2026-12-20: every main tab
/// has its header title or none does). A pushed page has the small title
/// in the bar beside Back (John 2026-12-08).
private struct SettingsTitleMode: ViewModifier {
    let title: String
    let isTabRoot: Bool
    #if targetEnvironment(macCatalyst)
    @Environment(\.isMacSettings) private var isMacSettings
    #endif

    func body(content: Content) -> some View {
        if isTabRoot {
            // The profile card starts where the other tabs' content does
            // under the bar, not a grouped list's extra space lower.
            content
                .browseBar(title)
                .contentMargins(.top, Space.l + Space.xs, for: .scrollContent) // margin-ok: top only, level with Library's "Servers" header (measured 20 pt)
        } else {
            // Every pushed page: the small title in the bar beside Back,
            // never a large title under it (John 2026-12-08). A long title
            // is cut short by the bar and VoiceOver reads it whole.
            #if targetEnvironment(macCatalyst)
            if isMacSettings {
                content.macSettingsTitle(title)
            } else {
                content.navigationBarTitleDisplayMode(.inline)
            }
            #else
            content
                .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }
}
#endif

/// The label of a settings row that does something (Add the Free Library,
/// Read as Guest): the title in the primary label color, like every other
/// row, with the tinted icon saying it's tappable. A `Form` button tints its
/// whole label accent blue otherwise, so it read as link text on iOS.
struct RowActionLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        #if os(tvOS)
        Label(title, panelImage: systemImage)
        #elseif targetEnvironment(macCatalyst)
        Text(title).foregroundStyle(.tint)
        #else
        Label {
            Text(title).foregroundStyle(Color(uiColor: .label))
        } icon: {
            Image(panelName: systemImage).foregroundStyle(.tint)
        }
        #endif
    }
}

