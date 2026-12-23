import SwiftUI

/// The fold of an iPhone that opens (iPhone Duo), while the app is on the
/// open screen: down the middle when it's held wide, across it when it's
/// held tall. Nil on every other screen, the closed one included, and in half
/// of Split View.
///
/// Read `FoldLine.current` from a view's body: it is observed, so the view
/// follows as the phone folds, turns or bends. The open screen says it is a
/// phone, so sizes and layouts ask for the fold, not the device.
struct FoldLine: Equatable, Sendable {
    /// Runs top to bottom: the screen has a left half and a right half.
    var isVertical: Bool
    /// The phone is partly folded, like a book held open.
    var isBent: Bool
    /// From the fold to each side's safe area.
    var leadingWidth: CGFloat
    var trailingWidth: CGFloat
    /// The side bar's room, past the trailing safe area.
    var trailingInset: CGFloat

    static var current: FoldLine? { FoldState.shared.line }

    /// Between two panes that meet at the fold: as wide as the bend.
    static let paneGap: CGFloat = 40

    /// Clear space between two pages that meet at the fold: only while
    /// it's bent, so no art slides into the bend.
    var pageGap: Double { isBent ? 24 : 0 }

    /// Held wide: the half the reader's bars and options are on, under one
    /// thumb. Nil without a fold down the middle.
    static var controlsHalf: HorizontalEdge? {
        guard current?.isVertical == true else { return nil }
        return leftHanded ? .leading : .trailing
    }

    /// Held wide and bent: the half the notices over the tabs are on, away
    /// from the side bar, where iOS puts On Deck. Flat, both sit in the middle.
    static var tabsHalf: HorizontalEdge? { current?.isVertical == true && current?.isBent == true ? .leading : nil }

    /// Bent like a book: the vertical reader's strip leaves the bend for the
    /// half without the bars. Nil while flat, where it runs down the middle.
    static var bentStripHalf: HorizontalEdge? {
        guard current?.isBent == true, let controlsHalf else { return nil }
        return controlsHalf == .leading ? .trailing : .leading
    }

    /// All Readers > Left-handed in Default Reader Settings, kept on this device.
    static var leftHanded: Bool {
        get { FoldState.shared.leftHanded }
        set { FoldState.shared.leftHanded = newValue }
    }
}

@Observable
private final class FoldState {
    static let shared = FoldState()
    var line: FoldLine?
    var leftHanded = UserDefaults.standard.bool(forKey: "reader.leftHanded") {
        didSet { UserDefaults.standard.set(leftHanded, forKey: "reader.leftHanded") }
    }
}

extension View {
    /// Keeps `FoldLine.current` up to date. Once, around the app's root.
    func tracksFoldLine() -> some View {
        #if os(iOS)
        onGeometryChange(for: FoldLine?.self) { FoldLine(in: $0) } action: { FoldState.shared.line = $0 }
        #else
        self
        #endif
    }

    /// Keeps a layer as wide as the window on one half of an open folding
    /// iPhone held wide; the whole width everywhere else (nil). Layers keep
    /// a 16 pt margin of their own; the bend takes 20 pt, so 4 more there.
    func onFoldHalf(_ half: HorizontalEdge?) -> some View {
        let bend: CGFloat = FoldLine.current?.isBent == true ? 4 : 0
        return padding(.leading, half == .trailing ? (FoldLine.current?.leadingWidth ?? 0) + bend : 0)
            .padding(.trailing, half == .leading ? (FoldLine.current?.trailingWidth ?? 0) + bend : 0)
    }

    /// What floats over the tabs keeps to `FoldLine.tabsHalf`. With its own
    /// 16 pt at the sides it starts on the page's content line, 20 pt past
    /// the mirrored side bar (`Layout.mirroredInset`).
    func onTabsHalf() -> some View {
        padding(.leading, FoldLine.tabsHalf == nil ? 0 : (FoldLine.current?.trailingInset ?? 0) + Space.xs)
            .onFoldHalf(FoldLine.tabsHalf)
    }
}

/// A row that can run the other way round, so what is at its outer end
/// stays under the thumb on either half (`FoldLine.controlsHalf`).
struct MirroredRow<Content: View>: View {
    let isMirrored: Bool
    var spacing: CGFloat = 0
    @ViewBuilder let content: Content

    var body: some View {
        if isMirrored {
            HStack(spacing: spacing) {
                Group(subviews: content) { subviews in ForEach(Array(subviews.reversed())) { $0 } }
            }
        } else {
            HStack(spacing: spacing) { content }
        }
    }
}

#if os(iOS)
private extension FoldLine {
    init?(in proxy: GeometryProxy) {
        // The window's middle, measured like the regions: from the safe
        // area's corner, not the window's.
        let insets = proxy.safeAreaInsets
        let middle = CGPoint(x: (proxy.size.width + insets.trailing - insets.leading) / 2,
                             y: (proxy.size.height + insets.bottom - insets.top) / 2)
        leadingWidth = middle.x
        trailingWidth = proxy.size.width - middle.x
        trailingInset = insets.trailing
        if let bent = UITestingSeed.foldIsBent {
            isVertical = proxy.size.width > proxy.size.height
            isBent = bent
            return
        }
        guard #available(iOS 27.1, *),
              // Flat, the fold is still there but not active. In half of
              // Split View it runs along the window's edge: no fold for us.
              let fold = proxy.reservedRegions(kind: .division, options: [.includeInactive])
                  .first(where: { $0.frame.contains(middle) })
        else { return nil }
        isVertical = fold.frame.height > fold.frame.width
        isBent = fold.isActive
    }
}
#endif
