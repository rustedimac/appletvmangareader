import SwiftUI
import MangaCore

// The touch layer for the readers (docs/IOS.md §3). The rules (what a tap
// in each third does, when a swipe turns, zoom limits) are MangaCore's
// `ReaderTouch`; this file maps gestures to them and draws the chrome.

extension View {
    /// Reports taps as fractions of the view's size, for the tap zones
    /// (MangaCore `TapZoneGrid`). Buttons inside the view keep their own taps.
    /// `isEnabled` false turns the taps off while ink takes the touch.
    func readerTapRegions(isEnabled: Bool = true, _ action: @escaping (TapLocation) -> Void) -> some View {
        modifier(ReaderTapRegionsModifier(isEnabled: isEnabled, action: action))
    }

    /// Status bar and home indicator follow the chrome.
    func readerSystemOverlays(visible: Bool) -> some View {
        statusBarHidden(!visible)
            .persistentSystemOverlays(visible ? .automatic : .hidden)
    }
}

private struct ReaderTapRegionsModifier: ViewModifier {
    let isEnabled: Bool
    let action: (TapLocation) -> Void
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
            .gesture(tap, including: isEnabled ? .all : .subviews)
    }

    private var tap: some Gesture {
        SpatialTapGesture(coordinateSpace: .local).onEnded { value in
            let point = value.location
            action(TapLocation(x: Double(point.x), y: Double(point.y),
                               width: Double(size.width), height: Double(size.height)))
        }
    }
}

/// The reader's controls on touch screens: a top bar (Close, title,
/// bookmark, Annotate) and, when `bottom` is given, a bottom bar. Both hide
/// together with the status bar and home indicator. Reader Options sits at
/// the bottom bar's right end when `optionsAtBottom` (the image readers;
/// John, 2026-12-02), else at the top bar's.
struct ReaderTouchChrome<Options: View, Bottom: View>: View {
    let title: String
    let subtitle: String?
    /// Shown after the subtitle and never cut off ("6 min left").
    var subtitleDetail: String? = nil
    var isBookmarked: Bool? = nil
    var onBookmark: () -> Void = {}
    /// Annotate (docs/ANNOTATIONS.md): nil hides the button (tutorial,
    /// webtoon, the book reader).
    var isAnnotating: Bool? = nil
    var onAnnotate: () -> Void = {}
    /// Off while the chapter loads: the button holds its place, dimmed.
    var annotateEnabled = true
    /// While annotating: Undo, Redo and Layers, in the bookmark's place
    /// (John, 2026-12-05). Grouped bar buttons (`AnnotationBarButtons`).
    var annotationButtons: AnyView? = nil
    /// iPhone while annotating (the Look): Undo and Redo at the bar's start
    /// and Layers at its end, instead of `annotationButtons` beside the title.
    var compactAnnotationButtons: (leading: AnyView, trailing: AnyView)? = nil
    let onClose: () -> Void
    @Binding var optionsPresented: Bool
    @ViewBuilder let options: () -> Options
    /// The bottom bar may end in Reader Options: the button it's given
    /// (shown there only when `optionsAtBottom`).
    @ViewBuilder let bottom: (_ options: AnyView?) -> Bottom
    /// Reader Options at the bottom bar's right end instead of the top
    /// bar's; the bottom bar must place the button `bottom` is given.
    var optionsAtBottom: Bool = false
    /// False: no Reader Options in the top bar (a chapter's start and end
    /// cards, John, 2026-12-14). The bottom bar may still place it.
    var showsOptions: Bool = true
    /// A panel that slides up above the bottom bar (the Pages panel), or
    /// nil. The bars stay, so the button that opened it can close it.
    var panel: AnyView? = nil
    /// Closes `panel`: a tap anywhere outside it (SlideUpSheet.swift).
    var onPanelDismiss: () -> Void = {}
    /// Reader Options on a solid dark ground instead of see-through glass:
    /// the book reader's Light and Sepia pages showed through the glass and
    /// washed out its white titles and blue values (John, 2026-12-04).
    var opaqueOptions: Bool = false
    // Internal, not private: a private property would make the memberwise init private.
    @State var showsFullTitle = false
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif
    @Environment(\.horizontalSizeClass) var sizeClass
    /// The page's scheme (`readerChrome`), for the popovers this opens.
    @Environment(\.readerScheme) private var pageScheme
    @Environment(\.readerWindowScheme) private var windowScheme
    private var readerScheme: ColorScheme { windowScheme ?? pageScheme }
    @Environment(\.readerIsInWindow) private var isInWindow
    @Environment(\.readerBarIsSmall) private var isSmall
    @Environment(\.readerBarsAreRows) private var isDocked

    var body: some View {
        ZStack {
            if panel != nil {
                // Behind the bars, so their buttons keep working (the Pages
                // button still closes the panel); over the page, so the tap
                // neither turns it nor hides the bars.
                TapOutsideToClose(action: onPanelDismiss)
            }
            if isDocked { dockedBars } else { bars }
        }
    }

    /// Full screen has no window buttons.
    private var besideWindowButtons: CGFloat {
        #if targetEnvironment(macCatalyst)
        if window?.isFullScreen == true { return Space.s }
        #endif
        return ReaderBarMetrics.windowButtons
    }

    /// The Mac: flat rows above and below the page (`clearsDockedBars`). The
    /// top one is the window's title bar. A small window has one, on top.
    private var dockedBars: some View {
        Group {
            if isSmall, isAnnotating != true {
                DockedBarOnTop {
                    ReaderPanelSlot(panel: panel)
                    bottom(bottomOptions)
                }
                // It has no room for the title.
                .help([title, subtitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: Space.s) {
                        contentsButton
                        titleBlock(leading: true)
                        HStack(spacing: 0) { trailingButtons }
                    }
                    .padding(.leading, besideWindowButtons)
                    .padding(.trailing, Space.s)
                    .frame(height: ReaderBarMetrics.dockedHeight)
                    .modifier(RowEdge(.top))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("reader.chrome")
                    Spacer(minLength: 0)
                    ReaderPanelSlot(panel: panel)
                        .zIndex(-1)
                    bottom(bottomOptions)
                        .modifier(RowEdge(.bottom))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DockedBarGround(hasBottom: !isSmall || isAnnotating == true) }
        .showsWindowButtons(title: title)
        .foregroundStyle(.primary)
        #if targetEnvironment(macCatalyst)
        // A book's dark rows are its page's, darker than the window.
        .environment(\.hoverOpacity, readerScheme == .dark ? 0.12 : MacHover.opacity)
        #endif
        .environment(\.colorScheme, readerScheme)
        .environment(\.readerScheme, readerScheme)
    }

    private var bars: some View {
        VStack(spacing: 0) {
            if !isSmall || isAnnotating == true {
                topBar
                    .padding(.top, isInWindow ? Space.s : Space.xs)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("reader.chrome")
            }
            Spacer(minLength: 0)
            ReaderPanelSlot(panel: panel)
                // Under the bar, so it slides away behind it.
                .zIndex(-1)
            bottom(bottomOptions)
        }
        .modifier(ReaderBottomBarPlacement())
        .showsWindowButtons(title: title)
        .onFoldHalf(FoldLine.controlsHalf)
        .glassGroup()
        // The page's scheme's label (`readerChrome`): on glass the system
        // picks its vibrancy over the page.
        .foregroundStyle(.primary)
        .transition(.opacity)
    }

    /// The top bar (the Look, like the system's own bars): three glass
    /// shapes 10 pt apart, Close in a circle, the series and chapter in a
    /// capsule, and the buttons in a capsule. Close's glyph sits over
    /// Play's and the last button's over Options', as before.
    @ViewBuilder
    private var topBar: some View {
        if isAnnotating == true, sizeClass == .compact, let compactAnnotationButtons {
            // iPhone while annotating: the page needs the room, so no title
            // and no Close (Done first); Undo and Redo at the start,
            // Layers and Options, then Done at the end.
            HStack(spacing: ReaderBarMetrics.shapeGap) {
                compactAnnotationButtons.leading
                    .padding(.vertical, ReaderBarMetrics.inset)
                    .padding(.horizontal, ReaderBarMetrics.groupedEndInset)
                    .glassChrome(in: Capsule())
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    compactAnnotationButtons.trailing
                    if !optionsAtBottom { optionsButton }
                }
                .padding(.vertical, ReaderBarMetrics.inset)
                .padding(.horizontal, ReaderBarMetrics.groupedEndInset)
                .glassChrome(in: Capsule())
                Button(action: onAnnotate) {
                    Text("Done") // save-button-ok: ends annotating (a mode), saves nothing; the Look mockup's "Annotating" frame
                        .font(TextStyle.detail(weight: .semibold))
                        .foregroundStyle(.tint)
                        .padding(.horizontal, Space.l)
                        .frame(minHeight: ReaderBarMetrics.height)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassChrome(in: Capsule())
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .accessibilityLabel("Stop Annotating")
                .accessibilityAddTraits(.isSelected)
                .accessibilityIdentifier("reader.chrome.annotate")
            }
            .glassGroup(spacing: 0)
            .modifier(ReaderBarSideInset())
        } else {
            // Close at the outer edge on the right half of an open iPhone too.
            MirroredRow(isMirrored: FoldLine.controlsHalf == .trailing, spacing: ReaderBarMetrics.shapeGap) {
                if !isInWindow {
                    closeButton
                        .padding(ReaderBarMetrics.inset)
                        .glassChrome(in: Circle())
                } else {
                    contentsButton
                        .padding(.vertical, ReaderBarMetrics.inset)
                        .padding(.horizontal, ReaderBarMetrics.groupedEndInset)
                        .glassChrome(in: Circle())
                }
                titleBlock(leading: true)
                    .padding(.horizontal, Space.l)
                    .frame(maxWidth: .infinity, minHeight: ReaderBarMetrics.height)
                    .glassChrome(in: Capsule())
                if hasTrailingButtons {
                    HStack(spacing: 0) { trailingButtons }
                        .padding(.vertical, ReaderBarMetrics.inset)
                        .padding(.horizontal, ReaderBarMetrics.groupedEndInset)
                        .glassChrome(in: Capsule())
                }
            }
            // Its own group with no blending distance: the three shapes stay
            // apart instead of melting into the page bar's group.
            .glassGroup(spacing: 0)
            .modifier(ReaderBarSideInset())
        }
    }

    private var closeButton: some View {
        barButton("xmark", label: "Close", id: "reader.chrome.close", action: onClose)
    }

    private var hasTrailingButtons: Bool {
        isInWindow || annotationButtons != nil || isBookmarked != nil || isAnnotating != nil || optionsInTopBar
    }

    private var optionsInTopBar: Bool { showsOptions && (!optionsAtBottom || isInWindow && !isSmall) }

    /// Pages, chapters and bookmarks, beside the page or as a popover.
    @ViewBuilder
    private var contentsButton: some View {
        #if targetEnvironment(macCatalyst)
        if let window, window.reader?.isLoaded == true {
            barButton("list.bullet", label: "Contents", id: "reader.chrome.contents", grouped: true) { window.toggle(.contents) }
                .modifier(MacPanelButton(window: window, panel: .contents))
                .help("Contents")
                .modifier(MacContentsPopover(window: window))
        }
        #endif
    }

    /// The bottom bar's: none where the top bar has it.
    /// None on a chapter's cards in a large window: its place is the top bar.
    private var bottomOptions: AnyView? { optionsInTopBar || isInWindow && !isSmall ? nil : AnyView(optionsButton) }

    /// Bookmark (or Undo, Redo and Layers while annotating), Annotate, and
    /// Options when it isn't in the bottom bar.
    @ViewBuilder
    private var trailingButtons: some View {
        if isInWindow, annotationButtons == nil {
            #if targetEnvironment(macCatalyst)
            if let window, window.reader?.canFind == true {
                barButton("magnifyingglass", label: "Find", id: "reader.chrome.find", grouped: true) { window.find() }
                    .help("Find")
            }
            #endif
            ReaderSpaceButton()
        }
        if let annotationButtons {
            annotationButtons
        } else if let isBookmarked {
            barButton(isBookmarked ? "bookmark.fill" : "bookmark",
                      label: isBookmarked ? "Remove Bookmark" : "Bookmark This Page",
                      id: "reader.chrome.bookmark", grouped: true, action: onBookmark)
        }
        if let isAnnotating {
            // A plain outline like the bookmark and options glyphs; filled
            // when on, as the bookmark is.
            barButton(isAnnotating ? "pencil.circle.fill" : "pencil",
                      label: isAnnotating ? "Stop Annotating" : "Annotate",
                      id: "reader.chrome.annotate", grouped: true, action: onAnnotate)
                .accessibilityAddTraits(isAnnotating ? .isSelected : [])
                .disabled(!annotateEnabled)
        }
        if optionsInTopBar { optionsButton }
    }

    /// The series and, smaller, the chapter and time left. Tap for both in
    /// full in a small popover under it (John, 2026-11-29: long titles end
    /// in "…"). Not a Button: a button merges its label for accessibility,
    /// and the time left needs to stay its own element. On iPad the two
    /// share one line when they fit (the Look mockup); otherwise, and on
    /// iPhone, two lines. `leading`: lined up on the capsule's start.
    private func titleBlock(leading: Bool) -> some View {
        Group {
            if sizeClass == .regular {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        titleText
                        subtitleLine
                    }
                    twoLineTitle(leading: leading)
                }
            } else {
                twoLineTitle(leading: leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .center)
        .contentShape(Rectangle())
        .help([title, subtitle].compactMap { $0 }.joined(separator: ", "))
        // The Mac's tooltip has it.
        .onTapGesture { if !isDocked { showsFullTitle = true } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.chrome.title")
        .popover(isPresented: $showsFullTitle, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(AppFont.ui(.headline))
                if let subtitle {
                    Text(subtitle).font(TextStyle.detail).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 320, alignment: .leading)
            .padding(Space.l)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("reader.chrome.fullTitle")
            .presentationCompactAdaptation(.popover)
            .preferredColorScheme(readerScheme)
        }
        // Two short lines fit the 44 pt row even at large text sizes; a
        // hold shows the title big at the largest ones.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityShowsLargeContentViewer {
            Text(subtitle.map { "\(title) · \($0)" } ?? title)
        }
    }

    private func twoLineTitle(leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .center, spacing: 0) {
            titleText
            subtitleLine
        }
    }

    @ViewBuilder
    private var titleText: some View {
        #if targetEnvironment(macCatalyst)
        if let window, let series = window.reader?.series { MacReaderTitle(title: title, series: series) } else { plainTitle }
        #else
        plainTitle
        #endif
    }

    private var plainTitle: some View {
        Text(title).textStyle(.readerTitle, weight: .semibold).lineLimit(1) // full-text: tap opens the whole-title popover
            // VoiceOver's button is a 44 pt tall overlay on the line (an
            // overlay can stand past the line without moving the layout).
            .accessibilityHidden(true)
            .overlay {
                Color.clear
                    .frame(height: Size.minTarget)
                    .accessibilityElement()
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Shows the full title")
                    .accessibilityAction { showsFullTitle = true }
                    .accessibilityIdentifier("reader.chrome.titleButton")
            }
    }

    /// Primary, not secondary: grey was faint on glass over a white page;
    /// the smaller size sets it apart. A long title truncates; the time
    /// left stays.
    @ViewBuilder
    private var subtitleLine: some View {
        if let subtitle {
            HStack(spacing: 0) {
                Text(subtitle).lineLimit(1) // full-text: tap opens the whole-title popover
                    .accessibilityIdentifier("reader.chrome.subtitle")
                if let subtitleDetail {
                    Text(" · \(subtitleDetail)")
                        .lineLimit(1) // full-text: fixed label
                        .fixedSize()
                        .layoutPriority(1)
                        .accessibilityIdentifier("reader.chrome.timeLeft")
                }
            }
            .textStyle(.readerSubtitle)
        }
    }

    private var endsInButton: Bool {
        optionsInTopBar || isBookmarked != nil || isAnnotating != nil || annotationButtons != nil
    }

    /// Reader Options and its panel: a half-height sheet on an upright
    /// iPhone, a popover from the button elsewhere.
    private var optionsButton: some View {
        barButton("slider.horizontal.3", label: Platform.isMac ? "Options" : "Reader Options", id: "reader.chrome.options", grouped: true) {
            #if targetEnvironment(macCatalyst)
            if let window { return window.toggle(.options) }
            #endif
            optionsPresented.toggle()
        }
        #if targetEnvironment(macCatalyst)
        .modifier(MacPanelButton(window: window, panel: .options))
        #endif
        .popover(isPresented: optionsPopover, arrowEdge: optionsInTopBar ? .top : .bottom) {
            options()
                // The panel's full size, for layout UI tests.
                .background {
                    Color.clear
                        .accessibilityElement()
                        .accessibilityLabel("Reader Options")
                        .accessibilityIdentifier("reader.options.panel")
                }
                // No Done button (John, 2026-11-28): drag the sheet down
                // or tap outside it / the popover to close.
                .padding(.top, Space.s)
                .foregroundStyle(.primary)
                // iOS 26: the system's Liquid Glass sheet/popover,
                // which follows Clear/Tinted and Reduce Transparency.
                // Older: solid, so the page doesn't show through.
                .readerOptionsBackground(opaque: opaqueOptions)
                // In the page's scheme (`readerChrome`); a popover doesn't
                // inherit the chrome's, so set it on the presentation.
                .preferredColorScheme(readerScheme)
                // iPhone upright: a sheet that opens at half height, so
                // changes show on the page above as they're made, and
                // whose rows scroll without growing it (John,
                // 2026-11-30). A tap outside closes it.
                .modifier(ReaderOptionsSize())
                // Sideways iPhone: every sheet is full height there,
                // so a popover from the button instead, which leaves
                // most of the page in view. iPad: always a popover.
                .presentationCompactAdaptation(horizontal: .sheet, vertical: .popover)
        }
    }

    /// The Mac: only without room beside the page.
    private var optionsPopover: Binding<Bool> {
        #if targetEnvironment(macCatalyst)
        // Read first, or a narrower window doesn't hear of it (`MacContentsPopover`).
        let isAsked = optionsPresented
        if let window { return Binding(get: { isAsked && !window.fits(.options) }, set: { optionsPresented = $0 }) }
        #endif
        return $optionsPresented
    }

    /// `grouped`: one of the buttons side by side at the bar's end, as
    /// narrow as `ReaderBarMetrics.groupedWidth` so the glyphs sit close
    /// together (John, 2026-12-02); still a full 44 pt tall.
    private func barButton(_ symbol: String, label: String, id: String, grouped: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(panelName: symbol)
                .font(AppFont.ui(.body, weight: .semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: grouped ? ReaderBarMetrics.groupedWidth : Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
                .hoverFill(Circle())
        }
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// The options' height. The sheet: half, and full by its grabber or while a
/// page that needs the room is open (Tap Zones; John, 2026-12-25). The
/// popover grows for that page too. Leaving it puts the height back.
private struct ReaderOptionsSize: ViewModifier {
    @State private var detent = PresentationDetent.medium
    @State private var detentBefore = PresentationDetent.medium
    @State private var popoverHeight: CGFloat = 640

    func body(content: Content) -> some View {
        content
            // The popover's size on iPad. Only ideal sizes: a minimum wider
            // than an iPhone sheet pushed the rows past its left edge.
            .frame(idealWidth: 420, idealHeight: popoverHeight)
            .onPreferenceChange(ReaderOptionsFullHeight.self) { full in
                if full { detentBefore = detent }
                detent = full ? .large : detentBefore
                popoverHeight = full ? 780 : 640
            }
            .slideUpSheet(selection: $detent, closeButton: false)
    }
}

/// Set by the options while their open page needs the sheet's full height.
struct ReaderOptionsFullHeight: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// The Mac: the window's reading spaces and Keep on Top. Nothing elsewhere.
struct ReaderSpaceButton: View {
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?

    var body: some View {
        if let window {
            Menu {
                ReadingSpaceItems(window: window)
                Button { window.toggleFullScreen() } label: {
                    Label("Full Screen", panelImage: "arrow.up.left.and.arrow.down.right")
                }
            } label: {
                Image(panelName: "macwindow")
                    .font(AppFont.ui(.body, weight: .semibold))
                    .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                    .contentShape(Rectangle())
                    .hoverFill(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            // A small window has no Contents button.
            .modifier(SmallContentsPopover(window: window))
            .help("Window Size")
            .accessibilityLabel("Window Size")
            .accessibilityIdentifier("reader.chrome.space")
        }
    }
    #else
    var body: some View { EmptyView() }
    #endif
}

#if targetEnvironment(macCatalyst)
private struct SmallContentsPopover: ViewModifier {
    let window: MacReadingWindowModel

    func body(content: Content) -> some View {
        if window.isSmall { content.modifier(MacContentsPopover(window: window)) } else { content }
    }
}
#endif

private extension View {
    /// The Mac: the window's own buttons and title follow the reader's bars.
    func showsWindowButtons(title: String) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(WindowButtons(title: title))
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct WindowButtons: ViewModifier {
    let title: String
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?

    func body(content: Content) -> some View {
        content
            .onAppear {
                window?.title = title
                window?.barsChanged(true)
            }
            .onDisappear { window?.barsChanged(false) }
    }
}
#endif

extension ReaderTouchChrome where Options == EmptyView, Bottom == EmptyView {
    /// Close and the title only: the reader has nothing to act on yet.
    init(title: String, subtitle: String?, onClose: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, onClose: onClose, optionsPresented: .constant(false),
                  options: { EmptyView() }, bottom: { _ in EmptyView() }, showsOptions: false)
    }
}

extension View {
    /// A reader bar (the page bar, the book bar): a floating Liquid Glass
    /// capsule inset from the edges, as the system's own bars are,
    /// following the device's Liquid Glass and transparency settings.
    ///
    /// Both bars are capsules exactly `ReaderBarMetrics.height`
    /// tall: a 44 pt button at either end sits `inset` from the edge,
    /// concentric with the capsule's end. `trailing` is wider where the bar
    /// ends in text (the page counter) rather than a button.
    func readerBarSurface(leading: CGFloat = ReaderBarMetrics.inset,
                          trailing: CGFloat = ReaderBarMetrics.inset) -> some View {
        modifier(ReaderBarSurface(leading: leading, trailing: trailing))
    }

    /// The Mac: keeps the page between the bars' rows (`readerBarsDocked`) and
    /// the panels beside it.
    /// `inFullScreen`: a book's text is clear of the strips there too, whether
    /// they show or not, so no line ever moves.
    func clearsDockedBars(inFullScreen: Bool = false) -> some View { modifier(ClearsDockedBars(inFullScreen: inFullScreen)) }

    /// The options popover / sheet: the system's glass with the reader's
    /// dark plate inside it, or a solid dark ground when `opaque`. Values there are white
    /// on both, not tinted (`menuValueStyle`): on glass over a white page the tinted
    /// values nearly vanished (critique batch 2).
    @ViewBuilder
    func readerOptionsBackground(opaque: Bool = false) -> some View {
        if opaque {
            // The sheet/popover ground, in the page's scheme (the panel
            // sets `.preferredColorScheme(readerScheme)`).
            presentationBackground(Color(uiColor: .secondarySystemBackground))
                .environment(\.menuValueStyle, .plain)
        } else {
            background(ReaderBarMetrics.plate.ignoresSafeArea())
                .environment(\.menuValueStyle, .plain)
        }
    }

    /// The reader's dark plate under text on glass (the Pages panel, the
    /// options), so it reads over the brightest page.
    func readerPlate<S: Shape>(in shape: S) -> some View {
        background(ReaderBarMetrics.plate, in: shape)
    }
}

enum ReaderBarMetrics {
    /// Space between a bar's edge and the 44 pt button at its end.
    static let inset: CGFloat = Space.xxs
    /// Both glass bars: one button row plus the inset above and below.
    static let height: CGFloat = Size.minTarget + 2 * inset
    /// Buttons grouped side by side (bookmark, Annotate, options; Play and
    /// Pages): narrower than a 44 pt target so their glyphs sit close
    /// together (John, 2026-12-02: "all these buttons can sit closer").
    static let groupedWidth: CGFloat = 36
    /// A capsule end next to a grouped button: the inset plus half of what
    /// the button gave up, so its glyph is as far from the end as a 44 pt
    /// button's.
    static let groupedEndInset: CGFloat = inset + (Size.minTarget - groupedWidth) / 2
    /// Bottom bar: from the last glyph or text to the capsule's end.
    static let textTrailing: CGFloat = Space.l
    /// The bottom bar's lower edge sits this far above the home indicator
    /// (which is about 13 pt tall from the screen edge), not a whole safe
    /// area (34 pt) above it.
    static let homeIndicatorClearance: CGFloat = 13
    /// iPad (regular width): the bars are centered and no wider than this.
    static let regularMaxWidth: CGFloat = Size.formColumn
    /// A large canvas (`LargeCanvas`: a 13-inch iPad, an iPad mini in
    /// landscape): wider bars for the larger title and counter there.
    static let largeCanvasMaxWidth: CGFloat = 820
    /// The Mac: from the window's edge to past its close, minimize and zoom
    /// buttons.
    static let windowButtons: CGFloat = 88
    /// The Mac: a row of the bars beside the page. The window's buttons sit
    /// in the middle of the top one.
    static let dockedHeight: CGFloat = 38
    /// The narrowest the iPad bars get to fit a narrow vertical-reader
    /// column: the top bar's three shapes and the page bar still fit.
    static let columnMinWidth: CGFloat = 480
    /// Bar glyphs grow with Dynamic Type up to here, then stay inside
    /// their 44 pt targets.
    static let largestGlyphSize: DynamicTypeSize = .xxLarge
    /// Between the top bar's shapes (Close, the title, the buttons) and
    /// between the Return to page capsule and the page bar.
    static let shapeGap: CGFloat = 10
    /// The plate inside reader glass that holds text (options, Pages): dark
    /// under the dark scheme, light under the light one (the page's,
    /// `readerChrome`), so the text on it stays above 4.5:1 over any page.
    static let plate = Color(light: UIColor(white: 1, alpha: 0.62), dark: UIColor(white: 0, alpha: 0.62))
}

/// The glass bottom bar sits just above the home indicator instead
/// of a full safe-area inset above it (John, 2026-11-29: too much empty
/// space under the bar). Screens without a home indicator keep `Space.s`.
private struct ReaderBottomBarPlacement: ViewModifier {
    @State private var safeBottom: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // With a home indicator (any bottom safe area): 8 pt above
            // its 13 pt band, the same 21 pt on iPhone and iPad. The
            // iPad's 20 pt safe area minus 13 left the bar under the
            // indicator. No indicator (iPhone SE): 8 pt from the edge.
            .padding(.bottom, safeBottom > 0 ? ReaderBarMetrics.homeIndicatorClearance + Space.s : Space.s)
            .ignoresSafeArea(.container, edges: .bottom)
            .background {
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { safeBottom = $0 }
            }
    }
}

private struct ReaderBarSurface: ViewModifier {
    let leading: CGFloat
    let trailing: CGFloat
    @Environment(\.readerBarsAreRows) private var isDocked
    @Environment(\.readerBarIsSmall) private var isSmall

    func body(content: Content) -> some View {
        if isDocked {
            content
                .padding(.leading, isSmall ? ReaderBarMetrics.windowButtons : Space.s)
                .padding(.trailing, Space.s)
                .frame(height: ReaderBarMetrics.dockedHeight)
                .layoutValue(key: IsDockedBar.self, value: true)
        } else {
            content
                .padding(.vertical, ReaderBarMetrics.inset)
                .padding(.leading, leading)
                .padding(.trailing, trailing)
                .frame(minHeight: ReaderBarMetrics.height)
                .glassChrome(in: Capsule())
                // The bars' edges line up with the app's content margin
                // (16 / 20 pt, `Layout.contentMargin`), the same line the
                // large titles and form cards start on.
                .modifier(ReaderBarSideInset())
        }
    }
}

/// Portrait: single pages, full-width column (`ReaderTouch`). Its own view:
/// only this is drawn again when a panel opens beside the page, not the reader.
struct ReaderShape: ViewModifier {
    let session: ReaderSession
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        let strip = session.settings.mode == .webtoon, panels = window?.sides.width ?? 0
        #endif
        content.onGeometryChange(for: Bool.self, of: {
            #if targetEnvironment(macCatalyst)
            ReaderTouch.isOnePageWindow(width: $0.size.width, height: $0.size.height, strip: strip, panels: panels)
            #else
            $0.size.height > $0.size.width
            #endif
        }) { session.isPortrait = $0 }
    }
}

private struct ClearsDockedBars: ViewModifier {
    let inFullScreen: Bool
    @Environment(\.readerBarsDocked) private var isInWindow
    @Environment(\.readerBarsAreRows) private var hasRows
    @Environment(\.readerBarIsSmall) private var isSmall
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif

    private var sides: ReaderSides {
        #if targetEnvironment(macCatalyst)
        window?.sides ?? ReaderSides()
        #else
        ReaderSides()
        #endif
    }

    func body(content: Content) -> some View {
        let isDocked = isInWindow || inFullScreen && hasRows
        content
            .padding(.leading, sides.leading)
            .padding(.trailing, sides.trailing)
            .padding(.top, isDocked ? ReaderBarMetrics.dockedHeight : 0)
            .padding(.bottom, isDocked && !isSmall ? ReaderBarMetrics.dockedHeight : 0)
    }
}

/// The Mac in full screen: each row comes in from its own edge.
struct ReaderStrips: Transition {
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .environment(\.readerRowsAreAway, !phase.isIdentity && !reduceMotion)
            .opacity(phase.isIdentity || !reduceMotion ? 1 : 0)
    }
}

private struct RowEdge: ViewModifier {
    let edge: VerticalEdge
    @Environment(\.readerRowsAreAway) private var isAway

    init(_ edge: VerticalEdge) { self.edge = edge }

    func body(content: Content) -> some View {
        // One piece: the title stood at its place while the row still came.
        content.geometryGroup().offset(y: isAway ? (edge == .top ? -1 : 1) * (ReaderBarMetrics.dockedHeight + 1) : 0)
    }
}

/// What the docked bars stand on: the page's background, a line to the page.
private struct DockedBarGround: View {
    let hasBottom: Bool
    @Environment(\.readerBarGround) private var ground

    var body: some View {
        VStack(spacing: 0) {
            row.overlay(alignment: .bottom) { Divider() }.modifier(RowEdge(.top))
            Spacer(minLength: 0)
            if hasBottom { row.overlay(alignment: .top) { Divider() }.modifier(RowEdge(.bottom)) }
        }
    }

    private var row: some View {
        ground.frame(height: ReaderBarMetrics.dockedHeight)
    }
}

/// A small window's bar has no room for a slider: a thin line says how far.
struct SmallBarProgress: ViewModifier {
    let fraction: Double
    let isMirrored: Bool
    @Environment(\.readerBarsAreRows) private var isDocked
    @Environment(\.readerBarIsSmall) private var isSmall

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if isDocked, isSmall {
                Rectangle().fill(AppColor.progress)
                    .scaleEffect(x: min(max(fraction, 0), 1), anchor: isMirrored ? .trailing : .leading)
                    .frame(height: 2)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct IsDockedBar: LayoutValueKey { static let defaultValue = false }

/// A small window's one bar along the top; what floats over the page (a
/// panel, Return to page) at the bottom, in order.
private struct DockedBarOnTop: SwiftUI.Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = ProposedViewSize(width: bounds.width, height: nil)
        var bottom = bounds.maxY
        for view in subviews.reversed() {
            if view[IsDockedBar.self] {
                view.place(at: bounds.origin, proposal: width)
            } else {
                view.place(at: CGPoint(x: bounds.midX, y: bottom), anchor: .bottom, proposal: width)
                bottom -= view.sizeThatFits(width).height
            }
        }
    }
}

/// Previous and next beside a docked bar's counter, for a mouse alone.
struct DockedTurnButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @Environment(\.readerBarsAreRows) private var isDocked
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if isDocked {
            Button(action: action) {
                Image(panelName: symbol)
                    .font(AppFont.ui(.body, weight: .semibold))
                    .frame(width: 28, height: ReaderBarMetrics.dockedHeight)
                    .contentShape(Rectangle())
                    .hoverFill(Circle(), edge: EdgeInsets(top: 0, leading: -4, bottom: 0, trailing: -4)) // as wide as the bar's others
                    .opacity(isEnabled ? 1 : 0.3)
            }
            .help(label)
            .accessibilityLabel(label)
        }
    }
}

struct ReaderBarSideInset: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.readerColumnFraction) private var columnFraction
    @Environment(\.readerIsInWindow) private var isInWindow
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let largeCanvas = width >= LargeCanvas.minWidth
        content
            // The bars' title and counter step up on a large canvas, from
            // the reader's own width (it can open outside the tab view).
            .environment(\.isLargeCanvas, largeCanvas)
            // iPad: a centered bar on the iPad shell's reading column (664 pt
            // on an iPad mini in portrait, 700 pt elsewhere; wider on a
            // large canvas), so Return to page's leading edge sits on the
            // column, clear of the window controls and the resize corner.
            .frame(maxWidth: maxWidth(largeCanvas: largeCanvas))
            .padding(.horizontal, Layout.contentMargin(width: width, sizeClass: sizeClass))
            // Centered in the reader's whole width, which is what's measured
            // (the capped bar itself was 740 pt, never a large canvas).
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func maxWidth(largeCanvas: Bool) -> CGFloat {
        guard sizeClass == .regular else { return .infinity }
        let cap: CGFloat
        if isInWindow {
            // Clear of the window's buttons on one side, the same on the other.
            cap = min(ReaderBarMetrics.regularMaxWidth, max(0, width - 2 * ReaderBarMetrics.windowButtons))
        } else if largeCanvas {
            cap = ReaderBarMetrics.largeCanvasMaxWidth
        } else if Layout.usesIPadShell(sizeClass: sizeClass), width > 0 {
            cap = IPadShell.columnWidth(available: width)
        } else {
            cap = ReaderBarMetrics.regularMaxWidth
        }
        // Vertical reader: inside its page column, a content margin in from
        // each edge, so the bars never reach (or pass) the page's edges, as
        // in landscape where the column is narrower than the bars' cap.
        // Never narrower than the bars' own minimum.
        guard let columnFraction, width > 0 else { return cap }
        let inColumn = width * columnFraction - 2 * Layout.contentMargin(width: width, sizeClass: sizeClass)
        return min(cap, max(ReaderBarMetrics.columnMinWidth, inColumn))
    }
}

/// Play and Pages, the page slider, the page number and Reader Options for
/// the image readers. Laid out tight so the slider keeps its length with
/// Options at the end (John, 2026-12-02): the slider runs straight from
/// Pages (its own track inset is the gap), the number sits close to it and
/// to Options, and both capsule ends match the top bar's.
struct ReaderPageBar: View {
    let session: ReaderSession
    /// Reader Options, at the bar's right end (from `ReaderTouchChrome`).
    var options: AnyView? = nil
    /// The drawing tools, first in the bar.
    var ink: AnyView? = nil
    @Environment(\.readerBarIsSmall) private var isSmall
    @Environment(\.readerBarsAreRows) private var isDocked
    @Environment(\.readerIsInWindow) private var isInWindow
    /// The slider's value while a finger is on it; the page jumps on release.
    @State private var dragging: Double?

    private var pagesOpen: Bool { session.isMenuPresented && session.overlay == .scrubber }
    /// Not on a chapter's cards, which have this bar on the Mac.
    private var canPlay: Bool { session.edge == nil || session.autoTurnCarriesOn }

    var body: some View {
        let count = max(1, session.pageCount)
        let page = dragging.map { Int($0.rounded()) } ?? min(session.currentPage, count - 1)
        // Options at the outer edge on the left half of an open iPhone too.
        let mirrored = FoldLine.controlsHalf == .leading
        let end = options == nil ? ReaderBarMetrics.textTrailing : ReaderBarMetrics.groupedEndInset
        MirroredRow(isMirrored: mirrored) {
            // Play and Pages touch, grouped narrow (`groupedWidth`).
            if let ink {
                ink.padding(.leading, Space.xs)
            } else if isSmall {
                ReaderSpaceButton()
            } else {
                MirroredRow(isMirrored: mirrored) {
                    Button {
                        session.togglePlay()
                    } label: {
                        Image(panelName: playing ? "pause.fill" : "play.fill")
                            .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                            .contentShape(Rectangle())
                            .hoverFill(Circle())
                    }
                    .disabled(!canPlay)
                    .opacity(canPlay ? 1 : 0.3) // as the bar's other buttons
                    .accessibilityLabel(playing ? "Pause" : (session.settings.mode == .webtoon ? "Auto-Scroll" : "Page Timer"))
                    .accessibilityIdentifier("reader.chrome.play")
                    if !isInWindow {
                    // The page strip, here instead of in the options (John,
                    // 2026-11-29).
                    // Tapping it again slides the panel back down (John, 2026-11-29).
                    // Over search in the PDF it brings the strip back, as the
                    // book's Chapters button does over its search.
                    Button {
                        if pagesOpen, session.showsTextSearch {
                            session.showsTextSearch = false
                        } else if pagesOpen {
                            session.isMenuPresented = false
                        } else {
                            session.openScrubber(fromMenu: false)
                        }
                    } label: {
                        Image(panelName: "square.grid.2x2")
                            .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                            .contentShape(Rectangle())
                            .hoverFill(Circle())
                    }
                    .disabled(session.pageCount == 0)
                    .accessibilityLabel("Pages")
                    .accessibilityAddTraits(pagesOpen && !session.showsTextSearch ? .isSelected : [])
                    .accessibilityIdentifier("reader.chrome.pages")
                    }
                    if session.readAloudPDF != nil { readAloudButton }
                }
                .font(AppFont.ui(.body, weight: .semibold))
                // Glyphs stop growing so they keep clear of the capsule and of
                // each other; a long press shows them large (Large Content Viewer).
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .accessibilityShowsLargeContentViewer()
            }
            // A small window's one row has no length left for the slider.
            if count > 1, !(isDocked && isSmall) {
                // A small thumb (John, 2026-11-29: the blob was too big).
                // The system slider ignores .controlSize on iOS 26.
                ReaderPageSlider(value: Binding(get: { dragging ?? Double(page) }, set: { dragging = $0 }),
                                 maximum: Double(count - 1)) { editing in
                    if !editing, let value = dragging {
                        session.jump(toPage: Int(value.rounded()))
                        dragging = nil
                    }
                }
                // Right-to-left manga: page 1 sits on the right.
                .environment(\.layoutDirection,
                             session.settings.mode == .paged && session.settings.direction == .rightToLeft
                                ? .rightToLeft : .leftToRight)
                .accessibilityIdentifier("reader.chrome.slider")
                .accessibilityValue(isInWindow ? "Page \(counter(page, count))" : "Page \(page + 1) of \(count)")
            } else {
                Spacer()
            }
            // The slider's track already stops `thumbDragging / 2` short of
            // its end; this keeps a thumb at the last page clear of the text.
            turnButton(back: true)
            PageCounter(page: page + 1, count: count, words: isInWindow ? counter(page, count) : nil,
                        hasTwo: isInWindow && session.navigator.layout.spreads.contains { $0.pages.count > 1 })
                .padding(mirrored ? .trailing : .leading, isDocked ? 0 : Space.xs)
            turnButton(back: false)
            if let options {
                options
            }
        }
        .readerBarSurface(leading: mirrored ? end : ReaderBarMetrics.groupedEndInset,
                          trailing: mirrored ? ReaderBarMetrics.groupedEndInset : end)
        .modifier(SmallBarProgress(fraction: count > 1 ? Double(page) / Double(count - 1) : 0,
                                   isMirrored: session.settings.mode == .paged && session.settings.direction == .rightToLeft))
        // While the slider moves, the page it would open.
        .overlay(alignment: .top) {
            if let dragging {
                PageThumbnail(session: session, index: Int(dragging.rounded()))
                    .offset(y: -(PageThumbnail.height + Space.m))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: dragging == nil)
        .opacity(Self.shows(session) ? 1 : 0)
    }

    /// "13–14 of 32": the pages up, or that would be with the slider let go.
    private func counter(_ page: Int, _ count: Int) -> String {
        let spread = session.navigator.layout.spreads.first { $0.pages.contains(page) }
        return PageScrubber.counter(pages: spread?.pages ?? [page], count: count)
    }

    /// `back`: the one on the left, or up in a vertical reader.
    private func turnButton(back: Bool) -> some View {
        let isStrip = session.settings.mode == .webtoon
        let isNext = isStrip || session.settings.direction != .rightToLeft ? !back : back
        return DockedTurnButton(symbol: isStrip ? (back ? "chevron.up" : "chevron.down") : (back ? "chevron.left" : "chevron.right"), // row-ok: turns the page, not a list row
                                label: isNext ? "Next Page" : "Previous Page") {
            if isStrip { session.scrollStep(forward: !back) } else { session.turn(back ? .left : .right) }
        }
        .disabled(session.isHeld)
    }

    /// The bar is clear while the chapter loads and on its end cards; the
    /// reader puts Options back in the top bar then. The Mac's stays there on
    /// the cards, so a click goes back.
    static func shows(_ session: ReaderSession) -> Bool {
        session.loadState == .loaded && session.download == nil && (session.edge == nil || Platform.isMac)
    }

    private var playing: Bool { session.isAutoScrolling || session.isAutoTurning }

    /// A PDF's words read from the page in view (docs/READ_ALOUD.md). A
    /// speaker, not Play as in a book: Play here is the page timer.
    private var readAloudButton: some View {
        let player = BookReadAloud.shared
        let reading = player.isPlaying(chapter: session.chapter, series: session.series.ref)
        return Button { session.toggleReadAloud() } label: {
            Image(panelName: reading ? "pause.fill" : "speaker.wave.2")
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
                .hoverFill(Circle())
        }
        .accessibilityLabel(reading ? "Pause Read Aloud" : "Read Aloud")
        .accessibilityIdentifier("reader.chrome.readAloud")
    }
}

/// "123 / 456" at the end of the page bar. Its width is set by the widest
/// value this chapter can show (every digit an 8), so the slider doesn't
/// move as pages turn and four-digit chapters still fit.
struct PageCounter: View {
    let page: Int
    let count: Int
    /// The Mac's own: "13–14 of 32".
    var words: String? = nil
    var hasTwo = false

    var body: some View {
        if let words {
            ZStack {
                // As wide as two pages' counter gets, so the slider stays put.
                let widest = String(repeating: "8", count: String(count).count)
                Text(verbatim: hasTwo ? "\(widest)–\(widest) of \(widest)" : "\(widest) of \(widest)").hidden()
                Text(verbatim: words).accessibilityIdentifier("reader.chrome.pageNumber")
            }
            .textStyle(.readerCounter, digits: true)
            .lineLimit(1) // full-text: fixed label
            .fixedSize()
        } else { ofTwo }
    }

    @ViewBuilder private var ofTwo: some View {
        let widest = String(repeating: "8", count: String(count).count)
        ZStack(alignment: .trailing) {
            // Verbatim: no "1,234" grouping, so the template's width holds.
            // Thin spaces round the slash: the slider keeps a few points
            // more (John, 2026-12-02); VoiceOver still hears "12 / 345".
            Text(verbatim: "\(widest)\u{2009}/\u{2009}\(widest)").hidden()
            Text(verbatim: "\(page)\u{2009}/\u{2009}\(count)")
                .accessibilityLabel(Text(verbatim: "\(page) / \(count)"))
                .accessibilityIdentifier("reader.chrome.pageNumber")
        }
        .textStyle(.readerCounter, digits: true)
        .lineLimit(1) // full-text: fixed label
        .fixedSize()
        // Large text sizes would squeeze the slider to nothing.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// The page slider: a thin track and a small round thumb, in a 44 pt tall
/// touch strip. Whole pages only. Draws left to right and flips the value
/// itself for right-to-left reading, so the drag maths stays simple.
/// VoiceOver and UI tests see a system `Slider`.
struct ReaderPageSlider: View {
    @Binding var value: Double
    let maximum: Double
    var onEditingChanged: (Bool) -> Void = { _ in }
    @Environment(\.layoutDirection) private var direction
    @State private var editing = false

    static let thumb: CGFloat = 14
    static let thumbDragging: CGFloat = 20
    static let track: CGFloat = 4

    var body: some View {
        let rtl = direction == .rightToLeft
        GeometryReader { geo in
            let inset = Self.thumbDragging / 2
            let width = max(1, geo.size.width - inset * 2)
            let fraction = maximum > 0 ? min(max(value / maximum, 0), 1) : 0
            let x = inset + width * (rtl ? 1 - fraction : fraction)
            let size = editing ? Self.thumbDragging : Self.thumb
            ZStack(alignment: .leading) {
                // The scheme's label at 25 %: white over a dark page,
                // black over a white one, like the system slider's track.
                Capsule().fill(Color.primary.opacity(0.25))
                    .frame(height: Self.track)
                    .padding(.horizontal, inset)
                Capsule().fill(AppColor.progress)
                    .frame(width: rtl ? geo.size.width - inset - x : x - inset, height: Self.track)
                    .offset(x: rtl ? x : inset)
                // White in both schemes, like the system slider's thumb;
                // the shadow keeps its edge over a light bar.
                Circle().fill(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .frame(width: size, height: size)
                    .offset(x: x - size / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                if !editing { editing = true; onEditingChanged(true) }
                let f = min(max((drag.location.x - inset) / width, 0), 1)
                value = ((rtl ? 1 - f : f) * maximum).rounded()
            }.onEnded { _ in
                editing = false
                onEditingChanged(false)
            })
            .environment(\.layoutDirection, .leftToRight)
            .animation(.easeOut(duration: 0.12), value: editing)
        }
        .frame(height: Size.minTarget)
        .accessibilityRepresentation {
            // Each VoiceOver step is a whole edit, so the page jumps.
            Slider(value: Binding(get: { value }, set: { new in
                onEditingChanged(true)
                value = new
                onEditingChanged(false)
            }), in: 0...max(maximum, 1), step: 1)
        }
    }
}

/// A small preview of one page, above the page slider.
private struct PageThumbnail: View {
    static let height: CGFloat = 150
    let session: ReaderSession
    let index: Int
    @Environment(\.imagePipeline) private var pipeline
    @State private var image: UIImage?

    var body: some View {
        VStack(spacing: Space.xs) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.small).fill(.black.opacity(0.6))
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    ProgressView()
                }
            }
            .frame(width: Self.height * 0.7, height: Self.height)
            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
            Text("\(index + 1)")
                .font(AppFont.numbers(.caption, weight: .semibold))
        }
        .padding(Space.xs)
        // Concentric with the thumbnail inside (DESIGN_GUIDE §5).
        .infoPlate(in: RoundedRectangle(cornerRadius: Radius.small + Space.xs, style: .continuous))
        .accessibilityIdentifier("reader.chrome.thumbnail")
        .task(id: index) {
            image = nil
            guard let url = session.page(index)?.url else { return }
            let images = PageImages(pipeline: pipeline, server: session.server,
                                    targetSize: CGSize(width: 300, height: 450))
            if let cached = images.cached(url) { image = UIImage(cgImage: cached.cgImage); return }
            // Wait a moment so a fast drag doesn't load every page it passes.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let loaded = try? await images.load(url), !Task.isCancelled else { return }
            image = UIImage(cgImage: loaded.cgImage)
        }
    }
}

/// A glass panel at the bottom of the reader: the one over the bottom bar
/// (`ReaderTouchChrome.panel`) and the book's note and highlight cards. It
/// rises a little and fades in; when it closes it slides down out of its slot from
/// wherever it is, a drag included, fading as it goes, like a sheet.
/// As a removal transition its glass skipped the slide: the panel jumped
/// down in one frame and faded in place over the page, or the note card
/// vanished at once (John, 2026-12-15). So the slot keeps the closed panel
/// on screen and animates it away.
struct ReaderPanelSlot: View {
    let panel: AnyView?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The panel last shown, kept while it slides away. A box, not state:
    /// it's written as the body reads `panel`, and nothing redraws on it.
    @State private var last = Box()
    @State private var closing = false
    @State private var height: CGFloat = 0

    private final class Box {
        var panel: AnyView?
        /// Bumped on every close and reopen, so only the latest close clears.
        var change = 0
    }

    /// How far the panel rises as it opens: about the gap and half the
    /// page bar under it.
    private static var openTravel: CGFloat { Space.s + Size.minTarget / 2 }
    /// Room the mask leaves above and beside the panel.
    private static let unclipped: CGFloat = 1000

    var body: some View {
        if let panel { last.panel = panel }
        return Group {
            if let shown = panel ?? last.panel {
                shown
                    // Its own glass group: in the bars' group the glass
                    // ignored the fade and cut out in one frame.
                    .glassGroup()
                    .padding(.bottom, Space.s)
                    // Its glass fades in with it. In the bars' glass group
                    // the default morph merged it into the page bar.
                    .glassMaterializes()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
                    .offset(y: closing && !reduceMotion ? height : 0)
                    // Cut off just below the slot, so a panel sliding or
                    // dragged down never shows under the bar or the home
                    // indicator; the gap leaves room for the glass's rim.
                    .mask(alignment: .bottom) {
                        Rectangle().padding(.top, -Self.unclipped)
                            .padding(.horizontal, -Self.unclipped)
                            .padding(.bottom, -Space.s)
                    }
                    .opacity(closing ? 0 : 1)
                    .allowsHitTesting(panel != nil)
                    .accessibilityHidden(panel == nil)
                    // The animation rides on the transition only: an
                    // .animation on the bars also animated the strip's
                    // first layout, so it opened a few pages off and
                    // jumped to the current one (2026-12-05).
                    .transition(.asymmetric(insertion: (reduceMotion ? AnyTransition.opacity
                                                                     : .offset(y: Self.openTravel).combined(with: .opacity))
                                                            .animation(animation),
                                            removal: .identity))
            }
        }
        .onChange(of: panel == nil) { _, isClosed in
            last.change += 1
            let change = last.change
            if isClosed {
                withAnimation(animation) { closing = true } completion: {
                    // Reopened (or closed again) meanwhile: leave it.
                    guard last.change == change else { return }
                    last.panel = nil
                    closing = false
                }
            } else {
                // Reopened while sliding away: it rises back.
                withAnimation(animation) { closing = false }
            }
        }
    }

    private var animation: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0)
    }
}
