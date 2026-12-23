import SwiftUI

// Every sort in the app reads the same way (docs/DESIGN_GUIDE.md, "Sort
// menus"): the menu lists plain fields (Title, Author, Date Added), and one
// button switches the order of the picked one (John, 2026-12-21).

/// Switches a sort's order. It names the order in use ("Newest First"),
/// with an arrow.
struct SortOrderButton: View {
    let title: String
    let ascending: Bool
    let identifier: String
    let flip: () -> Void

    var body: some View {
        Button(action: flip) {
            Label(title, panelImage: ascending ? "arrow.up" : "arrow.down")
                .lineLimit(1) // full-text: fixed label
        }
        .accessibilityIdentifier(identifier)
        .accessibilityValue(ascending ? "ascending" : "descending")
    }
}

/// The inside of a sort menu: the fields, one ticked. iPhone and iPad have
/// the order button under them, which leaves the menu open; Apple TV has it
/// beside the menu.
struct SortMenuItems<Field: Hashable>: View {
    let fields: [Field]
    let title: (Field) -> String
    let selected: Field
    /// The order in use; nil for one without an order (Random).
    let order: String?
    let ascending: Bool
    /// The menu's identifier; the order button's adds ".direction".
    let identifier: String
    let pick: (Field) -> Void
    let flip: () -> Void

    var body: some View {
        Picker("Sort", selection: Binding(get: { selected }, set: pick)) {
            ForEach(fields, id: \.self) { Text(title($0)).tag($0) }
        }
        .pickerStyle(.inline)
        #if os(iOS)
        if let order {
            SortOrderButton(title: order, ascending: ascending, identifier: "\(identifier).direction", flip: flip)
                .menuActionDismissBehavior(.disabled)
        }
        #endif
    }
}

#if os(iOS)
/// A "Sort By" group's header, with the order button at its trailing end.
/// As tall without the button (Random), so the rows never move.
struct SortByHeader: View {
    let order: String?
    let ascending: Bool
    let identifier: String
    let flip: () -> Void

    var body: some View {
        HStack(spacing: Space.m) {
            SettingsHeader("Sort By")
            Spacer(minLength: 0)
            if let order {
                SortOrderButton(title: order, ascending: ascending, identifier: identifier, flip: flip)
                    .font(AppFont.ui(.footnote, weight: .semibold))
                    .buttonStyle(.borderless)
                    .textCase(nil)
            }
        }
        .frame(minHeight: Size.minTarget)
    }
}
#else
/// Apple TV's sort row above a grid (Favorites, a list): the Sort menu, the
/// order button (not for Random) and Shuffle, which switches to Random and
/// deals a new order each press.
struct SortBar<Items: View>: View {
    let title: String
    let value: String
    let order: String?
    let ascending: Bool
    let seed: UInt64?
    /// "favorites" or "list": the start of the controls' identifiers.
    let prefix: String
    let flip: () -> Void
    let shuffle: () -> Void
    @ViewBuilder let items: Items

    var body: some View {
        HStack(spacing: Space.l) {
            Menu {
                items
            } label: {
                Label("Sort: \(title)", panelImage: "arrow.up.arrow.down")
                    .lineLimit(1) // full-text: fixed label
            }
            .accessibilityIdentifier("\(prefix).sort.menu")
            .accessibilityValue(value)
            if let order {
                SortOrderButton(title: order, ascending: ascending,
                                identifier: "\(prefix).sort.direction", flip: flip)
            }
            Button(action: shuffle) {
                Label("Shuffle", panelImage: "shuffle")
                    .lineLimit(1) // full-text: fixed label
            }
            .accessibilityIdentifier("\(prefix).shuffle")
            .accessibilityValue(seed.map(String.init) ?? "")
            Spacer(minLength: 0)
        }
        .font(AppFont.ui(.callout))
        .padding(.vertical, 20)
        .tvFocusSection()
    }
}
#endif
