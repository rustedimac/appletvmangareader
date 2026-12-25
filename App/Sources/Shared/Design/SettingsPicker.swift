import SwiftUI

/// A settings row that picks one value from a list, laid out like the rows
/// in Apple's own tvOS Settings: title on the leading side, the current
/// value in `.secondary` with the chevron `Space.s` after it, both on the
/// trailing side. Selecting the row slides its choices in on a panel from
/// the right edge (`SettingsChoicesPanel`); the page behind stays where it
/// is, and focus comes back to the same row when the panel closes. iPhone
/// and iPad use the system pop-up menu in the row instead.
///
/// Use it instead of `Picker` in a settings `Form`. The system picker leaves
/// a gap of about 60 pt between the value and its chevron, about twice what
/// Apple's Settings app uses, and SwiftUI offers no way to change it. See
/// docs/DESIGN_GUIDE.md §7 "Pickers".
///
/// ```swift
/// SettingsPicker("Mode", selection: $settings.mode, options: ReadingMode.allCases) { $0.title }
/// ```
///
/// It must sit inside a `SettingsPage` (which every settings form uses); the
/// page presents the choices.
struct SettingsPicker<Value: Hashable>: View {
    private let title: String
    @Binding private var selection: Value
    private let options: [Value]
    private let systemImage: String
    private let label: (Value) -> String
    private let footnote: String?
    private let isEnabled: (Value) -> Bool

    @Environment(\.settingsNavigator) private var navigator
    @Environment(\.settingsRowsOutsideForm) private var outsideForm
    @FocusState private var rowFocused: Bool

    /// - Parameters:
    ///   - systemImage: the symbol above the title on the choices panel.
    ///   - footnote: shown under the choices.
    ///   - isEnabled: false for a choice shown greyed out (it would change
    ///     nothing with the other settings).
    init(_ title: String, selection: Binding<Value>, options: [Value], systemImage: String = "list.bullet",
         footnote: String? = nil, isEnabled: @escaping (Value) -> Bool = { _ in true },
         label: @escaping (Value) -> String) {
        self.isEnabled = isEnabled
        self.title = title
        self._selection = selection
        self.options = options
        self.systemImage = systemImage
        self.footnote = footnote
        self.label = label
    }

    var body: some View {
        #if os(iOS)
        // iPhone/iPad: the system pop-up menu in the row, like iOS Settings.
        let choices: [MenuChoice<Int>] = options.indices.map { MenuChoice(id: $0, title: label(options[$0]), isEnabled: isEnabled(options[$0])) }
        let current: Int = options.firstIndex(of: selection) ?? 0
        MenuValueRow(title: title, choices: choices, selected: current,
                     pick: { selection = options[$0] }, formRow: !outsideForm)
        #else
        tvBody
        #endif
    }

    private var tvBody: some View {
        Button {
            guard let navigator else {
                assertionFailure("SettingsPicker needs to be inside a SettingsPage")
                return
            }
            let labels = options.map(label)
            let binding = $selection
            let options = options
            let enabled = options.map(isEnabled)
            navigator.showChoices(SettingsChoices(
                title: title, systemImage: systemImage, footnote: footnote,
                choices: labels.indices.map { PanelChoice(id: labels[$0], title: labels[$0], isEnabled: enabled[$0]) },
                selected: label(selection),
                pick: { picked in
                    if let index = labels.firstIndex(of: picked) { binding.wrappedValue = options[index] }
                },
                // The system puts focus back on the row after the panel
                // closes; this makes sure of it.
                restoreFocus: { rowFocused = true }))
        } label: {
            if outsideForm {
                // A plain button has no row padding of its own.
                SettingsValueRow(title: title, value: label(selection))
                    .padding(.vertical, RowMetrics.textInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                SettingsValueRow(title: title, value: label(selection))
            }
        }
        .focused($rowFocused)
        .accessibilityLabel(title)
        .accessibilityValue(label(selection))
    }
}

/// A row's name beside its value or control; one under the other at the
/// accessibility text sizes on iPhone and iPad, where a line has no room
/// for both. Names and values in it use `rowLines()`.
struct ValueRowStack<Content: View>: View {
    var spacing: CGFloat = Space.m
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.stacksRows {
            VStack(alignment: .leading, spacing: 0) { content }
                // A row's Spacer would stretch it down outside a scroll view.
                .fixedSize(horizontal: false, vertical: true)
                // In a button, wrapped lines are centred otherwise.
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: spacing) { content }
        }
    }
}

extension DynamicTypeSize {
    /// Rows put the value under the name. Apple TV's rows have the room at
    /// its largest size.
    var stacksRows: Bool { !Platform.isTV && isAccessibilitySize }

    /// The largest text where many things share one line (seven days, a
    /// chart's marks). Apple TV has the room for every size.
    static let tightFit: DynamicTypeSize = Platform.isTV ? .accessibility5 : .xxxLarge

    /// The largest text on and under a cover on iPhone and iPad: one long
    /// word still fits the width of a Large poster.
    static let posterFit: DynamicTypeSize = Platform.isTV ? .accessibility5 : .accessibility3
}

private struct RowLines: ViewModifier {
    let lines: Int
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content.lineLimit(textSize.stacksRows ? nil : lines) // full-text: fixed label
    }
}

private struct IconColumn: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content.frame(width: textSize.stacksRows ? nil : Size.icon)
    }
}

extension View {
    /// The icon column's width, or the icon's own where rows stack: there it
    /// is wider than the column and would lie over the text.
    func iconColumn() -> some View { modifier(IconColumn()) }

    /// At most `lines` lines, or as many as it takes where rows stack
    /// (`ValueRowStack`).
    func rowLines(_ lines: Int = 1) -> some View { modifier(RowLines(lines: lines)) }
}

/// The inside of a row that shows a value and opens another page: title,
/// then value and chevron pinned to the trailing edge, `Space.s` apart, the
/// same whether or not the row has focus. The value never truncates before
/// the title does. Without the chevron (`showsChevron: false`) it's the
/// inside of a toggle row: the value ("On"/"Off") ends where a chevron
/// would, like a form `Toggle`.
///
/// On iPhone and iPad a toggle row's "On"/"Off" is drawn like the values of
/// the pop-up rows beside it (`MenuValueRow`): white in the reader's
/// options, the tint elsewhere. Grey read as a disabled setting (John,
/// 2026-12-14: "They should be white as all other ones").
struct SettingsValueRow: View {
    let title: String
    let value: String
    var showsChevron = true
    /// An icon before the title, for rows on a page whose rows have icons.
    var systemImage: String? = nil
    #if os(iOS)
    @Environment(\.menuValueStyle) private var valueStyle
    #endif

    private var valueColor: AnyShapeStyle {
        #if os(iOS)
        if !showsChevron {
            return valueStyle == .plain ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.tint)
        }
        #endif
        return AnyShapeStyle(.secondary)
    }

    var body: some View {
        ValueRowStack {
            Group {
                if let systemImage {
                    Label(title, panelImage: systemImage)
                } else {
                    Text(title)
                }
            }
            .rowLines()
            Spacer(minLength: 0)
            HStack(spacing: Space.s) {
                Text(value)
                    .rowLines()
                    .foregroundStyle(valueColor)
                if showsChevron {
                    SettingsChevron()
                }
            }
            .layoutPriority(1)
        }
    }
}

/// The trailing chevron of a row that opens another page.
struct SettingsChevron: View {
    /// In a `Button`'s label, where `.secondary` would come out as the
    /// tint: a concrete grey instead.
    var inButton = false

    var body: some View {
        Image(panelName: "chevron.right")
            .font(AppFont.ui(.body, weight: .semibold))
            .imageScale(.small)
            .foregroundStyle(inButton ? AnyShapeStyle(Color(uiColor: .tertiaryLabel)) : AnyShapeStyle(.secondary))
            .accessibilityHidden(true)
    }
}

/// What a `SettingsPicker` row hands its page to show: the choices panel's
/// content and what to do with a pick.
struct SettingsChoices: Identifiable {
    let id = UUID()
    let title: String
    let systemImage: String
    let footnote: String?
    let choices: [PanelChoice]
    let selected: String
    let pick: (String) -> Void
    let restoreFocus: () -> Void
    var titleFont = AppFont.ui(.headline)
}

#if os(tvOS)
/// tvOS: a `SettingsPicker`'s choices, on a panel that slides in from the
/// right over the settings page (presented by the page with a clear
/// background, so the page stays visible, dimmed, behind it). One row per
/// choice with a checkmark on the current one, focus starting on it.
/// Picking a row applies it and closes the panel; Menu closes it without
/// changing anything. Choices are `settingsPicker.option.<label>`, the
/// title `settingsPicker.option.title`.
struct SettingsChoicesPanel: View {
    let request: SettingsChoices
    let close: () -> Void

    @FocusState private var focus: String?
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(shown ? ChoicePanelMetrics.scrimOpacity : 0)
                .accessibilityHidden(true)
            ChoicePanelSurface {
                PanelChoiceList(title: request.title, choices: request.choices, selected: request.selected,
                                identifierPrefix: "settingsPicker.option", focusPrefix: "option",
                                focus: $focus, footnote: request.footnote,
                                systemImage: request.systemImage, titleFont: request.titleFont) { picked in
                    request.pick(picked)
                    dismiss()
                }
            }
            .offset(x: shown || reduceMotion ? 0 : ChoicePanelMetrics.width)
            .opacity(shown || !reduceMotion ? 1 : 0)
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(ChoicePanelMetrics.slide) { shown = true } }
        .onExitCommand { dismiss() }
    }

    /// Slides out, then closes.
    private func dismiss() {
        withAnimation(ChoicePanelMetrics.slide) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { close() }
    }
}
#endif

// MARK: - Navigation

/// Presents the choices panel for rows inside a `SettingsPage`. The page
/// applies the presentation itself, outside the form, because SwiftUI
/// doesn't support presentations inside lazy containers such as a `Form`'s
/// rows.
@Observable
@MainActor
final class SettingsNavigator {
    fileprivate(set) var choices: SettingsChoices?
    /// Apple TV: the focused row's help (`settingsHelp`).
    var help: SettingsHelp?

    /// Slides a row's choices in over the page. No system transition: the
    /// panel animates itself in from the right.
    func showChoices(_ request: SettingsChoices) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { choices = request }
    }

    fileprivate func closeChoices() {
        let request = choices
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { choices = nil }
        if let request { DispatchQueue.main.async { request.restoreFocus() } }
    }

    fileprivate var choicesBinding: Binding<SettingsChoices?> {
        Binding(get: { self.choices }, set: { if $0 == nil { self.closeChoices() } })
    }
}

private struct SettingsRowsOutsideFormKey: EnvironmentKey {
    static let defaultValue = false
}

private struct SettingsNavigatorKey: EnvironmentKey {
    static let defaultValue: SettingsNavigator? = nil
}

// Apple TV Search hosts its page apart: a value read under it must also be
// passed in `TVSearchField.hosted` (that list is kept by hand).
extension EnvironmentValues {
    /// Set by `.settingsRowsOutsideForm()`: rows are plain buttons in a
    /// scroll view, so they add the row padding a form would give them.
    var settingsRowsOutsideForm: Bool {
        get { self[SettingsRowsOutsideFormKey.self] }
        set { self[SettingsRowsOutsideFormKey.self] = newValue }
    }

    var settingsNavigator: SettingsNavigator? {
        get { self[SettingsNavigatorKey.self] }
        set { self[SettingsNavigatorKey.self] = newValue }
    }
}

extension View {
    /// For a settings page built from a `ScrollView` instead of a `Form`
    /// (Customize Home, `SettingsForm`): `SettingsPicker` rows fill the width
    /// and get the same text inset as `PanelValueRow`.
    func settingsRowsOutsideForm() -> some View {
        environment(\.settingsRowsOutsideForm, true)
    }

    /// Lets `SettingsPicker` rows in this view show their choices.
    @ViewBuilder
    func settingsNavigation(_ navigator: SettingsNavigator) -> some View {
        #if os(tvOS)
        environment(\.settingsNavigator, navigator)
            .fullScreenCover(item: navigator.choicesBinding) { request in
                SettingsChoicesPanel(request: request) { navigator.closeChoices() }
                    .presentationBackground(.clear)
            }
        #else
        // iPhone/iPad rows use the system pop-up menu; nothing to present.
        environment(\.settingsNavigator, navigator)
        #endif
    }
}
