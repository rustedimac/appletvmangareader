import SwiftUI
import MangaCore

// Series counts in the Library (`LibraryStatsStore`): under server names
// and on category buttons. Every view here shows nothing until the counts
// arrive, and nothing for a count the server can't give, so the Library
// never waits on them.

extension AppModel {
    /// "Kavita · 128 series" on the server's card, whose buttons are the
    /// libraries (the kind alone until counts load).
    func serverCaption(_ server: ServerConfig) -> String {
        [server.kind.displayName, libraryStats(for: server)?.totalSeries.map(LibraryStats.seriesLabel)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The stats line on a server's page, under its name on tvOS and at the
/// top on iPhone and iPad: "128 series · 3 libraries".
struct ServerStatsLine: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig

    var body: some View {
        if let line = model.libraryStats(for: server)?.summary(for: server.kind) {
            Text(line)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("library.stats")
        }
    }
}

/// A category button's label: its name, then how many series it holds.
struct CategoryButtonLabel: View {
    let name: String
    let count: Int?
    let isSelected: Bool
    #if os(tvOS)
    /// The chip button's focus (the nearest focusable ancestor).
    @Environment(\.isFocused) private var isFocused
    @NeedsReadablePlates private var readable
    #endif

    var body: some View {
        content
            .modifier(FocusedChipText(isFocused: tvFocused))
    }

    private var tvFocused: Bool {
        #if os(tvOS)
        isFocused
        #else
        false
        #endif
    }

    private var content: some View {
        HStack(alignment: .firstTextBaseline, spacing: platformValue(tv: 12, touch: Space.xs)) {
            Text(name)
                .fontWeight(isSelected ? .bold : .regular)
            if let count {
                Text(LibraryStats.grouped(count))
                    .textStyle(.caption)
                    .monospacedDigit()
                    .foregroundStyle(countStyle)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { "\(name), \(LibraryStats.seriesLabel($0))" } ?? name)
    }

    /// On tvOS the open chip is a system button tinted with the accent
    /// (`controlSelected`), and a tinted button keeps its label white when
    /// focus turns its platter white: "All Series 90" vanished. A focused
    /// chip draws its label black, like every other focused platter.
    private struct FocusedChipText: ViewModifier {
        let isFocused: Bool

        @ViewBuilder func body(content: Content) -> some View {
            if isFocused {
                content.foregroundStyle(Color.black)
            } else {
                content
            }
        }
    }

    /// Secondary beside the name; on iPhone/iPad's filled selected chip the
    /// chip's own white, since a dimmed white count was hard to read on
    /// the accent fill.
    private var countStyle: HierarchicalShapeStyle {
        #if os(tvOS)
        isSelected && readable ? .primary : .secondary
        #else
        isSelected ? .primary : .secondary
        #endif
    }
}
