#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// A reading window's identity: one per series and profile, so opening a
/// series again brings its window forward.
struct MacReading: Codable, Hashable {
    let profile: UUID
    let series: SeriesRef
}

/// What the open reading windows show, handed over by the page that opened
/// each one (`readerCover`).
@MainActor @Observable
final class MacReaders {
    static let shared = MacReaders()

    struct Shown {
        let id = UUID()
        let view: AnyView
    }

    private(set) var shown: [MacReading: Shown] = [:]
    /// Counts windows closed, for the pages that reload after reading.
    private(set) var closed = 0
    /// Every window that's up, also one macOS reopened.
    @ObservationIgnored private var open: Set<MacReading> = []

    /// Windows whose list has gone on to another series.
    @ObservationIgnored private var movedOn: Set<SeriesRef> = []

    func movedOn(from series: SeriesRef) { movedOn.insert(series) }

    /// Whether Continue finds `reading`'s own series in an open window.
    func isShowing(_ reading: MacReading) -> Bool { isOpen(reading) && !movedOn.contains(reading.series) }

    func isOpen(_ reading: MacReading) -> Bool { open.contains(reading) }

    func show(_ view: AnyView, in reading: MacReading) {
        shown[reading] = Shown(view: view)
        movedOn.remove(reading.series)
    }

    /// nil: the window as it is, in front.
    func open(_ reader: (some View)?, in reading: MacReading, _ openWindow: OpenWindowAction) {
        if !isOpen(reading) { MacBridge.shared?.hideNextWindow() }
        if let reader { show(AnyView(reader), in: reading) }
        openWindow(id: MacWindow.reading, value: reading)
    }

    func windowOpened(_ reading: MacReading) { open.insert(reading) }

    func windowClosed(_ reading: MacReading) {
        open.remove(reading)
        shown[reading] = nil
        closed += 1
    }
}

/// `readerCover` on the Mac: the reader goes to its series' window. An item
/// that isn't for a reader still covers the page.
struct MacReaderOpener<Item: OpensReader, Reader: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let reader: (Item) -> Reader
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: Binding(get: { item?.readerSeries == nil ? item : nil }, set: { item = $0 }),
                             onDismiss: { onDismiss?() }, content: reader) // not an optional: `MacCovers`
            .onChange(of: item?.id, initial: true) {
                guard let item, let series = item.readerSeries else { return }
                self.item = nil
                let reading = MacReading(profile: item.readerProfile ?? model.activeProfile.id, series: series)
                // The page behind may still offer where this window started.
                MacReaders.shared.open(item.continues && MacReaders.shared.isShowing(reading) ? nil : reader(item), in: reading, openWindow)
            }
            .onChange(of: MacReaders.shared.closed) { onDismiss?() }
    }
}

/// One open reading window: its space, and whether it stays on top.
@MainActor @Observable
final class MacReadingWindowModel {
    /// Settings > Reader > All Readers > Keep Small Windows on Top.
    static let keepsSmallOnTopKey = "mac.keepsSmallWindowsOnTop"

    private(set) var space: ReadingSpace { didSet { placePanels() } }
    private(set) var isOnTop: Bool
    /// The Two Pages space asks for them, until a Page Layout is picked in it.
    var asksTwoPages = false { didSet { UserDefaults.standard.set(asksTwoPages, forKey: "mac.asksTwoPages.\(series)") } }
    /// Too narrow or too short for two bars.
    var isSmall = false { didSet { applyButtons() } }
    /// The space Back to the Page goes to from One Word and One Sentence.
    @ObservationIgnored private var pageSpace: ReadingSpace {
        didSet { UserDefaults.standard.set(pageSpace.rawValue, forKey: "mac.pageSpace.\(series)") }
    }
    /// What it reads, which decides the spaces on offer. nil until its reader knows.
    var content: Content? {
        didSet {
            // The series was left in One Word, and this chapter has no text.
            if content != .book, space.isWords { backToPage() }
            // Left in Tall while it read vertically: a page fills half of it.
            // Not saved, and one that turns to pages while open keeps its size.
            if oldValue == nil, content == .pages, space == .tall {
                space = .onePage
                if window != nil { place(usesSaved: true) }
            }
        }
    }

    enum Content { case pages, strip, book }

    /// The panels beside the page (`MacSidePanels`), as left on this Mac.
    private(set) var panels: [ReaderPanel] = []
    /// Contents shows Find instead of its tabs.
    var finds = false
    /// ⌘F with Find open already goes to its field.
    private(set) var findsAsked = 0
    var contentsTab = UserDefaults.standard.string(forKey: "mac.contentsTab").flatMap(ContentsTab.init) ?? .pages {
        didSet { UserDefaults.standard.set(contentsTab.rawValue, forKey: "mac.contentsTab") }
    }
    /// Also those without room now. The one opened last is at the end.
    @ObservationIgnored private var openPanels = (UserDefaults.standard.stringArray(forKey: "mac.readerPanels") ?? [])
        .compactMap(ReaderPanel.init) {
        didSet {
            UserDefaults.standard.set(openPanels.map(\.rawValue), forKey: "mac.readerPanels")
            placePanels()
        }
    }
    @ObservationIgnored var width: CGFloat = 0 { didSet { placePanels() } }
    @ObservationIgnored var size = CGSize.zero

    /// How wide the panels are to the page: only once a drag ends, as a book sets
    /// its text again for every width.
    /// A closed panel keeps its last one.
    private(set) var widths: [ReaderPanel: Double] = [:]
    /// Opened before. Kept while there's room, outside the window while closed:
    /// building one again took two frames.
    private(set) var built: Set<ReaderPanel> = []
    /// The one being dragged, over the page meanwhile.
    private(set) var dragged: [ReaderPanel: Double] = [:]

    func placePanels() {
        let now = holdsPanels ? ReaderPanel.beside(openPanels, width: width) : []
        // Gone, a panel's field would still have the keys.
        if !Set(panels).isSubset(of: now) { UIResponder.endTyping() }
        if panels.contains(.contents), !now.contains(.contents) { finds = false }
        if now != panels {
            panels = now
            // Full screen can bring one back, after it put the bars away.
            if isFullScreen, !now.isEmpty { showBars?(true) }
        }
        // Not where it's a popover: two of one panel would both hear what's asked of it.
        let kept = built.union(now).filter(fits)
        if kept != built { built = kept }
        let wide = widths.merging(ReaderPanel.widths(now, window: width) { ReaderPanelWidths.shared.wanted[$0] ?? $0.width }) { $1 }
        if wide != widths { widths = wide }
        // A popover that has room beside the page now: it would hold the page's
        // clicks and keys with nothing showing.
        if let panel = reader?.popover, fits(panel) {
            reader?.setPopover(nil)
            open(panel)
        }
    }

    func shownWidth(_ panel: ReaderPanel) -> Double { dragged[panel] ?? widths[panel] ?? panel.width }

    func drag(_ panel: ReaderPanel, to width: Double) {
        let others = panels.filter { $0 != panel }.reduce(0) { $0 + shownWidth($1) }
        let new = panel.width(wanted: width, others: others, window: self.width)
        if new != shownWidth(panel) { dragged[panel] = new }
    }

    func endDrag(_ panel: ReaderPanel) {
        guard let width = dragged[panel] else { return }
        ReaderPanelWidths.shared.wanted[panel] = width
        placePanels()
        dragged = [:]
    }

    private var holdsPanels: Bool { !space.isWords && space != .mini }

    var sides: ReaderSides {
        ReaderSides(leading: panels.contains(.contents) ? widths[.contents] ?? 0 : 0,
                    trailing: panels.contains(.options) ? widths[.options] ?? 0 : 0)
    }

    /// Beside the page, not as a popover.
    func fits(_ panel: ReaderPanel) -> Bool { holdsPanels && !ReaderPanel.beside([panel], width: width).isEmpty }

    /// The last one used, where this reader has it.
    func contentsTab(of reader: MacReader) -> ContentsTab { reader.tabs.contains(contentsTab) ? contentsTab : reader.tabs[0] }

    func isOpen(_ panel: ReaderPanel) -> Bool { panels.contains(panel) || !fits(panel) && reader?.popover == panel }

    func toggle(_ panel: ReaderPanel) {
        if isOpen(panel) { return close(panel) }
        if panel == .contents { finds = false } // a place picked in the popover left it on
        open(panel)
    }

    /// A controller's Menu button, which opens and closes Options. True: done.
    func takes(_ button: GamepadButton) -> Bool {
        guard button == .menu, reader?.isLoaded == true, !space.isWords else { return false }
        toggle(.options)
        return true
    }

    func open(_ panel: ReaderPanel) {
        guard fits(panel) else { return reader?.setPopover(panel) ?? () }
        // Without room for both the older one closes, and doesn't come back.
        if !panels.contains(panel) { openPanels = ReaderPanel.beside(openPanels.filter { $0 != panel } + [panel], width: width) }
        if isFullScreen { showBars?(true) }
    }

    private func close(_ panel: ReaderPanel) {
        if panel == .contents { finds = false }
        if panels.contains(panel) { openPanels.removeAll { $0 == panel } } else { reader?.setPopover(nil) }
    }

    /// Escape: out of Find, then the panel opened last. False with none beside the page.
    func closeLastPanel() -> Bool {
        guard let last = panels.last else { return false }
        if last == .contents, finds {
            finds = false
            return true
        }
        close(last)
        return true
    }

    /// The key that opens a tab closes it.
    func toggleContents(_ tab: ContentsTab) {
        if isOpen(.contents), !finds, let reader, contentsTab(of: reader) == tab { return close(.contents) }
        finds = false
        contentsTab = tab
        open(.contents)
    }

    func find() {
        finds = true
        findsAsked += 1
        open(.contents)
    }

    /// Counts the times this window came to the front. What goes to the reader
    /// opened last (a game controller, Siri's commands) follows.
    private(set) var timesInFront = 0

    func becameKey(_ window: Any?) {
        if let mine = self.window, mine === window as? NSObject { timesInFront += 1 }
    }

    /// The two bars are one then, along the top.
    nonisolated static func isSmall(_ size: CGSize) -> Bool { size.width < 520 || size.height < 420 }

    /// The reader inside, for the menus. Set by the reader (`macReader`).
    var reader: MacReader?
    /// The open chapter's.
    @ObservationIgnored weak var ink: ReaderAnnotations?
    /// Saves the word Look Up shows.
    var saveWord: MacAction?
    /// Share Page was picked in the page's menu, or in a small page's: that one.
    var sharesPage = false { didSet { if !sharesPage { sharedPage = nil } } }
    @ObservationIgnored var sharedPage: Int?
    /// Share Book…, the whole file.
    var sharesBook = false
    @ObservationIgnored var close: (() -> Void)?
    /// At the pointer: Look Up and Read Aloud from Here.
    @ObservationIgnored var lookUp: (() -> Void)?
    /// A click with Look Up's card open.
    @ObservationIgnored var lookUpNext: (() -> Void)?
    /// Contents > Chapters is there: digits typed go to one.
    @ObservationIgnored var typesNumber: ((String) -> Void)?
    /// Highlights the words picked in a PDF.
    @ObservationIgnored var highlight: (() -> Void)?
    /// Closes a card at a word (`macWordCard`): a highlight's at every click, Look
    /// Up's at one beside the page. On the page it may go on to another word.
    @ObservationIgnored var closeCard: ((_ isOnPage: Bool) -> Void)?

    func pressed(_ at: CGPoint, in size: CGSize) {
        let bar = barsAreRows ? ReaderBarMetrics.dockedHeight : 0
        let page = CGRect(x: sides.leading, y: bar, width: size.width - sides.width, height: size.height - bar - (isSmall ? 0 : bar))
        closeCard?(page.contains(at))
    }
    @ObservationIgnored var readAloud: (() -> Void)?
    /// In the window's coordinates.
    @ObservationIgnored private(set) var pointer = CGPoint.zero
    @ObservationIgnored var showBars: ((Bool) -> Void)?
    /// A book's text is there: a drag picks it.
    @ObservationIgnored var isText: ((CGPoint) -> Bool)?
    /// A book's, for the menu of a right-click on it.
    @ObservationIgnored var highlightAtPointer: (() -> BookHighlight?)?
    private(set) var highlightAtClick: BookHighlight?

    func rightClicked(_ at: CGPoint) {
        pointer = at
        highlightAtClick = highlightAtPointer?()
        // The menu is what was drawn last: drawn now, not a turn later, which
        // after the Mac slept can be too late.
        scene?.windows.forEach { $0.layoutIfNeeded() }
    }
    @ObservationIgnored private var pointsAtText = false
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var isPointedAt = false

    /// Settings > Reader > Hide Pointer While Reading.
    static let hidesPointerKey = "mac.hidesPointer"
    /// Settings > Reader > Click to Turn Manga Pages.
    static let clickTurnsKey = "mac.clickTurnsPages"

    /// The series, for the Window menu and Mission Control.
    var title = "" {
        didSet { if window != nil { scene?.title = title } }
    }

    @ObservationIgnored private let series: String
    @ObservationIgnored private weak var scene: UIWindowScene?
    /// Asked to close before its scene was there.
    @ObservationIgnored private var closesOnArrival = false
    @ObservationIgnored private var window: NSObject?
    @ObservationIgnored private var bars = 0
    private(set) var isFullScreen = false
    /// The bars are rows beside the page (`readerBarsDocked`). In full screen
    /// only while a panel is open: they stay then, and would cover the page.
    var docksBars: Bool { (!isFullScreen || !panels.isEmpty) && !space.isWords }
    /// In full screen they lie over the page as they come, a book's text clear of them.
    var barsAreRows: Bool { docksBars || isFullScreen && !space.isWords }
    @ObservationIgnored private var fullScreenBars = FullScreenBars(pointer: .zero)

    private var spaceKey: String { "mac.space.\(series)" }

    init(_ reading: MacReading) {
        series = "\(reading.series.serverID).\(reading.series.seriesID)"
        let space = UserDefaults.standard.string(forKey: "mac.space.\(series)").flatMap(ReadingSpace.init) ?? .onePage
        self.space = space
        pageSpace = UserDefaults.standard.string(forKey: "mac.pageSpace.\(series)").flatMap(ReadingSpace.init) ?? .onePage
        isOnTop = Self.startsOnTop(space)
        asksTwoPages = space == .twoPages && UserDefaults.standard.object(forKey: "mac.asksTwoPages.\(series)") as? Bool != false
        placePanels()
    }

    private static func startsOnTop(_ space: ReadingSpace) -> Bool {
        space.staysOnTop && UserDefaults.standard.object(forKey: keepsSmallOnTopKey) as? Bool != false
    }

    var spaces: [ReadingSpace] {
        ReadingSpace.allCases.filter { space in
            switch space {
            case .oneWord, .oneSentence: content == .book
            case .tall: content == .book || content == .strip
            case .twoPages: content != .strip
            case .mini, .onePage: true
            }
        }
    }

    /// Puts the window `scene` has in its space.
    func attach(_ scene: UIWindowScene) async {
        self.scene = scene
        if closesOnArrival { return closeWindow() }
        scene.titlebar?.titleVisibility = .hidden
        scene.titlebar?.toolbar = nil
        // UIKit's own is 500 × 310. `place` sets each space's.
        scene.sizeRestrictions?.minimumSize = ReadingSpace.oneWord.minimum
        window = await MacBridge.window(of: scene)
        scene.title = title
        place(usesSaved: true)
    }

    /// Picking the space the window is in already puts it back to that
    /// space's own size.
    func pick(_ new: ReadingSpace) {
        let again = new == space
        if !space.isWords { pageSpace = space }
        space = new
        asksTwoPages = new == .twoPages
        UserDefaults.standard.set(new.rawValue, forKey: spaceKey)
        if !again { isOnTop = Self.startsOnTop(new) }
        place(usesSaved: !again)
    }

    func isIn(_ scene: UIWindowScene) -> Bool { self.scene === scene }

    /// Not `dismissWindow`: it does nothing while this is the only window.
    func closeWindow() {
        guard let scene else { return closesOnArrival = true }
        UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil)
    }

    func backToPage() { pick(pageSpace) }

    /// Follows the pointer from the press being handled now: a small window
    /// has no title bar to drag.
    func drag() {
        if let window { MacBridge.shared?.drag(window) }
    }

    func setOnTop(_ onTop: Bool) {
        isOnTop = onTop
        if let window { MacBridge.shared?.setOnTop(window, onTop) }
    }

    func toggleFullScreen() {
        if let window { MacBridge.shared?.toggleFullScreen(window) }
    }

    /// The window's buttons come and go with the reader's bars. Counted: the
    /// loading bar goes only after the reader's own has come.
    func barsChanged(_ shown: Bool) {
        bars += shown ? 1 : -1
        applyButtons()
        // Put away with a click, and the pointer hasn't moved since.
        if !shown { restPointer() }
    }

    /// In full screen the bars come with the pointer. Two seconds after it
    /// stops they go again, and so does the pointer, unless it's on one.
    func pointerMoved(to point: CGPoint) {
        pointer = point
        isPointedAt = true
        let isOverText = !space.isWords && isText?(point) == true
        if isOverText || pointsAtText { MacBridge.shared?.setTextPointer(isOverText) }
        pointsAtText = isOverText
        if isFullScreen { show(fullScreenBars.pointerMoved(to: point)) }
        restPointer()
    }

    /// Full screen came or went.
    func fullScreenChanged(_ window: Any?, to isFull: Bool) {
        guard let mine = self.window, mine === window as? NSObject else { return }
        isFullScreen = isFull
        fullScreenBars = FullScreenBars(pointer: pointer)
        show(!isFull)
    }

    /// They stay while a panel is open.
    private func show(_ bars: Bool?) { if let bars { showBars?(bars || !panels.isEmpty) } }

    /// A click on the page that turns nothing. In a window the bars are
    /// always there.
    func clickedPage() {
        if isFullScreen { show(fullScreenBars.clicked(at: pointer)) }
    }

    /// Text was picked, which puts the bars away: its clicks don't keep them.
    func pickedText() { fullScreenBars = FullScreenBars(pointer: pointer) }

    /// The page turned: only the page counts now.
    func turnedPage() {
        if isFullScreen { show(fullScreenBars.rested(at: pointer, onBar: isOnBar)) }
    }

    private func restPointer() {
        rest?.cancel()
        guard isPointedAt else { return }
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            // The slider may be held: its bar can't go.
            if isOnBar { return }
            if isFullScreen { show(fullScreenBars.rested(at: pointer, onBar: false)) }
            guard !space.isWords,
                  UserDefaults.standard.object(forKey: Self.hidesPointerKey) as? Bool != false else { return }
            MacBridge.shared?.hidePointer()
        }
    }

    private var isOnBar: Bool {
        isPointer(within: ReaderBarMetrics.dockedHeight)
    }

    /// Full screen: a drag here is the slider's, not the text's under it.
    var isOnBarOverPage: Bool {
        isFullScreen && bars > 0 && isPointer(within: ReaderBarMetrics.dockedHeight)
    }

    /// Of the top, or of the bottom, where a small window has no bar.
    private func isPointer(within edge: CGFloat) -> Bool {
        let height = scene?.keyWindow?.bounds.height ?? 0
        return pointer.y < edge || (isFullScreen || !isSmall) && pointer.y > height - edge
    }

    func pointerLeft() {
        isPointedAt = false
        rest?.cancel()
    }

    /// The window is gone: nothing here may keep its reader.
    func empty() {
        rest?.cancel()
        reader = nil
        saveWord = nil
        (close, lookUp, lookUpNext, highlight, closeCard) = (nil, nil, nil, nil, nil)
        (readAloud, showBars, isText, highlightAtPointer) = (nil, nil, nil, nil)
    }

    private func applyButtons() {
        guard let window else { return }
        MacBridge.shared?.setButtons(window, hidden: bars <= 0 || space.isWords,
                                     middle: ReaderBarMetrics.dockedHeight / 2)
    }

    private func place(usesSaved: Bool) {
        guard let window else { return }
        // This series' own place in the space, else the last one used in it.
        // "page": the places from before the bars had rows of their own were too low.
        MacBridge.shared?.place(window, names: ["page.\(space.rawValue).\(series)", "page.\(space.rawValue)"],
                                usesSaved: usesSaved, size: space.size, minimum: space.minimum, corner: space.corner)
        MacBridge.shared?.setOnTop(window, isOnTop)
        applyButtons()
    }
}

extension View {
    /// Hands the window this reader, for the menu bar and the right-click
    /// menu, and its bars, which follow the pointer in full screen.
    func macReader(_ reader: MacReader?, bars: Binding<Bool>, close: @escaping () -> Void) -> some View {
        modifier(MacReaderHandover(reader: reader, bars: bars, close: close))
    }
}

private struct MacReaderHandover: ViewModifier {
    let reader: MacReader?
    let bars: Binding<Bool>
    let close: () -> Void
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    @Environment(AppModel.self) private var model

    private var pageSettings: ReaderSettings? {
        if case .pages(let pages)? = reader, !pages.isTutorial { model.readerSettings(for: pages.series) } else { nil }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: reader?.id, initial: true) {
                window?.reader = reader
                window?.showBars = { bars.wrappedValue = $0 }
                window?.close = close
            }
            // What Settings changes beside it. A book's own copy would also be
            // written back over it.
            .onChange(of: model.bookSettings) { if case .book(let book)? = reader { book.updateSettings($1) } }
            .onChange(of: pageSettings) { if case .pages(let pages)? = reader, let new = $1 { pages.follow(new) } }
            .onChange(of: reader?.chapter.0.id, initial: true) {
                if let reader { MacRecents.opened(reader.chapter.0, of: reader.chapter.0.seriesRef, model) }
            }
            // The + key without Shift: the menu has only ⌘+.
            .background {
                Button("Zoom In") { if reader?.canZoom == true { reader?.zoom(.closer) } }
                    .keyboardShortcut("=")
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
    }
}

struct MacReadingWindow: View {
    let reading: MacReading
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var window: MacReadingWindowModel
    /// macOS reopened it: no page handed it a reader, so it continues the
    /// series.
    @State private var isRestored: Bool

    init(reading: MacReading) {
        self.reading = reading
        _window = State(initialValue: MacReadingWindowModel(reading))
        _isRestored = State(initialValue: MacReaders.shared.shown[reading] == nil)
    }

    var body: some View {
        ZStack {
            if let shown = MacReaders.shared.shown[reading] {
                shown.view.id(shown.id)
            } else if isRestored, reading.profile == model.activeProfile.id, !model.isPickingProfile {
                PlayReaderView(series: summary)
                    .background(Color.black.ignoresSafeArea())
            }
        }
        // Its smallest size is set in `attach`: SwiftUI would add the title bar.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: Bool.self) { MacReadingWindowModel.isSmall($0.size) } action: { window.isSmall = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { window.width = $0 }
        .background {
            GeometryReader { room in Color.clear.onChange(of: room.size, initial: true) { window.size = $1 } }
        }
        // Shared: the panels' UIKit controls lost their clicks to it.
        .gesture(MacPress(isShared: true) { at, _ in window.pressed(at, in: window.size) })
        // The reader's top bar takes the title bar's place.
        .ignoresSafeArea(.container, edges: .top)
        .environment(window)
        .environment(\.openedBy, reading.profile)
        .environment(\.readerIsInWindow, true)
        .environment(\.readerBarIsSmall, window.isSmall)
        .environment(\.readerBarsDocked, window.docksBars)
        .environment(\.readerBarsAreRows, window.barsAreRows)
        // A small window reads as an iPhone does, a larger one as an iPad.
        .environment(\.horizontalSizeClass, window.isSmall ? .compact : .regular)
        .macFront(.reading(window))
        .overlay(alignment: .bottom) { MacReaderUndo(window: window) }
        // Else the options beside the page name the window.
        .navigationTitle(window.title)
        .onContinuousHover(coordinateSpace: .global) { phase in
            switch phase {
            case .active(let point): window.pointerMoved(to: point)
            case .ended: window.pointerLeft()
            }
        }
        .background {
            MacSceneReader { scene in
                MacReaders.shared.windowOpened(reading)
                MacRecents.openWindow = openWindow
                Task { await window.attach(scene) }
            }
        }
        // Someone else reads now, or will: the window goes with the tabs.
        .onChange(of: model.activeProfile.id, initial: isRestored) { _, id in if id != reading.profile { close() } }
        .onChange(of: model.isPickingProfile, initial: isRestored) { was, picking in
            guard picking else { return }
            // "Who's reading?" is asked in the main window, which macOS may
            // not have reopened with this one.
            if was { openWindow(id: MacWindow.main, value: MacWindow.main) }
            close()
        }
        .onChange(of: model.state.servers.contains { $0.id == reading.series.serverID }) { if !$1 { close() } }
        // A series behind the PIN asks for it again after a lock.
        .onChange(of: model.lockGeneration) { if model.asksPIN(toOpen: summary) { close() } }
        // AppKit's notification: UIKit has none for it.
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("NSWindowDidBecomeKeyNotification"))) {
            window.becameKey($0.object)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("NSWindowWillEnterFullScreenNotification"))) {
            window.fullScreenChanged($0.object, to: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("NSWindowWillExitFullScreenNotification"))) {
            window.fullScreenChanged($0.object, to: false)
        }
        // Not `onDisappear`: SwiftUI doesn't call it when a window closes.
        .onReceive(NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)) { note in
            guard let scene = note.object as? UIWindowScene, window.isIn(scene) else { return }
            // Its views would stay in memory, reader and all.
            for window in scene.windows { window.rootViewController = nil }
            self.window.empty()
            MacReaders.shared.windowClosed(reading)
            MacRecents.fillDock(model)
        }
    }

    private var summary: SeriesSummary {
        model.state.knownSummary(reading.series, profile: reading.profile)
            ?? SeriesSummary(ref: reading.series, title: "", coverURL: nil)
    }

    private func close() { window.closeWindow() }
}

/// What was removed here, with its Undo: the main window has it in its last line.
private struct MacReaderUndo: View {
    let window: MacReadingWindowModel
    @Environment(AppModel.self) private var model

    var body: some View {
        if case .reading(let front) = MacFront.shared.window, front === window, !window.space.isWords, model.undoCenter.offersNotice {
            UndoBar(clearance: window.isSmall ? 0 : ReaderBarMetrics.dockedHeight)
        }
    }
}

/// The reading spaces and Keep on Top, for the View menu and the reader's
/// Window Size button.
struct ReadingSpaceItems: View {
    let window: MacReadingWindowModel

    var body: some View {
        ForEach(window.spaces) { space in
            Toggle(isOn: Binding(get: { window.space == space }, set: { _ in window.pick(space) })) {
                Label(space.title, panelImage: space.symbolName)
            }
            .macKey(space.key)
        }
        Divider()
        Toggle("Keep on Top", isOn: Binding(get: { window.isOnTop }, set: { window.setOnTop($0) }))
            .macKey(.keepOnTop)
    }
}

/// Hands over the scene a view is in, once.
struct MacSceneReader: UIViewRepresentable {
    let found: (UIWindowScene) -> Void

    final class Reader: UIView {
        var found: ((UIWindowScene) -> Void)?

        override func didMoveToWindow() {
            guard let scene = window?.windowScene, let found else { return }
            self.found = nil
            found(scene)
        }
    }

    func makeUIView(context: Context) -> Reader {
        let view = Reader()
        view.isUserInteractionEnabled = false
        view.found = found
        return view
    }

    func updateUIView(_ view: Reader, context: Context) {}
}

/// AppKit, through the bundle in the app's PlugIns.
enum MacBridge {
    @MainActor static let shared: MacBridging? = {
        guard let url = Bundle.main.builtInPlugInsURL?.appending(path: "MacBridge.bundle"),
              let bundle = Bundle(url: url), bundle.load(),
              let bridge = bundle.principalClass as? MacBridging.Type else {
            assertionFailure("MacBridge.bundle didn't load")
            return nil
        }
        return bridge.init()
    }()

    @MainActor private static var searched: Set<String> = []

    /// The AppKit window behind `scene`, found by a title no other window has.
    /// One search at a time in a window: two would each keep the other's mark
    /// as its name.
    @MainActor static func window(of scene: UIWindowScene) async -> NSObject? {
        let id = scene.session.persistentIdentifier
        while searched.contains(id) {
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return nil }
        }
        searched.insert(id)
        defer { searched.remove(id) }
        let mark = UUID().uuidString
        var title = scene.title
        defer { scene.title = title }
        for _ in 0..<40 {
            // Its page may name it meanwhile (`windowTitle`).
            if scene.title != mark { (title, scene.title) = (scene.title, mark) }
            if let window = shared?.window(titled: mark) { return window }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return nil
    }
}
#endif
