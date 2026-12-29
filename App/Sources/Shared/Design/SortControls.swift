import SwiftUI

// Every sort in the app is this one control (docs/DESIGN_GUIDE.md, "Sort
// menus"): plain fields (Title, Author, Date Added) and one button that
// switches the order of the picked one (John, 2026-12-21), on ato's own
// panel instead of the system menu (John, 2026-12-22).

/// A page's sort. iPhone and iPad: an icon that opens the sort panel under
/// it, which stays open while the page behind it changes. Apple TV: the Sort
/// button, which slides the fields in on the side panel, then the order
/// button and Shuffle (`sortRow()` puts them on a row of their own). The Mac: a
/// menu.
struct SortControl<Field: Hashable & RawRepresentable>: View where Field.RawValue == String {
    /// The start of the controls' identifiers: ".menu", ".direction",
    /// ".shuffle" and each field's raw value follow it.
    let identifier: String
    let fields: [Field]
    let title: (Field) -> String
    /// Nil: a Mac table's header sorts by something else.
    let selected: Field?
    /// The order in use ("Newest First"); nil for one without (Random).
    let order: String?
    let ascending: Bool
    /// The field Shuffle picks. Picking it again deals a new order.
    var random: Field? = nil
    var seed: UInt64? = nil
    /// The page has a sort of its own: what it's for ("library") and how to
    /// go back to the default.
    var own: (page: String, useDefault: () -> Void)? = nil
    let pick: (Field) -> Void
    let flip: () -> Void

    #if os(tvOS)
    @State private var navigator = SettingsNavigator()
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: showFields) {
            Label(selected.map { "Sort: \(title($0))" } ?? "Sort", panelImage: "arrow.up.arrow.down")
                .lineLimit(1) // full-text: fixed label
        }
        .focused($focused)
        .accessibilityIdentifier("\(identifier).menu")
        .uiTestValue(selected?.rawValue ?? "")
        .settingsNavigation(navigator)
        if let order { orderButton(order) }
        if let random { shuffleButton(random) }
    }

    private func showFields() {
        let useDefault = "Use Default"
        navigator.showChoices(SettingsChoices(
            title: "Sort", systemImage: "arrow.up.arrow.down", footnote: nil,
            choices: (fields.map(title) + (own == nil ? [] : [useDefault])).map { PanelChoice(id: $0, title: $0) },
            selected: selected.map(title) ?? "",
            pick: { picked in
                if let field = fields.first(where: { title($0) == picked }) { pick(field) } else { own?.useDefault() }
            },
            restoreFocus: { focused = true },
            titleFont: AppFont.brandTitle(.title3)))
    }
    #elseif targetEnvironment(macCatalyst)
    @Environment(\.macBarWords) private var hasWord

    /// A menu, as Filter beside it.
    var body: some View {
        Menu {
            ForEach(fields, id: \.self) { field in choice(title(field), field == selected) { pick(field) } }
            Divider()
            if order != nil {
                choice("Ascending", ascending) { if !ascending { flip() } }
                choice("Descending", !ascending) { if ascending { flip() } }
            } else if let random, selected == random {
                Button("Shuffle") { pick(random) }
            }
            // As in Filter's.
            if let own { Button("Use \(own.page.capitalized) Defaults", action: own.useDefault) }
        } label: {
            MacBarLabel(title: "Sort", image: "arrow.up.arrow.down", hasWord: hasWord)
                .accessibilityLabel(selected.map { "Sort: \(title($0))" } ?? "Sort")
        }
        .help("Sort")
        .accessibilityIdentifier("\(identifier).menu")
    }

    private func choice(_ title: String, _ isOn: Bool, _ choose: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { _ in choose() }))
    }
    #else
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 282

    var body: some View {
        Button { isOpen.toggle() } label: {
            Label(selected.map { "Sort: \(title($0))" } ?? "Sort", panelImage: "arrow.up.arrow.down")
                .labelStyle(.iconOnly)
                .imageScale(.large)
                // Past this it outgrows its 44 pt.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .help("Sort")
        .accessibilityIdentifier("\(identifier).menu")
        .uiTestValue(selected?.rawValue ?? "")
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            // Scrolls only where it doesn't fit (a sideways iPhone, large text).
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }
            }
            .frame(width: min(width, 340))
            .presentationBackground(Color(uiColor: .secondarySystemGroupedBackground))
            .presentationCompactAdaptation(.popover)
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.s) {
                Text("Sort")
                    .font(AppFont.brandTitle(.title))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Group {
                    if let order { orderButton(order) } else if let random { shuffleButton(random) }
                }
                .buttonStyle(SortCapsuleStyle())
            }
            // The title and the order button share one line.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(minHeight: Size.minTarget)
            .padding(.leading, Space.m)
            .padding(.bottom, Space.xs)
            ForEach(fields, id: \.self) { row($0) }
            if let own {
                Divider()
                    .padding(.top, Space.xs)
                HStack(spacing: Space.s) {
                    Text("Only for this \(own.page)")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(action: own.useDefault) {
                        Text("Use Default")
                            .font(TextStyle.fineDetail(weight: .semibold))
                            .frame(minHeight: Size.minTarget)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("\(identifier).default")
                }
                .font(TextStyle.fineDetail)
                .padding(.horizontal, Space.m)
            }
        }
        .padding(Space.s)
    }

    private func row(_ field: Field) -> some View {
        let picked = field == selected
        return Button { pick(field) } label: {
            HStack(spacing: Space.s) {
                Text(title(field))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if picked { Image(panelName: "checkmark").accessibilityHidden(true) }
            }
            .font(AppFont.ui(.body, weight: picked ? .semibold : .regular))
            .foregroundStyle(picked ? AppColor.onTintSoft : .primary)
            .padding(.horizontal, Space.m)
            .frame(maxWidth: .infinity, minHeight: Size.minTarget)
            .background(picked ? AppColor.tintSoft : .clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("\(identifier).\(field.rawValue)")
    }
    #endif

    #if !targetEnvironment(macCatalyst)
    /// Names the order in use, with an arrow that turns over with it.
    private func orderButton(_ order: String) -> some View {
        Button(action: flip) {
            Label {
                Text(order)
                    .lineLimit(1) // full-text: fixed label
            } icon: {
                #if os(tvOS)
                Image(panelName: ascending ? "arrow.up" : "arrow.down")
                #else
                Image(panelName: "arrow.up")
                    .rotationEffect(.degrees(ascending ? 0 : 180))
                    .animation(reduceMotion ? nil : .snappy, value: ascending)
                #endif
            }
        }
        .accessibilityIdentifier("\(identifier).direction")
        .accessibilityValue(ascending ? "ascending" : "descending")
    }

    private func shuffleButton(_ random: Field) -> some View {
        Button { pick(random) } label: {
            Label("Shuffle", panelImage: "shuffle")
                .lineLimit(1) // full-text: fixed label
        }
        .accessibilityIdentifier("\(identifier).shuffle")
        .uiTestValue(seed.map(String.init) ?? "")
    }
    #endif
}

#if os(iOS) && !targetEnvironment(macCatalyst)
/// The panel's order button and Shuffle: a filled capsule, as tall as its
/// margins allow beside the title, in a 44 pt touch.
private struct SortCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.ui(.subheadline, weight: .semibold))
            .foregroundStyle(AppColor.onTintFill)
            .padding(.horizontal, Space.m)
            .frame(minHeight: 38)
            .background(AppColor.tintFill, in: Capsule())
            .frame(minHeight: Size.minTarget)
            .contentShape(Rectangle())
            .pressDim(configuration.isPressed, touch: 0.7)
    }
}
#endif

extension SortControl {
    /// Apple TV: the controls on a row above the grid (Favorites, a list).
    /// iPhone and iPad: the bar's icon, unchanged.
    @ViewBuilder func sortRow() -> some View {
        #if os(tvOS)
        HStack(spacing: Space.l) {
            self
            Spacer(minLength: 0)
        }
        .font(AppFont.ui(.callout))
        .padding(.vertical, 20)
        .tvFocusSection()
        #else
        self
        #endif
    }
}
