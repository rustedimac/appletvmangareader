import SwiftUI

/// Tabs that switch between sections of one screen (the reader menu's
/// Settings / Chapters / Bookmarks), drawn like the app's top tab bar: a
/// rounded pill track holding text-only tabs, with the open tab shown as a
/// filled pill and the focused tab as the white pill tvOS uses for focus.
///
/// Use it for sections, never for a setting's value: a choice like On/Off or
/// Single/Double is a value row (`PanelValueRow`, `SettingsPicker`) or a
/// picker, so tabs and choices never look alike. See docs/DESIGN_GUIDE.md,
/// "Section tabs".
///
/// Clicking a tab opens it; moving focus across the tabs doesn't, so focus
/// can pass over a tab on the way to another one without the pane below
/// rebuilding (and taking focus) under it. On Apple TV, focus entering the
/// bar starts on the open tab.
///
/// Identifiers: each tab gets `identifier(tab)`, carries the `.isSelected`
/// trait when open; the track gets `trackIdentifier`.
struct SectionTabBar<Tab: Hashable & Identifiable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> String
    let identifier: (Tab) -> String
    var focus: FocusState<String?>.Binding
    /// The focus key of a tab, matched against `focus`.
    let focusKey: (Tab) -> String
    let trackIdentifier: String

    var body: some View {
        FocusReader(focus) { focused in
            // Tabs too wide for the page (a large text size) scroll
            // sideways instead of widening the page past the screen.
            ViewThatFits(in: .horizontal) {
                bar(focused: focused)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) { bar(focused: focused) }
                        .scrollIndicators(.never)
                        .scrollClipDisabled()
                        // Opens with the open tab in view.
                        .onChange(of: selection.id, initial: true) { proxy.scrollTo(selection.id) }
                }
            }
        }
    }

    private func bar(focused: String?) -> some View {
        HStack(spacing: SectionTabMetrics.tabSpacing) {
            ForEach(tabs) { tab in
                Button { selection = tab } label: { Text(title(tab)) }
                    .buttonStyle(SectionTabStyle(isSelected: selection == tab,
                                                 labelHorizontal: SectionTabMetrics.labelHorizontal(tabCount: tabs.count)))
                    #if os(tvOS)
                    // Until focus is in the bar, only the open tab can take
                    // it, so focus arriving from above or below lands there
                    // directly instead of on the nearest tab first and then
                    // jumping (John, 2026-12-08: Up from Reading Mode
                    // flashed Chapters before Settings). Once inside, every
                    // tab is reachable with Left and Right. The style draws
                    // the same either way.
                    .disabled(selection != tab && !tabs.contains { focusKey($0) == focused })
                    #endif
                    .focused(focus, equals: focusKey(tab))
                    .accessibilityLabel(title(tab))
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
                    .accessibilityIdentifier(identifier(tab))
            }
        }
        .padding(SectionTabMetrics.trackInset)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
        .fixedSize()
        .tvFocusSection()
        #if os(tvOS)
        // Moving into the bar lands on the open tab, not the nearest one,
        // so a stray click doesn't switch sections. (`defaultFocus` isn't
        // consulted when focus arrives from the tab bar above.) A fallback:
        // the other tabs can't take focus from outside the bar (above).
        .onChange(of: focused) { old, new in
            let keys = Set(tabs.map(focusKey))
            let open = focusKey(selection)
            guard let new, keys.contains(new), new != open, !(old.map(keys.contains) ?? false) else { return }
            DispatchQueue.main.async { focus.wrappedValue = open }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(trackIdentifier)
    }
}

enum SectionTabMetrics {
    /// Space between tabs inside the track.
    static let tabSpacing: CGFloat = Space.xs
    /// Track padding around the tabs.
    static let trackInset: CGFloat = Space.xs
    /// On the Mac the track is as tall as the bar's Search button (36 pt).
    static let tabHeight: CGFloat = Platform.isMac ? 28 : Size.minTarget
    /// Tab label padding: tighter with four tabs or more, so a reader
    /// drawer's Settings / Chapters / Bookmarks / Search stays inside it.
    static func labelHorizontal(tabCount: Int) -> CGFloat {
        tabCount >= 4 ? Space.m : Space.m + Space.xs
    }
}

/// One tab: text only, one line, a capsule fill for the open and focused
/// states. No checkmarks or circles: those mean "a value you pick".
private struct SectionTabStyle: ButtonStyle {
    let isSelected: Bool
    let labelHorizontal: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        SectionTabLabel(configuration: configuration, isSelected: isSelected, labelHorizontal: labelHorizontal)
    }
}

private struct SectionTabLabel: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    let labelHorizontal: CGFloat
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .font(AppFont.ui(.callout, weight: isSelected || isFocused ? .semibold : .medium))
            .lineLimit(1) // full-text: fixed label
            .fixedSize()
            .foregroundStyle(foreground)
            .padding(.horizontal, labelHorizontal)
            .frame(minHeight: SectionTabMetrics.tabHeight)
            .background(Capsule().fill(fill))
            .hoverFill(Capsule())
            .shadow(color: .black.opacity(isFocused ? 0.25 : 0), radius: 12, y: 6)
            .scaleEffect(configuration.isPressed ? 0.96 : (isFocused ? 1.04 : 1))
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .contentShape(Capsule())
    }

    private var fill: Color {
        if isFocused { return .white }
        if isSelected { return Color.primary.opacity(0.22) }
        return .clear
    }

    private var foreground: Color {
        if isFocused { return .black }
        return isSelected ? .primary : .secondary
    }
}
