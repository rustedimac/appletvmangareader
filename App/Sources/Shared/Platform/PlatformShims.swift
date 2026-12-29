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

    /// The way out of a full-screen cover that isn't a reader (a Top Shelf
    /// link's PIN, loading or error screen): Menu on tvOS; on iPhone, iPad
    /// and Mac, which have no Menu button, a ✕ at the top leading corner
    /// and Escape (`modalCloseButton`, CloseGestures.swift). Nil: nothing.
    @ViewBuilder func modalExit(identifier: String, perform action: (() -> Void)?) -> some View {
        if let action {
            #if os(tvOS)
            onExitCommand(perform: action)
            #else
            modalCloseButton(identifier: identifier, perform: action)
            #endif
        } else {
            self
        }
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

    /// "Apple TV", "iPhone", "iPad" or "Mac", for text like "kept on this iPhone".
    static var deviceName: String { DeviceName.current }

    /// iPad (Apple Pencil settings). False on iPhone, Mac and Apple TV.
    static var isPad: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    #if targetEnvironment(macCatalyst)
    static let isMac = true
    #else
    static let isMac = false
    #endif

    /// The Mac names the group for what it does: it reads Korean as well.
    static let lookUpGroup = isMac ? "Look Up" : "Japanese Look Up"

    /// iPad-size layout: covers, menus and columns. The Mac shares it.
    static var isPadOrMac: Bool { isPad || isMac }

    /// iPhone only: an iPad app that supports Split View can't lock its
    /// orientation, so the reader's Orientation setting isn't offered there,
    /// nor on an iPhone's open folding screen, which ignores the lock.
    static var canLockOrientation: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone && FoldLine.current == nil
        #else
        false
        #endif
    }

    /// VoiceOver hint for a page that didn't load. Apple TV only: the
    /// focused Try Again pill takes Select there. Touch screens have a real
    /// Try Again button instead (one way to retry, John 2026-12-05).
    static var retryHint: String { isTV ? "Press Select to retry" : "" }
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

extension View {
    /// How a control answers a press: one dim that fades on the Mac; `touch`,
    /// each control's own, at once where a finger covers it.
    func pressDim(_ pressed: Bool, touch: Double = 0.6) -> some View {
        #if targetEnvironment(macCatalyst)
        animation(.easeOut(duration: 0.12)) { $0.opacity(pressed ? 0.6 : 1) }
        #else
        opacity(pressed ? touch : 1)
        #endif
    }

    /// A menu's items on the Mac: Apple's symbols in the text's colour, as the
    /// app's own icons are there, not in the accent.
    func menuInk() -> some View {
        #if targetEnvironment(macCatalyst)
        tint(.primary)
        #else
        self
        #endif
    }

    /// The Mac: a faint fill while the pointer is over it (`HoverFill`), `past`
    /// its sides so a row's text doesn't touch the fill's edge.
    /// `edge`: a selected cover's plate instead.
    func hoverFill(_ shape: some Shape = RoundedRectangle(cornerRadius: Radius.small), past: CGFloat = 0, edge: EdgeInsets? = nil) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(HoverFill(shape: shape, edge: edge ?? EdgeInsets(top: 0, leading: -past, bottom: 0, trailing: -past)))
        #else
        self
        #endif
    }
}

/// Touch feedback for tiles: dims and shrinks slightly while pressed. On
/// iPad the pointer lifts the tile, as system buttons react to it (HIG
/// "Pointing devices"; docs/HIG_AUDIT.md I3); on the Mac it tints it.
struct PressDimButtonStyle: ButtonStyle {
    /// How far the Mac's tint reaches past the sides.
    var past: CGFloat = Space.xs
    /// Off where the whole row has it, with what stands beside the button.
    var fills = true

    func makeBody(configuration: Configuration) -> some View {
        Group { if fills { configuration.label.hoverFill(past: past) } else { configuration.label } }
            .pressDim(configuration.isPressed, touch: 0.7)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            #if os(iOS) && !targetEnvironment(macCatalyst)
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
        // An iPhone's open folding screen has room for the iPad's sizes.
        let pad = Platform.isPadOrMac || FoldLine.current != nil
        switch self {
        // The list has no grid; shelves on Home keep the standard size.
        case .list, .standard: return pad ? 150 : 100
        case .large: return pad ? 190 : 150
        }
        #endif
    }

    /// Poster width in a window: on a large canvas (`LargeCanvas`, a 13-inch
    /// iPad or an iPad mini in landscape) the default Grid steps up to
    /// `LargeCanvas.gridPosterWidth`, so it reads in proportion to the
    /// larger text there (John, 2026-12-02: "bigger posters only"). A
    /// Large Grid someone picked stays as it is; so do iPhones and an iPad
    /// mini in portrait.
    func points(largeCanvas: Bool) -> CGFloat {
        #if os(tvOS)
        points
        #else
        largeCanvas && self != .large ? max(points, LargeCanvas.gridPosterWidth) : points
        #endif
    }

    /// The size posters are drawn at: Large at the accessibility text
    /// sizes on iPhone and iPad, where a title under a smaller cover breaks
    /// after five letters.
    func fitting(_ textSize: DynamicTypeSize) -> GridDensity { textSize.stacksRows ? .large : self }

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
    /// drawn title (`titled`) gets the room the icons leave it; 0 or 1
    /// draws the one action as the system's own round bar button, so pass
    /// the real count whenever there can be two or more.
    /// `showsActions` false leaves the trailing item out: iOS 26 draws an
    /// empty glass circle for an item with nothing in it (Library and
    /// Search, 2026-12-01), so a screen whose actions can all be hidden
    /// says when.
    /// `showsMark` draws the ato。 mark in the title's place (Home: the
    /// mockup's tab rule, the top row never repeats the tab's name); tab
    /// roots only, it ignores `titled`'s small-title style.
    /// `largeTitle` gives a `titled` page a tab root's title (a library the
    /// Mac's sidebar opens).
    @ViewBuilder func browseBar<Actions: View>(_ title: String, titled: Bool = false, actionCount: Int = 0,
                                               showsTitle: Bool = true, showsActions: Bool = true,
                                               showsMark: Bool = false, largeTitle: Bool = false,
                                               @ViewBuilder actions: () -> Actions) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(BrowseBar(title: title, alwaysTitled: titled, actionCount: actionCount,
                           showsActions: showsActions, actions: actions(), center: Optional<EmptyView>.none,
                           showsTitle: showsTitle, showsMark: showsMark, largeTitle: largeTitle))
        #endif
    }

    /// A browse bar with `center` in the middle of its row (Collection's
    /// sections on iPad, where the floating tab menu leaves the top free).
    /// With an `actionCount` of 0 there is no trailing item. The title keeps
    /// the default text size at most: on iPhone it shares the row with Sort
    /// and the section button, and iOS drops what doesn't fit.
    @ViewBuilder func browseBar<Center: View, Actions: View>(_ title: String, center: Center?, actionCount: Int,
                                                             @ViewBuilder actions: () -> Actions) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(BrowseBar(title: title, alwaysTitled: false, actionCount: actionCount, showsActions: actionCount > 0,
                           actions: actions(), center: center, largestTitleSize: .large))
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// A page inside the Mac's Settings: the window's own title, a small arrow
    /// before it.
    func macSettingsTitle(_ title: String) -> some View { modifier(MacSettingsTitle(title: title)) }
    #endif

    /// A browse bar without actions: no trailing item at all.
    func browseBar(_ title: String, titled: Bool = false) -> some View {
        browseBar(title, titled: titled, showsActions: false) { EmptyView() }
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

#if targetEnvironment(macCatalyst)
private struct MacSettingsTitle: ViewModifier {
    let title: String
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .modifier(BrowseBar(title: title, alwaysTitled: true, actionCount: 0, showsActions: false, actions: EmptyView(),
                                center: Optional<EmptyView>.none, largeTitle: true, goBack: { MacServerSettings.shared.leave { dismiss() } }))
            .navigationBarBackButtonHidden()
    }
}
#endif

#if os(iOS)
private struct BrowseBar<Actions: View, Center: View>: ViewModifier {
    @Environment(\.tabBarNamesScreen) private var tabBarNamesScreen
    @Environment(\.horizontalSizeClass) private var sizeClass
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSearch) private var givenSearch
    @State private var ownSearch = MacSearch()
    @Environment(\.macNamesListsInSidebar) private var isMainWindow
    /// Every page of the main window has one; Settings has none.
    private var macSearch: MacSearch? { givenSearch ?? (isMainWindow ? ownSearch : nil) }
    @Environment(\.macDetails) private var macDetails
    @Environment(\.macLayout) private var macLayout
    @Environment(\.macBarIsPages) private var macBarIsPages
    #endif
    let title: String
    let alwaysTitled: Bool
    let actionCount: Int
    let showsActions: Bool
    let actions: Actions
    /// In the middle of the bar's row, or nil.
    let center: Center?
    /// Off while the page selects: its own principal item (the count,
    /// `selectionTopBar`) takes the title's place.
    var showsTitle = true
    var showsMark = false
    var largeTitle = false
    /// A small arrow before the title instead of the bar's Back (`macSettingsTitle`).
    var goBack: (() -> Void)?
    var largestTitleSize: DynamicTypeSize = .accessibility5
    /// The screen's width, which the bar spans.
    @State private var barWidth: CGFloat = 0

    /// Every page of the Mac's main window has its title large, also beside Back.
    private var hasLargeTitle: Bool {
        #if targetEnvironment(macCatalyst)
        largeTitle || !alwaysTitled || isMainWindow
        #else
        largeTitle || !alwaysTitled
        #endif
    }

    /// Less room for the title beside the Mac's Search button.
    private var titleBarWidth: CGFloat {
        #if targetEnvironment(macCatalyst)
        guard macSearch != nil else { return barWidth }
        return BrowseBarMetrics.macTitleBar(barWidth, field: fieldWidth, layout: macLayout, details: macDetails)
        #else
        return barWidth
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// Nil: an icon that opens the field.
    private var fieldWidth: CGFloat? {
        let actions = showsActions ? max(1, actionCount) : 0
        let room = BrowseBarMetrics.titleRoom(barWidth: BrowseBarMetrics.macTitleBar(barWidth, field: 0, layout: macLayout, details: macDetails),
                                              sizeClass: sizeClass, actionCount: actions, hasBack: !(largeTitle || !alwaysTitled))
            - BrowseBarMetrics.textWidth(title, large: hasLargeTitle)
        return room >= MacSearchField.leastWidth ? min(MacSearchField.fullWidth, room) : nil
    }
    #endif

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        if let macSearch {
            bar(content.modifier(MacSearchHost(search: macSearch)).environment(\.macFieldWidth, fieldWidth))
        } else {
            bar(content)
        }
        #else
        bar(content)
        #endif
    }

    @ViewBuilder private func bar(_ content: some View) -> some View {
        if tabBarNamesScreen && !alwaysTitled {
            // The title stays the page's name (back buttons, VoiceOver)
            // but isn't drawn: the highlighted tab already says it.
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(removing: .title)
                .toolbar {
                    if showsActions {
                        ToolbarItem(placement: .topBarTrailing) { BarActionGroup(actions: actions, isSingle: actionCount <= 1) }
                    }
                }
        } else {
            // The title is the bar's leading item, on the icons' row. A
            // pushed page (a server's library) has it after the back button
            // (`.inlineLarge` put it on a second row under the back button
            // on iOS 18, the band this bar removes), as wide as the room
            // the bar leaves it. A tab root has it large and on the content
            // line: the system's own inline-large title sits at the bar's
            // margin, 38 pt from the window edge in every iPhone landscape
            // (content: 70 pt beside the Dynamic Island on iOS 27, 20 pt on an iPhone
            // SE) and 10 pt on an iPad mini in portrait (content: 20 pt).
            let room: CGFloat = alwaysTitled
                ? BrowseBarMetrics.titleRoom(barWidth: titleBarWidth, sizeClass: sizeClass,
                                             actionCount: actionCount, besideTabBar: tabBarNamesScreen,
                                             hasBack: !(Platform.isMac && largeTitle))
                : .infinity
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                // A center item takes the system title's place itself;
                // removing the title removed the center item with it.
                .modifier(RemovesSystemTitle(active: center == nil && showsTitle))
                .toolbar {
                    // iPad shell: a screen with its sections in the bar
                    // (Collection) draws no title; the sections and the
                    // highlighted tab in the menu name it (the mockup's
                    // tab rule: the top row never repeats the tab's name).
                    if showsTitle, center == nil || !Layout.usesIPadShell(sizeClass: sizeClass) {
                        BarTitle(title: title, isLarge: hasLargeTitle, room: room, showsMark: showsMark,
                                 goBack: goBack, largestSize: largestTitleSize)
                    }
                    if let center {
                        ToolbarItem(placement: .principal) { center }
                    }
                    #if targetEnvironment(macCatalyst)
                    if showsActions, macSearch == nil || fieldWidth != nil || macSearch?.isOpen == false && macSearch?.text.isEmpty == true {
                        MacBarItem(isOff: macSearch?.showsAll == true) { actions }
                    }
                    #else
                    if showsActions {
                        ToolbarItem(placement: .topBarTrailing) { BarActionGroup(actions: actions, isSingle: actionCount <= 1) }
                    }
                    #endif
                    #if targetEnvironment(macCatalyst)
                    if !macBarIsPages, macSearch != nil { MacSearchItem(search: macSearch, width: fieldWidth, details: macDetails, layout: macLayout) }
                    #endif
                }
                .onGeometryChange(for: CGFloat.self) { BrowseBarMetrics.barWidth($0) } action: { barWidth = $0 }
                #if targetEnvironment(macCatalyst)
                .background { MacBarPlace().accessibilityHidden(true) }
                #endif
        }
    }
}

/// `.toolbar(removing: .title)` when `active`. One view either way, so a
/// page that turns it off (selecting) keeps its state and scroll.
private struct RemovesSystemTitle: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content.toolbar(removing: active ? .title : nil)
    }
}

/// A browse bar's icons as one item: 44 pt targets side by side with no
/// gap, in one glass capsule on iOS 26, much tighter than the system's
/// own group (John, 2026-11-30: give the title the room).
///
/// One icon is left to the system, so it is the same round glass button
/// as a pushed page's own bar button (the series page's Download): the
/// group's 44 pt frame inside the system's item padding drew a wider pill
/// (Collection's Downloads, John 2026-12-01).
struct BarActionGroup<Actions: View>: View {
    let actions: Actions
    let isSingle: Bool

    var body: some View {
        if isSingle {
            actions
                .labelStyle(.iconOnly)
        } else {
            HStack(spacing: 0) { actions }
                .labelStyle(.iconOnly)
                .menuStyle(.button)
                .buttonStyle(BarIconButtonStyle())
        }
    }
}

/// An icon in `BarActionGroup`: the whole 44 pt square takes the touch.
/// Primary on the glass bar, like the system's bar buttons.
private struct BarIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .imageScale(.large)
            .foregroundStyle(.primary)
            .frame(minWidth: BrowseBarMetrics.actionWidth, minHeight: BrowseBarMetrics.actionWidth)
            .contentShape(Rectangle())
            .hoverFill(Capsule()) // around a label too, as on Sort
            .pressDim(configuration.isPressed, touch: 0.4)
    }
}

/// How much of a browse bar's row a drawn title may take.
enum BrowseBarMetrics {
    /// One icon in the bar's trailing group (`BarActionGroup`): a finger's
    /// target, or a mouse's.
    static let actionWidth: CGFloat = Platform.isMac ? 36 : Size.minTarget
    /// The glass capsule around the group, past its icons on each side
    /// (measured 4–4.7 pt on iOS 27).
    static let groupInset: CGFloat = 5
    /// Kept clear between the title and the icons' group. With 10 pt the
    /// toolbar judged them too tight and moved the whole group into its
    /// own overflow menu (iPhone 17 Pro, long name).
    static let titleGap: CGFloat = Space.l + Space.xs
    /// The iPad top tab bar, centered in the row (481 pt on iOS 27; 490 pt
    /// with the Collection tab, so a long title beside a 500 pt estimate
    /// ended 17 pt from it and the toolbar moved it into its overflow).
    static let topTabBarWidth: CGFloat = 520
    /// Beside the top tab bar a title is never held under this (it was a
    /// fixed width before the bar's room was measured).
    static let minBesideTabBar: CGFloat = 150

    /// How far the bar's back button and trailing group sit from the
    /// screen's edges: the content margin on iPhone, 10 pt on iPad
    /// (measured, iOS 27).
    static func barEdge(width: CGFloat, sizeClass: UserInterfaceSizeClass?) -> CGFloat {
        sizeClass == .regular ? 10 : Layout.contentMargin(width: width, sizeClass: sizeClass)
    }

    /// The bar's width for `titleRoom`. On the Mac in 40 pt steps: each new
    /// one draws the page and its bar again, and a drag of the window's edge
    /// passes every width.
    nonisolated static func barWidth(_ geometry: GeometryProxy) -> CGFloat {
        let width = geometry.size.width
        #if targetEnvironment(macCatalyst)
        return (width / 40).rounded(.down) * 40
        #else
        return width
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// What the bar keeps between two of the title row's tiles (measured).
    static let macGap: CGFloat = 20

    /// What the Mac's own buttons leave of a page's bar.
    static func macTitleBar(_ barWidth: CGFloat, field: CGFloat?, layout: MacLayoutButton?, details: MacDetailsButton?) -> CGFloat {
        // The bar goes on over the details beside the page.
        let beside = details?.isOn == true ? details?.width ?? 0 : 0
        let button = details == nil ? 0 : actionWidth + macGap
        return max(0, barWidth + beside - (field ?? actionWidth) - macGap - button - (layout == nil ? 0 : 2 * actionWidth + macGap))
    }
    #endif

    /// The width left for the title after the back button and `actionCount`
    /// trailing icons, keeping `titleGap` clear of the icons' group; beside
    /// the iPad top tab bar, at most the room to its leading side (at 220 pt
    /// on a 1032 pt bar a long name made the toolbar move the title itself
    /// into its overflow menu). Zero before the bar's width is known.
    static func titleRoom(barWidth: CGFloat, sizeClass: UserInterfaceSizeClass?, actionCount: Int,
                          besideTabBar: Bool = false, hasBack: Bool = true) -> CGFloat {
        guard barWidth > 0 else { return 0 }
        let edge = barEdge(width: barWidth, sizeClass: sizeClass)
        let leading = hasBack ? edge + Size.minTarget + Space.m : Space.xl + Space.xs
        let group = CGFloat(actionCount) * actionWidth + 2 * groupInset
        let trailing = edge + (actionCount > 0 ? group + titleGap : 0)
        let room = max(0, barWidth - leading - trailing)
        guard besideTabBar else { return room }
        let besideBar = (barWidth - topTabBarWidth) / 2 - leading - titleGap
        return min(room, max(minBesideTabBar, besideBar))
    }

    /// A title's width in the bar's font (bold `.title3`, or a tab root's
    /// `large` one), rounded up.
    static func textWidth(_ title: String, large: Bool = false) -> CGFloat {
        BarTitleLabel.textWidth(title, style: large ? .largeTitle : .title3)
    }
}

/// A page's title as the bar's leading item: bold, one line. No glass
/// platter behind it (it's a title, not a button).
private struct BarTitle: ToolbarContent {
    let title: String
    let isLarge: Bool
    /// The width the bar leaves a pushed page's title
    /// (`BrowseBarMetrics.titleRoom`), zero while unknown; a tab root's
    /// title is one short word and is never capped (`.infinity`).
    let room: CGFloat
    var showsMark = false
    var goBack: (() -> Void)?
    let largestSize: DynamicTypeSize

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { label }
            .sharedBackgroundVisibility(.hidden)
    }

    private var label: some View {
        BarTitleLabel(title: title, isLarge: isLarge, room: room, showsMark: showsMark, goBack: goBack)
            .dynamicTypeSize(...largestSize)
    }
}

/// The title text in its bar slot. As wide as its text, up to `room`
/// (truncated with "…" past that): the toolbar otherwise offers a leading
/// item next to no width ("Demo Kavita" showed as "D…" even with no icons
/// beside it, iOS 26 and 27).
///
/// A title that starts the bar's row (a tab root's large title, or a
/// server's library as the Library tab's root) moves from where the bar
/// put it onto the content line (`Layout.contentLine(in:)`), so it starts exactly where
/// the posters, chips or cards below start, in every orientation. The move
/// is an offset, so the item keeps its width and the bar never re-lays it
/// out because of it (leading padding changed the width by a fraction of
/// a point, the bar moved the slot, and the two chased each other
/// forever). Where the bar put the item is read from UIKit
/// (`BarSlotProbe`): SwiftUI's global frames inside a toolbar item go
/// stale when UIKit moves the tab's views (a tab measured mid-transition
/// kept a title 36 pt off).
private struct BarTitleLabel: View {
    let title: String
    let isLarge: Bool
    let room: CGFloat
    var showsMark = false
    var goBack: (() -> Void)?
    @State private var shift: CGFloat = 0
    /// The Mac shows a page at once: its title waits for its place, a frame
    /// later, instead of jumping there.
    @State private var isPlaced = !Platform.isMac
    @State private var showsWhole = false
    @Environment(\.titleOnReadingColumn) private var onReadingColumn
    @Environment(\.isFoldHalf) private var isFoldHalf
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.colorScheme) private var colorScheme

    /// The mark's height: the mockup's 26 pt mark in its 34 pt bar row.
    private static let markHeight: CGFloat = 26

    var body: some View {
        if showsMark { placed(mark) } else if let goBack {
            placed(HStack(spacing: Space.s) {
                Button(action: goBack) {
                    Image(panelName: "chevron.left")
                        .foregroundStyle(.secondary)
                        .frame(width: Size.icon, height: Size.icon)
                        .contentShape(Rectangle())
                        .hoverFill(RoundedRectangle(cornerRadius: Radius.small))
                }
                .buttonStyle(.plain)
                .help("Back")
                .accessibilityLabel("Back")
                .accessibilityIdentifier("settings.back")
                text
            })
        } else { placed(text) }
    }

    /// The ato。 mark where the title would be, its "a" on the content
    /// line. The hidden title sets the row's height, so the bar row and
    /// the other tabs' titles line up exactly as before. VoiceOver says
    /// "Ato Reader, Home" (the app-name rule, then the screen). The mark
    /// stays 26 pt at every text size, like the logo elsewhere.
    private var mark: some View {
        let width = Self.markHeight * AtoMark.aspect
        return Text(title).font(Self.font(title, isLarge: true)).fixedSize().hidden()
            .frame(width: width)
            // The mark fills the title's slot (so VoiceOver and the bar
            // see a title-sized element); its width keeps it 26 pt tall,
            // centred on the row.
            .overlay(AtoMark(palette: colorScheme == .dark ? .dark : .light))
            .accessibilityElement()
            .accessibilityLabel(AppName.spoken)
            .accessibilityValue(title)
            .accessibilityAddTraits([.isHeader, .isStaticText])
            .accessibilityIdentifier("browseBar.title")
    }

    private var text: some View {
        let cap = room > 0 ? room : BrowseBarMetrics.minBesideTabBar
        let width = Self.textWidth(title, style: isLarge ? .largeTitle : .title3, at: textSize)
        return Text(title)
            .font(Self.font(title, isLarge: isLarge))
            .lineLimit(1) // full-text: a tap shows it whole
            .truncationMode(.tail) // full-text: a tap shows it whole
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("browseBar.title")
            .frame(width: min(width, cap), alignment: .leading)
            .frame(minHeight: Size.minTarget)
            // As tall as its text also in a lower bar, like Home's mark.
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .help(width > cap ? title : "")
            // Cut short: a tap shows the whole title, and only that (John,
            // 2026-12-24).
            .onTapGesture { if width > cap { showsWhole = true } }
            .popover(isPresented: $showsWhole, arrowEdge: .top) {
                Text(title)
                    .font(AppFont.ui(.headline))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 320, alignment: .leading)
                    .padding(Space.l)
                    .accessibilityIdentifier("browseBar.fullTitle")
                    .presentationCompactAdaptation(.popover)
            }
    }

    private func placed(_ label: some View) -> some View {
        // The probe is the background of the offset text, so it stays at
        // the slot itself: what it measures never depends on the shift
        // (measuring the moved text fed the shift back into itself until it
        // ran off the screen).
        label
            .opacity(isPlaced ? 1 : 0)
            .offset(x: shift)
            .background(BarSlotProbe(onReadingColumn: onReadingColumn, isFoldHalf: isFoldHalf) { needed in
                // The Mac's sidebar button can be before it, with the sidebar hidden.
                let target = Self.shift(needed: needed, isLarge: isLarge && !Platform.isMac)
                // Half a point of dead band: a re-measure that lands on the
                // same line changes nothing.
                if abs(target - shift) >= 0.5 { shift = target }
                isPlaced = true
            })
    }

    /// How far a title moves onto the content line, given how far the line
    /// is from where the bar put it (`needed`). A tab root's large title
    /// always sits on the line. Any other title (a server's library) moves
    /// only when it is the row's first item: as the Library tab's root
    /// (one server) the bar put it 10 pt from the edge, left of the posters
    /// below (John, 2026-12-01). After a back button it is already past the
    /// line and stays beside the button.
    /// The Mac's bar puts a first item 4 pt past the line instead; a back
    /// button puts it much farther.
    static func shift(needed: CGFloat, isLarge: Bool) -> CGFloat {
        isLarge || (Platform.isMac && needed > -Space.s) ? needed : max(0, needed)
    }

    /// A tab root's large title in the title face (DM Serif Display, or the
    /// UI font semibold for a CJK title); a pushed page's in the UI font, bold.
    static func font(_ title: String, isLarge: Bool) -> Font {
        isLarge ? AppFont.title(.largeTitle, for: title) : AppFont.ui(.title3, weight: .bold)
    }

    /// The width `font(_:isLarge:)` draws `title` at, at text size `size`
    /// (the device's when nil).
    static func textWidth(_ title: String, style: UIFont.TextStyle, at size: DynamicTypeSize? = nil) -> CGFloat {
        let isLarge = style == .largeTitle
        let traits = size.map { UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory($0)) }
        let font: UIFont
        if isLarge, AppFont.isLatin(title),
           let serif = UIFont(name: AppFont.faceName(.dmSerifDisplay, .regular), size: AppFont.pointSize(.largeTitle)) {
            font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: serif, compatibleWith: traits)
        } else {
            font = AppFont.uiFont(isLarge ? .largeTitle : .title3, weight: isLarge ? .semibold : .bold,
                                  compatibleWith: traits)
        }
        return ceil((title as NSString).size(withAttributes: [.font: font]).width) + 1
    }
}

/// Reports how far a tab root's title must move to sit on the content
/// line: the content line (from the navigation bar's position, safe area
/// and size class, and the margin rule) minus where the bar put the title (the probe's window position;
/// the probe itself is never moved). UIKit positions are final even while a
/// transition animates. Re-measured when the probe moves to a window, is
/// laid out, or the navigation bar changes size (rotation, a resized
/// window), each time after the bar's own layout pass.
private struct BarSlotProbe: UIViewRepresentable {
    var onReadingColumn = false
    var isFoldHalf = false
    let report: (CGFloat) -> Void

    func makeUIView(context: Context) -> ProbeView { ProbeView() }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.report = report
        view.onReadingColumn = onReadingColumn
        view.isFoldHalf = isFoldHalf
        view.scheduleMeasure()
    }

    final class ProbeView: UIView {
        var report: ((CGFloat) -> Void)?
        var onReadingColumn = false
        var isFoldHalf = false
        private var measurePending = false
        private weak var tracker: BarSizeTracker?
        /// The navigation bar this title is in: as wide as its page.
        private weak var bar: UINavigationBar?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            trackBarSize()
            scheduleMeasure()
            // Beside an iPhone Duo's side bar a pushed page's title slot
            // moves once more, 8 pt, as the back button leaves for the side.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.measure() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            scheduleMeasure()
        }

        func scheduleMeasure() {
            guard !measurePending else { return }
            measurePending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                measurePending = false
                measure()
            }
        }

        private func measure() {
            guard let window, let line = isFoldHalf
                ? bar.map({ $0.convert(CGPoint.zero, to: nil).x + FoldLine.paneGap / 2 })
                : Layout.contentLine(in: bar ?? window, onReadingColumn: onReadingColumn) else { return }
            let slot = convert(bounds.origin, to: nil).x
            report?(line - slot)
        }

        /// A hidden view on the navigation bar that resizes with it.
        private func trackBarSize() {
            guard tracker == nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UINavigationBar) { ancestor = view.superview }
            guard let bar = ancestor as? UINavigationBar else { return }
            self.bar = bar
            let newTracker = BarSizeTracker(frame: bar.bounds)
            newTracker.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            newTracker.isHidden = true
            newTracker.isUserInteractionEnabled = false
            newTracker.onResize = { [weak self] in self?.scheduleMeasure() }
            bar.insertSubview(newTracker, at: 0)
            tracker = newTracker
        }
    }

    final class BarSizeTracker: UIView {
        var onResize: (() -> Void)?
        private var lastSize: CGSize = .zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != lastSize else { return }
            lastSize = bounds.size
            onResize?()
        }
    }
}

private struct TabRootTitle: ViewModifier {
    @Environment(\.tabBarNamesScreen) private var tabBarNamesScreen

    func body(content: Content) -> some View {
        // Read by `SettingsPage`, whose own title mode would win over one
        // set here.
        content
            .environment(\.hidesTabRootTitle, tabBarNamesScreen)
            .environment(\.isTabRoot, true)
    }
}
#endif

