import SwiftUI
import MangaCore

// tvOS-only SwiftUI modifiers under names that also compile on iPhone/iPad.
// On tvOS they forward to the real modifier. On iOS focus sections and the
// remote's Menu/Back and arrow commands don't exist; touch screens get their
// own controls (close buttons, swipes, tap zones), so these are no-ops there.

#if os(tvOS)
typealias RemoteMoveDirection = MoveCommandDirection
#else
enum RemoteMoveDirection { case up, down, left, right }
#endif

extension View {
    /// `focusSection()` on tvOS; nothing on iOS.
    @ViewBuilder func tvFocusSection() -> some View {
        #if os(tvOS)
        focusSection()
        #else
        self
        #endif
    }

    /// `focusable()` on tvOS, where the remote moves focus; nothing on iOS,
    /// where a focusable reader view became the keyboard's first responder
    /// and brought up the on-screen keyboard when a pop-up menu opened.
    @ViewBuilder func tvFocusable() -> some View {
        #if os(tvOS)
        focusable()
        #else
        self
        #endif
    }

    /// `onExitCommand` (remote Menu/Back) on tvOS; nothing on iOS.
    @ViewBuilder func onRemoteExit(perform action: (() -> Void)?) -> some View {
        #if os(tvOS)
        onExitCommand(perform: action)
        #else
        self
        #endif
    }

    /// `onMoveCommand` (remote arrows) on tvOS; nothing on iOS.
    @ViewBuilder func onRemoteMove(perform action: ((RemoteMoveDirection) -> Void)?) -> some View {
        #if os(tvOS)
        onMoveCommand(perform: action)
        #else
        self
        #endif
    }
}

enum Platform {
    #if os(tvOS)
    static let isTV = true
    #else
    static let isTV = false
    #endif

    /// "Apple TV", "iPhone" or "iPad", for text like "kept on this iPhone".
    static var deviceName: String {
        #if os(tvOS)
        "Apple TV"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// iPhone only: an iPad app that supports Split View can't lock its
    /// orientation, so the reader's Orientation setting isn't offered there.
    static var canLockOrientation: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    /// How to retry a page that didn't load.
    static var retryHint: String { isTV ? "Press Select to retry" : "Tap to retry" }
}

extension View {
    /// The lifting focus card on tvOS; a plain press-dims button on iOS.
    @ViewBuilder func posterButtonStyle() -> some View {
        #if os(tvOS)
        buttonStyle(.card)
        #else
        buttonStyle(PressDimButtonStyle())
        #endif
    }
}

/// Touch feedback for tiles: dims and shrinks slightly while pressed. On
/// iPad the pointer lifts the tile, as system buttons react to it (HIG
/// "Pointing devices"; docs/HIG_AUDIT.md I3).
struct PressDimButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            #if os(iOS)
            .hoverEffect(.lift)
            #endif
    }
}

// MARK: Poster sizes per platform


extension GridDensity {
    /// Poster width on this device. tvOS uses MangaCore's 1080p values
    /// unchanged; iPhone and iPad scale them to a hand-held screen (iPad a
    /// bit larger), see docs/IOS.md §4.
    var points: CGFloat {
        #if os(tvOS)
        CGFloat(posterWidth)
        #else
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        switch self {
        // The list has no grid; shelves on Home keep the standard size.
        case .list, .standard: return pad ? 150 : 100
        case .large: return pad ? 190 : 150
        }
        #endif
    }

    /// Gap between posters on this device.
    var spacingPoints: CGFloat {
        #if os(tvOS)
        CGFloat(spacing)
        #else
        switch self {
        case .list, .standard: return 12
        case .large: return 16
        }
        #endif
    }
}

/// A spacing that differs between the 1080p TV canvas and a hand-held
/// screen, for places that don't use a design token.
func platformValue(tv: CGFloat, touch: CGFloat) -> CGFloat {
    #if os(tvOS)
    tv
    #else
    touch
    #endif
}

extension View {
    /// The top bar of a browse screen on iPhone and iPad (Home, Library, a
    /// server's library, Favorites, Bookmarks, Search): the title bold at
    /// the leading edge of the bar row itself (next to the back button on
    /// a pushed page) and the screen's actions as icon buttons on the same
    /// row, trailing. No large title band above the content, the same bar
    /// height on every tab, and it stays pinned while scrolling. When the
    /// iPad top tab bar or sidebar already names the screen, a tab's own
    /// title is left out (`titled` false); a server's library and pushed
    /// pages pass `titled: true`, their title adds information. tvOS tabs
    /// have no title (the tab bar names the screen) and no actions here.
    /// `actionCount` is how many icons `actions` puts in the bar, so a
    /// drawn title (`titled`) gets the room the icons leave it.
    @ViewBuilder func browseBar<Actions: View>(_ title: String, titled: Bool = false, actionCount: Int = 0,
                                               @ViewBuilder actions: () -> Actions) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(BrowseBar(title: title, alwaysTitled: titled, actionCount: actionCount, actions: actions()))
        #endif
    }

    /// A browse bar without actions.
    func browseBar(_ title: String, titled: Bool = false) -> some View {
        browseBar(title, titled: titled) { EmptyView() }
    }

    /// A tab's root with a standard large title (Settings): no title when
    /// the iPad top tab bar or sidebar already names the screen.
    @ViewBuilder func tabRootTitle() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(TabRootTitle())
        #endif
    }
}

#if os(iOS)
private struct BrowseBar<Actions: View>: ViewModifier {
    @Environment(\.tabBarNamesScreen) private var tabBarNamesScreen
    @Environment(\.horizontalSizeClass) private var sizeClass
    let title: String
    let alwaysTitled: Bool
    let actionCount: Int
    let actions: Actions
    /// The screen's width, which the bar spans (beside the iPad sidebar,
    /// the detail column's).
    @State private var barWidth: CGFloat = 0

    func body(content: Content) -> some View {
        if tabBarNamesScreen && !alwaysTitled {
            // The title stays the page's name (back buttons, VoiceOver)
            // but isn't drawn: the highlighted tab already says it.
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(removing: .title)
                .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { actions } }
        } else if alwaysTitled {
            // A pushed page (a server's library): the title is drawn as the
            // bar's leading item, after the back button, on the icons' row.
            // `.inlineLarge` put it on a second row under the back button
            // on iOS 18 (the band this bar removes).
            let room = BrowseBarMetrics.titleRoom(barWidth: barWidth, sizeClass: sizeClass,
                                                  actionCount: actionCount, besideTabBar: tabBarNamesScreen)
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(removing: .title)
                .toolbar {
                    BarTitle(title: title, room: room)
                    ToolbarItemGroup(placement: .topBarTrailing) { actions }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        } else {
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inlineLarge)
                .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { actions } }
        }
    }
}

/// Before iOS 26, `.toolbar(removing: .title)` left the system's centered
/// inline title drawn on a pushed page, so the name showed twice (CI,
/// iOS 18). An empty principal item takes the title's place in the bar;
/// `navigationTitle` still names the page for Back and VoiceOver.
private struct HiddenSystemTitle: View {
    var body: some View {
        Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
    }
}

/// How much of a browse bar's row a drawn title may take.
enum BrowseBarMetrics {
    /// One icon in the bar's trailing group, with its share of the group's
    /// padding (iOS 26 glass group: 55–57 pt each on iPhone and iPad).
    static let actionWidth: CGFloat = 58
    /// The iPad top tab bar, centered in the row (481 pt on iOS 27).
    static let topTabBarWidth: CGFloat = 500
    /// Beside the top tab bar a title is never held under this (it was a
    /// fixed width before the bar's room was measured).
    static let minBesideTabBar: CGFloat = 150

    /// The width left for the title after the back button and `actionCount`
    /// trailing icons, with a gap on each side of the title; beside the
    /// iPad top tab bar, at most the room to its leading side (at 220 pt
    /// on a 1032 pt bar a long name made the toolbar move the title itself
    /// into its overflow menu). Zero before the bar's width is known.
    static func titleRoom(barWidth: CGFloat, sizeClass: UserInterfaceSizeClass?, actionCount: Int,
                          besideTabBar: Bool = false) -> CGFloat {
        guard barWidth > 0 else { return 0 }
        let margin = Layout.contentMargin(width: barWidth, sizeClass: sizeClass)
        let leading = margin + Size.minTarget + Space.m
        let trailing = margin + (actionCount > 0 ? CGFloat(actionCount) * actionWidth + Space.m : 0)
        let room = max(0, barWidth - leading - trailing)
        guard besideTabBar else { return room }
        let besideBar = (barWidth - topTabBarWidth) / 2 - leading - Space.m
        return min(room, max(minBesideTabBar, besideBar))
    }

    /// A title's width in the bar's font (bold `.title3`), rounded up.
    static func textWidth(_ title: String) -> CGFloat {
        let base = UIFont.preferredFont(forTextStyle: .title3)
        let font = UIFont(descriptor: base.fontDescriptor.withSymbolicTraits(.traitBold) ?? base.fontDescriptor,
                          size: base.pointSize)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width) + 1
    }
}

/// A page's title as the bar's leading item: bold, one line, truncated
/// with "…" before the trailing icons give way. No glass platter behind
/// it on iOS 26 and later (it's a title, not a button).
private struct BarTitle: ToolbarContent {
    let title: String
    /// The width the bar leaves it (`BrowseBarMetrics.titleRoom`), zero
    /// while unknown.
    let room: CGFloat

    var body: some ToolbarContent {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading) { label }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { label }
            ToolbarItem(placement: .principal) { HiddenSystemTitle() }
        }
        #else
        ToolbarItem(placement: .topBarLeading) { label }
        ToolbarItem(placement: .principal) { HiddenSystemTitle() }
        #endif
    }

    @ViewBuilder
    private var label: some View {
        let text = Text(title)
            .font(.title3.bold())
            .lineLimit(1)
            .truncationMode(.tail)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("browseBar.title")
        // The toolbar offers a leading item next to no width unless it asks
        // for one ("Demo Kavita" showed as "D…" even with no icons beside
        // it, iOS 26 and 27): the title asks for its text's width, up to
        // the room the bar leaves it.
        let width = BrowseBarMetrics.textWidth(title)
        let cap = room > 0 ? room : BrowseBarMetrics.minBesideTabBar
        text.frame(width: min(width, cap), alignment: .leading)
    }
}

private struct TabRootTitle: ViewModifier {
    @Environment(\.tabBarNamesScreen) private var tabBarNamesScreen

    func body(content: Content) -> some View {
        // Read by `SettingsPage`, whose own title mode would win over one
        // set here.
        content.environment(\.hidesTabRootTitle, tabBarNamesScreen)
    }
}
#endif
