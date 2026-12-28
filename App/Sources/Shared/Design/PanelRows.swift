import SwiftUI

/// Rows for settings that live outside a `Form`: the reader menu drawers
/// and custom settings pages such as Customize Home. They look and behave
/// like the rows of a settings form (and like Apple's own tvOS Settings):
/// one full-width platter per setting, the setting's name on the leading
/// side and its current value on the trailing side. See
/// docs/DESIGN_GUIDE.md, "Value rows outside a form".
///
/// - `PanelValueRow(…, kind: .opensChoices)`: value and chevron; a click
///   opens the choices on a panel that slides in from the right
///   (`PanelChoiceList` on `.choicePanel(isPresented:)` in a drawer, or
///   `SettingsPicker` on a settings page). The rows stay where they are
///   behind it, and focus goes back to the same row when it closes.
/// - `PanelValueRow(…, kind: .toggle)`: "On"/"Off" and no chevron; a click
///   flips it, like a `Toggle` in a form.
///
/// Never lay a setting's values out as side-by-side chips: labels of
/// different lengths wrap to different heights, and a row of chips reads
/// as a row of separate actions.
enum RowMetrics {
    /// Breathing room between a row's text and the top and bottom of its
    /// platter, on top of the system button padding. Text never touches the
    /// platter edge, and every row keeps the same height because labels are
    /// one line (`lineLimit(1)`).
    static let textInset: CGFloat = Space.xs
    /// Touch screens: every row is at least a 44 pt target. tvOS rows are
    /// sized by the system button.
    static let minHeight: CGFloat? = Platform.isTV ? nil : Size.minTarget
    /// The text line of a row: how far a row's title sits in from the
    /// leading edge of its platter. On tvOS that is the system button's
    /// content inset (30 pt). Help text under a row, captions and plain-text
    /// blocks between rows start on this line, so a page has two leading
    /// lines only: platters and section headings on the edge, text on this
    /// one. See docs/DESIGN_GUIDE.md, "Two leading lines".
    static let textLeading: CGFloat = platformValue(tv: 30, touch: Space.m)
}

struct PanelValueRow: View {
    enum Kind {
        case opensChoices
        case toggle
    }

    let title: String
    let value: String
    var kind: Kind = .opensChoices
    let action: () -> Void
    #if targetEnvironment(macCatalyst)
    @Environment(\.isReaderOptions) private var isReaderOptions

    var body: some View {
        if !isReaderOptions {
            row
        } else if kind == .toggle {
            MacOptionToggle(title: title, isOn: value == "On", toggle: action)
        } else {
            MacOptionLink(title: title, value: value, action: action)
        }
    }
    #else
    var body: some View { row }
    #endif

    private var row: some View {
        Button(action: action) {
            SettingsValueRow(title: title, value: value, showsChevron: kind == .opensChoices)
                .padding(.vertical, RowMetrics.textInset)
                .frame(maxWidth: .infinity, minHeight: RowMetrics.minHeight, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

extension PanelValueRow {
    /// A toggle row: "On" or "Off", flipped by a click.
    init(title: String, isOn: Bool, toggle: @escaping () -> Void) {
        self.init(title: title, value: isOn ? "On" : "Off", kind: .toggle, action: toggle)
    }
}

/// One choice in a `PanelChoiceList`.
struct PanelChoice: Identifiable, Hashable {
    /// Stable key, used in the accessibility identifier and the focus key.
    let id: String
    let title: String
    /// False: shown dimmed and can't be picked (a choice that would change
    /// nothing with the other settings).
    var isEnabled = true
}

/// The choices of one `PanelValueRow`: the setting's name, then one
/// full-width row per choice with a checkmark on the current one. Picking a
/// row applies it and closes the choices; Menu closes them without changing
/// anything (the drawer or the settings page handles that).
///
/// On tvOS it's shown on `.choicePanel(isPresented:)`, the panel that slides
/// in from the right over the rows, so the rows never collapse or scroll
/// while it's open. (iPhone and iPad use the system pop-up menu instead,
/// `MenuValueRow`.)
///
/// Each choice gets the identifier `"\(identifierPrefix).\(choice.id)"`
/// and the focus key `"\(focusPrefix).\(choice.id)"`; the title is
/// `"\(identifierPrefix).title"`.
struct PanelChoiceList: View {
    let title: String
    let choices: [PanelChoice]
    let selected: String
    let identifierPrefix: String
    let focusPrefix: String
    var focus: FocusState<String?>.Binding
    var footnote: String? = nil
    /// A symbol above the title (settings pages pass the row's symbol).
    var systemImage: String? = nil
    var titleFont = AppFont.ui(.headline)
    let pick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let systemImage {
                Image(panelName: systemImage)
                    .font(AppFont.ui(.title2))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(titleFont)
                .lineLimit(1) // full-text: fixed label
                .padding(.bottom, Space.xs)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("\(identifierPrefix).title")
            ForEach(choices) { choice in
                let isSelected = choice.id == selected
                Button {
                    pick(choice.id)
                } label: {
                    HStack(spacing: Space.m) {
                        Text(choice.title)
                            // full-text: fixed label (the app's own option names; one line by rule, check_option_chips)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if isSelected {
                            Image(panelName: "checkmark")
                                .font(AppFont.ui(.body, weight: .semibold))
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, RowMetrics.textInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(!choice.isEnabled)
                .focused(focus, equals: "\(focusPrefix).\(choice.id)")
                .accessibilityLabel(choice.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("\(identifierPrefix).\(choice.id)")
            }
            Text(footnote ?? "Press Menu to go back without changing it.")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.xs)
        }
        .tvFocusSection()
        // Focus lands on the current choice; callers also set it on the
        // next run-loop turn, since tvOS drops a focus change made in the
        // pass a view appears.
        .defaultFocus(focus, "\(focusPrefix).\(selected)")
        .onAppear {
            let key = "\(focusPrefix).\(selected)"
            DispatchQueue.main.async { focus.wrappedValue = key }
        }
    }
}

/// The panel a row's choices slide in on (tvOS): full height on the right
/// edge, over the view it's attached to. See `.choicePanel(isPresented:)`.
enum ChoicePanelMetrics {
    /// Narrower than the 900 pt reader drawer, so a strip of the drawer's
    /// rows stays visible beside it and it reads as a layer on top.
    static let width: CGFloat = 720
    /// Dims what's behind the panel (neutral black, like the system).
    static let scrimOpacity: Double = 0.35
    static let slide: Animation = .easeOut(duration: 0.25)
}

/// The panel itself: material, full height, the safe-area insets inside.
/// Long lists scroll; the padding leaves room for a focused row to grow.
struct ChoicePanelSurface<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            content
                .padding(.leading, Space.xl)
                .padding(.trailing, Layout.safeSide)
                .padding(.vertical, Layout.safeTop)
        }
        .readableButtons()
        .frame(width: ChoicePanelMetrics.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassChromePanel()
        // The panel's shadow on the rows it covers, drawn as a gradient: a
        // `.shadow` here is worked out again from the whole panel on every
        // frame a row's focus animates.
        .background(alignment: .leading) {
            LinearGradient(colors: [.clear, .black.opacity(0.2)], startPoint: .leading, endPoint: .trailing)
                .frame(width: Space.l)
                .offset(x: -Space.l)
                .ignoresSafeArea()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("choicePanel")
    }
}

private struct ChoicePanelHost<Panel: View>: ViewModifier {
    let isPresented: Bool
    @ViewBuilder let panel: () -> Panel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // The rows stay in place behind the panel but can't take focus,
            // so focus stays on the choices until they close.
            .disabled(isPresented)
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    ZStack(alignment: .trailing) {
                        Color.black.opacity(ChoicePanelMetrics.scrimOpacity)
                            .transition(.opacity)
                        ChoicePanelSurface(content: panel)
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                    }
                    .ignoresSafeArea()
                }
            }
            .animation(ChoicePanelMetrics.slide, value: isPresented)
    }
}

extension View {
    /// tvOS: slides `panel` (a `PanelChoiceList`) in from the right edge
    /// over this view while `isPresented`, and dims and locks the view
    /// behind it. Nothing behind moves: the rows keep their place and
    /// scroll position, so closing the panel puts focus straight back on
    /// the row. The caller moves focus into the panel when it opens and
    /// back to the row when it closes, and closes it on Menu.
    func choicePanel<Panel: View>(isPresented: Bool, @ViewBuilder panel: @escaping () -> Panel) -> some View {
        modifier(ChoicePanelHost(isPresented: isPresented, panel: panel))
    }
}

/// A help line under a row in a drawer or custom settings page: the same
/// style as a form footer.
struct PanelFootnote: View {
    let text: String
    /// Where the text starts: the text line (`RowMetrics.textLeading`)
    /// unless a screen's rows draw their titles somewhere else.
    var leading: CGFloat = RowMetrics.textLeading

    init(_ text: String, leading: CGFloat = RowMetrics.textLeading) {
        self.text = text
        self.leading = leading
    }

    var body: some View {
        Text(text)
            .font(TextStyle.detail)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, leading)
            .padding(.trailing, RowMetrics.textLeading)
    }
}

#if os(iOS)
/// iPhone and iPad: an open group of rows outside a form (the reader
/// options' Page Display, Taps and Zoom, Annotations, Picture). The group's
/// header has a Panel icon on the edge and its title on the text line; the
/// rows and their help text start on that text line too, beside a thin rail
/// under the header's icon, so it's clear where the group ends (John,
/// 2026-12-15). Values still end on the rows' trailing line. Forms don't
/// need it: their cards already hold each group. Apple TV draws a card
/// instead (`SettingsCard`). See docs/DESIGN_GUIDE.md, "Two leading lines".
enum SettingsGroupMetrics {
    /// The header icon's frame, on the edge.
    static let iconWidth: CGFloat = 22
    /// Where the header's title, the rows' titles and their help text start.
    static let textLeading: CGFloat = iconWidth + Space.s
    static let railWidth: CGFloat = 2
}

/// The rows of an open group: on the group's text line with the rail
/// beside them.
struct SettingsGroupRows<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        #if targetEnvironment(macCatalyst)
        VStack(alignment: .leading, spacing: 0) { content }
        #else
        rail
        #endif
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: Space.s) { content }
            .padding(.leading, SettingsGroupMetrics.textLeading)
            .background(alignment: .leading) {
                Rectangle()
                    .fill(Color(uiColor: contrast == .increased ? .opaqueSeparator : .separator))
                    .frame(width: SettingsGroupMetrics.railWidth)
                    .padding(.leading, (SettingsGroupMetrics.iconWidth - SettingsGroupMetrics.railWidth) / 2)
                    .accessibilityHidden(true)
            }
    }
}
#endif

extension View {
    /// iPhone and iPad: help text hugs the row it explains, 4 pt under it
    /// and 14 pt above the next row (rows are `Space.s` apart).
    func helpTextSpacing() -> some View {
        #if os(iOS)
        padding(.top, 4 - Space.s).padding(.bottom, 14 - Space.s)
        #else
        self
        #endif
    }
}

extension View {
    /// Gives an icon-only button label the height of one line of text in
    /// the current font, plus `RowMetrics.textInset` above and below, so an
    /// icon button beside a text button (stepper − and +, Home row arrows)
    /// has exactly the same height.
    func lineHeightLabel() -> some View {
        ZStack {
            Text("Ag").hidden().accessibilityHidden(true)
            self
        }
        .padding(.vertical, RowMetrics.textInset)
    }
}
