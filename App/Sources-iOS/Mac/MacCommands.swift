#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit
import MangaCore

/// The window in front, for the menus. Not a focused value: after Settings was
/// in front, the main window's and a reading window's didn't come back until it
/// was closed.
@MainActor @Observable
final class MacFront {
    static let shared = MacFront()

    enum Window {
        /// Its tab (`RootView`).
        case main(Binding<String>)
        case settings(MacSettingsFinder)
        case reading(MacReadingWindowModel)
        /// Nothing in the menus is for it.
        case other
    }

    /// A popover is its window's.
    var window: Window? { questions > 0 ? .other : front }
    private var front: Window?
    /// Questions that are up (`returnCancels`): the menus' keys don't go past one.
    var questions = 0
    /// Saves the word Look Up shows in the main window; a reading window's is its own.
    var word: MacAction?
    @ObservationIgnored private var all: [(window: NSObject, id: UUID, is: Window)] = []
    @ObservationIgnored private weak var key: NSObject?

    private init() {
        // AppKit's: UIKit has none for it.
        NotificationCenter.default.addObserver(forName: Notification.Name("NSWindowDidBecomeKeyNotification"), object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let key = note.object as? NSObject else { return }
                self.key = key
                if let known = self.all.first(where: { $0.window === key }) { self.front = known.is }
            }
        }
        // Before the menu opens: it's what it was at the last drawing of the page.
        MacBridge.shared?.onSecondaryPress { [weak self] title, at in
            MainActor.assumeIsolated {
                for case .reading(let window) in self?.all.map(\.is) ?? [] where window.title == title { window.rightClicked(at) }
            }
        }
    }

    fileprivate func opened(_ window: NSObject, _ id: UUID, as what: Window) {
        all.removeAll { $0.id == id }
        all.append((window, id, what))
        if key === window { self.front = what }
    }

    fileprivate func closed(_ id: UUID) {
        guard let at = all.firstIndex(where: { $0.id == id }) else { return }
        let gone = all.remove(at: at).window
        // Another page has taken its place in the window, or none has.
        if key === gone { front = all.last { $0.window === gone }?.is }
    }
}

private struct MacFrontWindow: ViewModifier {
    let window: MacFront.Window
    @State private var id = UUID()
    @State private var scene: UIWindowScene?

    func body(content: Content) -> some View {
        content
            .background {
                MacSceneReader { found in Task { scene = found } }
            }
            .task(id: scene.map(ObjectIdentifier.init)) {
                if let scene, let own = await MacBridge.window(of: scene) { MacFront.shared.opened(own, id, as: window) }
            }
            .onDisappear { MacFront.shared.closed(id) }
            // SwiftUI doesn't call that when a window closes.
            .onReceive(NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)) {
                if let scene, $0.object as? UIScene === scene { MacFront.shared.closed(id) }
            }
    }
}

extension UIResponder {
    private static weak var found: UIResponder?
    @objc private func hasTheKeys() { UIResponder.found = self }

    /// Who has the keys in the front window: an action sent to no one starts there.
    static var withTheKeys: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(hasTheKeys), to: nil, from: nil, for: nil)
        return found
    }

    /// A click elsewhere: UIKit leaves a field the keys.
    static func endTyping() {
        guard withTheKeys is UITextInput else { return }
        UIApplication.shared.sendAction(#selector(resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// What a menu item does on the page in front. An object: a new closure from
/// every `body` redrew the menus and the page in turn, without end.
@MainActor @Observable
final class MacAction: MacPageActions {
    @ObservationIgnored var run: () -> Void = {}
    func letGo() { run = {} }
}

@MainActor
protocol MacPageActions: AnyObject {
    /// Off screen: what it does holds the page's view, which holds this. The
    /// page sets it again as it comes back.
    func letGo()
}

/// What the main window's pages on screen offer the menus, the front one's
/// last. Not a focused value: that stays a closed page's after Back.
@MainActor @Observable
final class MacPages {
    static let shared = MacPages()
    fileprivate var shown: [any MacPageActions] = []
    /// A page is open over the place's first one.
    private(set) var isDeep = false
    @ObservationIgnored private weak var first: UIView?

    /// `MacFirstPage`: under another page it has no window. A new place's is there
    /// before or after the old one goes.
    fileprivate func firstPage(_ view: UIView) {
        if view.window != nil { first = view } else if first !== view { return }
        if isDeep != (view.window == nil) { isDeep = view.window == nil }
    }

    /// Updates or Stats was opened from Home's pills: Back leads there.
    var cameFromHome = false

    var canGoBack: Bool { isDeep || cameFromHome || front(MacSearch.self).map { $0.showsAll || !$0.words.isEmpty } == true }

    func front<Value: MacPageActions>(_ kind: Value.Type) -> Value? { shown.last { $0 is Value } as? Value }
}

/// On the first page of a stack of the main window.
struct MacFirstPage: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let probe = Probe()
        probe.isUserInteractionEnabled = false // else the page's edges and lines hear no press
        return probe
    }
    func updateUIView(_ view: UIView, context: Context) {}

    private final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            // Not a cover's (`DeepLinkView`): the main window's pages are beside its sidebar.
            guard window == nil || sequence(first: self as UIResponder, next: \.next).contains(where: { $0 is UISplitViewController }) else { return }
            MacPages.shared.firstPage(self)
        }
    }
}

/// File > Add from Picture…, on the Word List.
final class MacPictureAction: MacPageActions {
    var run: () -> Void = {}
    func letGo() { run = {} }
}

/// The Series menu's items, for the series page in front.
@MainActor @Observable
final class MacSeriesActions: MacPageActions {
    func letGo() {
        favorite = {}
        mark = {}
        markUnread = {}
        download = { _ in }
        deleteDownloads = {}
        toggleDetails = {}
        showTable = { _ in }
        stepCovers = { _ in }
        newList = nil
        look = nil
    }

    struct Shown: Equatable {
        /// The series page's own, or how many covers are selected.
        var count = 0
        var selected: [SeriesSummary] = []
        /// Its own page.
        var isOnPage = false
        var isFavorite = false
        var isRead = false
        var canMark = false
        var canDownload = false
        /// On its own page: the next five are on this Mac already.
        var hasNext = false
        var hasDownloads = false
        /// The details beside the covers are shown; nil: this page has none.
        var details: Bool?
        /// The covers are a table; nil: this page has only covers.
        var isTable: Bool?
        var canGrow = false
        var canShrink = false
    }

    var shown = Shown()
    @ObservationIgnored var favorite: () -> Void = {}
    @ObservationIgnored var mark: () -> Void = {}
    @ObservationIgnored var markUnread: () -> Void = {}
    @ObservationIgnored var download: (DownloadChoice) -> Void = { _ in }
    @ObservationIgnored var deleteDownloads: () -> Void = {}
    @ObservationIgnored var toggleDetails: () -> Void = {}
    @ObservationIgnored var showTable: (Bool) -> Void = { _ in }
    @ObservationIgnored var stepCovers: (_ bigger: Bool) -> Void = { _ in }
    /// A new list with the selected covers; nil on a series page.
    @ObservationIgnored var newList: (() -> Void)?
    /// Quick Look; nil on a series page.
    @ObservationIgnored var look: (() -> Void)?

    /// "Mark Series as Read", "Mark 3 Series as Read".
    var series: String { shown.count > 1 ? "\(shown.count.formatted()) Series" : "Series" }
}

extension MacKey {
    var shortcut: KeyboardShortcut {
        var modifiers: EventModifiers = []
        for symbol in keys.dropLast() {
            switch symbol {
            case "⌃": modifiers.insert(.control)
            case "⌥": modifiers.insert(.option)
            case "⇧": modifiers.insert(.shift)
            default: modifiers.insert(.command)
            }
        }
        let key = keys.last ?? " "
        return KeyboardShortcut(key == "←" ? .leftArrow : key == "→" ? .rightArrow : KeyEquivalent(Character(key.lowercased())), modifiers: modifiers)
    }
}

extension View {
    /// What the menus act on while this window is in front.
    func macFront(_ window: MacFront.Window) -> some View { modifier(MacFrontWindow(window: window)) }

    func macKey(_ key: MacKey?) -> some View { keyboardShortcut(key?.shortcut) }

    /// What this page of the main window offers the menus (`MacPages`).
    func macPage(_ actions: (any MacPageActions)?) -> some View {
        onAppear { if let actions { MacPages.shared.shown.append(actions) } }
            .onDisappear {
                guard let actions else { return }
                let pages = MacPages.shared
                if let index = pages.shown.firstIndex(where: { $0 === actions }) { pages.shown.remove(at: index) }
                // Two sections can share one: the next is there already.
                if !pages.shown.contains(where: { $0 === actions }) { actions.letGo() }
            }
    }
}

/// The menu bar (docs/MAC.md, "Keys, trackpad and menus").
struct MacCommands: Commands {
    let launch: AppLaunch
    @Environment(\.openWindow) private var openWindow
    @Environment(\.featureAccess) private var featureAccess

    private var window: MacReadingWindowModel? { if case .reading(let window) = MacFront.shared.window { window } else { nil } }
    private var tab: Binding<String>? { if case .main(let tab) = MacFront.shared.window { tab } else { nil } }
    private var settings: MacSettingsFinder? { if case .settings(let finder) = MacFront.shared.window { finder } else { nil } }
    // The main window's, while it's in front (`tab`).
    private var refresh: MacAction? { tab == nil ? nil : MacPages.shared.front(MacAction.self) }
    private var seriesPage: MacSeriesActions? { tab == nil ? nil : MacPages.shared.front(MacSeriesActions.self) }
    private var series: MacSeriesActions? { seriesPage?.shown.count == 0 ? nil : seriesPage }
    private var model: AppModel? { launch.model?.isPickingProfile == false ? launch.model : nil }
    private var reader: MacReader? { window?.reader }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openSettings(nil) }
                .macKey(.settings)
                .disabled(model == nil)
        }
        // One main window, back after it was closed.
        CommandGroup(replacing: .newItem) {
            Button("Main Window") { openWindow(id: MacWindow.main, value: MacWindow.main) }
            Button(series?.newList == nil ? "New List" : "New List with Selection") {
                if let new = series?.newList { new() } else if let model { MacLists.shared.make(model) }
            }
                .macKey(.newList)
                .disabled(tab == nil || model == nil)
            Button("New Smart List…") { MacLists.shared.asksSmartList = true }
                .disabled(tab == nil || model == nil || !featureAccess.isUnlocked(.smartLists))
            // Space is the covers' own key: here it would take every space typed.
            Button("Quick Look") { series?.look?() }
                .macKey(.quickLook)
                .disabled(series?.look == nil)
            let picture = tab == nil || MacPages.shared.front(MacSearch.self)?.showsAll == true ? nil : MacPages.shared.front(MacPictureAction.self)
            Button("Add from Picture…") { picture?.run() }
                .disabled(picture == nil)
            Divider()
            Menu("Switch Profile") { if let model { MacProfileItems(model: model) } }
                .disabled(tab == nil || model.map(MacProfiles.offers) != true)
            Button("Add Server…") { openSettings(.servers, addsServer: true) }
                .disabled(model?.isGuest != false)
            Button("Back Up and Restore…") { openSettings(.sync) }
                .disabled(model?.isGuest != false)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find…") {
                if let settings { settings.asks += 1 }
                else if reader != nil { window?.find() }
                else if let search = MacPages.shared.front(MacSearch.self) { search.focus() }
                else { tab?.wrappedValue = "search" }
            }
            .macKey(.find)
            .disabled(settings == nil && reader.map { !$0.canFind } ?? (tab == nil))
            Button("Find Next") { reader?.findNext(1) }
                .macKey(.findNext)
                .disabled(reader?.hasFound != true)
            Button("Find Previous") { reader?.findNext(-1) }
                .macKey(.findPrevious)
                .disabled(reader?.hasFound != true)
        }
        SidebarCommands()
        CommandGroup(after: .sidebar) {
            let isTable = seriesPage?.shown.isTable
            Toggle("As Covers", isOn: Binding(get: { isTable == false }, set: { _ in seriesPage?.showTable(false) }))
                .macKey(.asCovers)
                .disabled(isTable == nil)
            Toggle("As a Table", isOn: Binding(get: { isTable == true }, set: { _ in seriesPage?.showTable(true) }))
                .macKey(.asTable)
                .disabled(isTable == nil)
            Divider()
            // The keys only without a reader in front: they're its zoom, and a
            // greyed item still takes its key.
            Button("Bigger Covers") { seriesPage?.stepCovers(true) }
                .macKey(window?.reader == nil ? .biggerCovers : nil)
                .disabled(seriesPage?.shown.canGrow != true)
            Button("Smaller Covers") { seriesPage?.stepCovers(false) }
                .macKey(window?.reader == nil ? .smallerCovers : nil)
                .disabled(seriesPage?.shown.canShrink != true)
            Divider()
            // For every library (a library's own choices are in its "…").
            Toggle("Show Percentage Read", isOn: browse(\.showsProgressPercent)).disabled(model == nil)
            Toggle("Show Author", isOn: browse(\.showsAuthor)).disabled(model == nil)
            Divider()
            let details = seriesPage?.shown.details
            Button(details == true ? "Hide Details" : "Show Details") { seriesPage?.toggleDetails() }
                .macKey(.details)
                .disabled(details == nil)
            Button("Refresh") { refresh?.run() }
                .macKey(.refresh)
                .disabled(refresh == nil)
            Divider()
            if let window {
                ReadingSpaceItems(window: window)
                Divider()
            }
        }
        CommandMenu("Go") {
            go("Home", to: "home", key: .home)
            go("Search", to: "search", key: nil)
            Divider()
            // The sidebar's rows, in its order.
            ForEach(Array((model.map(CollectionView.sections) ?? []).enumerated()), id: \.element) { index, section in
                Button(section.title) { MacSeriesRequest.shared.place = .collection(section) }
                    .macKey(index < MacKey.rows.count ? MacKey.rows[index] : nil)
                    .disabled(tab == nil)
            }
            Divider()
            Button("Back") { Self.goBack() }
                .macKey(.back)
                .disabled(tab == nil || !MacPages.shared.canGoBack)
        }
        CommandMenu("Series") {
            let shown = series?.shown
            if let model {
                let one = shown?.count == 1 ? shown?.selected.first : nil
                Group {
                    MacReadSeries(series: one)
                    MacGoToSeries(series: shown?.isOnPage == true ? nil : one)
                }
                .environment(model)
                .labelStyle(.titleOnly)
            }
            Divider()
            Button(series?.shown.isFavorite == true ? "Remove from Favorites" : "Add to Favorites") { series?.favorite() }
                .macKey(.favorite)
                .disabled(series == nil)
            Menu("Add to List") {
                if let model, let shown { AddSeriesToListItems(series: shown.selected).environment(model).labelStyle(.titleOnly) }
            }
            .disabled(series == nil)
            Divider()
            Button(series?.shown.isRead == true ? "Mark \(series?.series ?? "") as Unread" : "Mark \(series?.series ?? "Series") as Read") { series?.mark() } // series-menu-ok: the menu bar
                .macKey(.markRead)
                .disabled(series?.shown.canMark != true)
            // With some read and some not, the item above is the other one.
            if shown?.isRead != true {
                Button("Mark \(series?.series ?? "Series") as Unread") { series?.markUnread() } // series-menu-ok: the menu bar
                    .disabled(shown?.canMark != true)
            }
            Divider()
            Button("Download Next 5 Unread") { series?.download(SeriesDownloadState.nextChoice) }
                .macKey(.download)
                .disabled(shown?.canDownload != true || shown?.hasNext == true)
            Menu("Download") {
                ForEach(DownloadChoice.menu, id: \.self) { choice in Button(choice.title) { series?.download(choice) } }
            }
            .disabled(shown?.canDownload != true)
            Button("Delete Downloads…") { series?.deleteDownloads() }
                .disabled(shown?.hasDownloads != true)
        }
        CommandMenu("Reader") {
            MacReaderItems(window: window, isMain: tab != nil)
        }
        CommandGroup(replacing: .help) {} // `SyncAppDelegate`: SwiftUI has no Option items
    }

    private func browse(_ choice: WritableKeyPath<BrowsePreferences, Bool>) -> Binding<Bool> {
        Binding(get: { model?.browsePreferences[keyPath: choice] == true }, set: { on in model?.updateBrowse { $0[keyPath: choice] = on } })
    }

    private func go(_ title: String, to place: String, key: MacKey?) -> some View {
        Button(title) { if tab?.wrappedValue == place { Self.goToFirstPage() } else { tab?.wrappedValue = place } }
            .macKey(key)
            .disabled(tab == nil)
    }

    private func openSettings(_ page: MacSettingsPage?, addsServer: Bool = false) {
        if let page { MacServerSettings.shared.request = .init(page: page, addsServer: addsServer) }
        openWindow(id: MacWindow.settings, value: MacWindow.settings)
    }

    /// The main window's. Every scene's window says it's the key one.
    static weak var mainScene: UIWindowScene?

    /// The page before, in the main window. `isLineKey`: ⌘←, which is a text
    /// field's own while typing; ⌘[ isn't.
    static func goBack(isLineKey: Bool = true) {
        guard let window = mainScene?.keyWindow else { return }
        // While typing, it's the text's: to the start of the line. Not when the
        // menu's item was picked.
        if isLineKey, MacBridge.shared?.isFromKey == true, let text = editedText(in: window), let caret = text.selectedTextRange?.start {
            let start = text.tokenizer.position(from: caret, toBoundary: .line, inDirection: .storage(.backward)) ?? caret
            text.selectedTextRange = text.textRange(from: start, to: start)
            return
        }
        guard let root = window.rootViewController, root.presentedViewController == nil else { return }
        // A search over the page goes first.
        if let search = MacPages.shared.front(MacSearch.self), search.showsAll || !search.words.isEmpty { return search.end() }
        if let stack = pages(root) {
            stack.popViewController(animated: !UIAccessibility.isReduceMotionEnabled)
        } else if MacPages.shared.cameFromHome {
            MacSeriesRequest.shared.place = .home
        }
    }

    /// The row or the key of the place that's open: its first page, as it was left.
    static func goToFirstPage(in scene: UIWindowScene? = mainScene) {
        guard let root = scene?.keyWindow?.rootViewController, root.presentedViewController == nil else { return }
        pages(root)?.popToRootViewController(animated: !UIAccessibility.isReduceMotionEnabled)
        if scene === mainScene { MacSearch.endAll() }
    }

    /// The stack with a page over its first one.
    private static func pages(_ controller: UIViewController) -> UINavigationController? {
        for child in controller.children.reversed() {
            if let found = pages(child) { return found }
        }
        guard let own = controller as? UINavigationController, own.viewControllers.count > 1 else { return nil }
        return own
    }

    static func editedText(in view: UIView) -> UITextInput? {
        if view.isFirstResponder, view is UITextField || view is UITextView { return view as? UITextInput }
        for child in view.subviews {
            if let text = editedText(in: child) { return text }
        }
        return nil
    }
}

/// The Reader menu's items.
private struct MacReaderItems: View {
    let window: MacReadingWindowModel?
    /// The main window is in front.
    let isMain: Bool

    var body: some View {
        let reader = window?.reader, saveWord = window?.saveWord ?? (isMain ? MacFront.shared.word : nil)
        let ink: ReaderAnnotations? = if case .pages = reader { window?.ink } else { nil }
        // Space and ⇧Space turn too: `ReaderKeyCatcher` has the plain keys,
        // which repeat while held and stay out of text fields.
        Group {
            Button("Next Page") { reader?.turn(forward: true) }
            Button("Previous Page") { reader?.turn(forward: false) }
            Button("First Page") { reader?.jumpToEnd(forward: false) }
            Button("Last Page") { reader?.jumpToEnd(forward: true) }
        }
        .disabled(reader?.isReady != true)
        Divider()
        Group {
            Button("Next Chapter") { reader?.jumpChapter(forward: true) }.macKey(.nextChapter)
            // The key only with a reader in front: greyed out, the item still took
            // it from the main window's Back.
            Button("Previous Chapter") { reader?.jumpChapter(forward: false) }
                .macKey(reader == nil ? nil : .previousChapter)
        }
        .disabled(reader?.isReady != true && reader?.words == nil)
        Button("Go to Page…") {
            window?.showBars?(true)
            reader?.goToPage()
        }
        .macKey(.goToPage)
        .disabled(reader?.hasPages != true)
        Group {
            // One name, open or closed: a change here builds the menu bar again,
            // which took as long as the panel itself.
            Button("Contents") { window?.toggle(.contents) }.macKey(.pages)
            Button("Bookmarks") { window?.toggleContents(.bookmarks) }.macKey(.bookmarks)
        }
        .disabled(reader?.isLoaded != true)
        Divider()
        Group {
            Button("Zoom In") { reader?.zoom(.closer) }.macKey(reader == nil ? nil : .zoomIn)
            Button("Zoom Out") { reader?.zoom(.away) }.macKey(reader == nil ? nil : .zoomOut)
            Button("Fit to Window") { reader?.zoom(.fit) }.macKey(.fit)
                .disabled(reader?.isBook == true)
        }
        .disabled(reader?.canZoom != true)
        Divider()
        Button(reader?.playTitle ?? "Page Timer") { reader?.togglePlay() }
            .macKey(.play)
            .disabled(reader?.canPlay != true)
        Button(reader?.isReadingAloud == true ? "Pause Read Aloud" : "Read Aloud") { reader?.toggleReadAloud() }
            .macKey(.readAloud)
            .disabled(reader?.canReadAloud != true)
        Divider()
        Button(reader?.isBookmarked == true ? "Remove Bookmark" : "Bookmark This Page") { reader?.toggleBookmark() }
            .macKey(.bookmark)
            .disabled(reader?.isBookmarked == nil)
        Button(ink?.isAnnotating == true ? "Stop Annotating" : "Annotate") { ink?.isAnnotating.toggle() }
            .macKey(.annotate)
            // Not on a chapter's cards, where there is no page to draw on.
            .disabled(reader?.isReady != true || ink?.session == nil
                || ink?.isAnnotating != true && reader?.isBookmarked == nil)
        Button("Highlight") { if case .pages = reader { window?.highlight?() } else { reader?.highlight() } }
            .macKey(.highlight)
            .disabled(reader?.canHighlight != true)
        Button("Look Up") { window?.lookUp?() }
            .macKey(.lookUp)
            .disabled(reader?.canLookUp != true)
        Button("Add to Word List") { if let saveWord { saveWord.run() } else { reader?.savePickedWord() } }
            .macKey(.saveWord)
            .disabled(saveWord == nil && reader?.pickedWord == nil)
        Divider()
        Button("Options") { window?.toggle(.options) }
            .macKey(.options)
            .disabled(reader?.isLoaded != true)
        Divider()
        Button("Close Reader") { window?.close?() }
            .disabled(window == nil)
    }
}

/// The reader a window holds, as the menus use it.
@MainActor
enum MacReader {
    case pages(ReaderSession)
    case book(BookReaderSession)

    /// `toggle`: a double-click, in or back out.
    enum Zoom { case closer, away, fit, toggle }

    var isBook: Bool { if case .book = self { true } else { false } }

    var series: SeriesSummary {
        switch self {
        case .pages(let session): session.series
        case .book(let session): session.series
        }
    }

    var id: ObjectIdentifier {
        switch self {
        case .pages(let session): ObjectIdentifier(session)
        case .book(let session): ObjectIdentifier(session)
        }
    }

    /// A page is up, with nothing over it (One Word and One Sentence are).
    var isReady: Bool {
        switch self {
        case .pages(let session): session.loadState == .loaded && !session.isMenuPresented
        case .book(let session):
            session.loadState == .loaded && !session.isMenuPresented && session.panel == nil && session.wordByWord == nil
        }
    }

    /// One Word or One Sentence, over a book's page.
    var words: BookWordByWord? {
        if case .book(let session) = self, session.loadState == .loaded { session.wordByWord } else { nil }
    }

    /// As `isReady`, also with the options or a panel open.
    var isLoaded: Bool {
        switch self {
        case .pages(let session): session.loadState == .loaded
        case .book(let session): session.loadState == .loaded && session.wordByWord == nil
        }
    }

    func jumpToEnd(forward: Bool) {
        switch self {
        case .pages(let session): session.jumpToEnd(forward: forward)
        case .book(let session): Task { await session.jump(toPosition: forward ? 1 : 0) }
        }
    }

    /// Pages with a number to go to: of a book the printed one's, which only
    /// some list.
    var hasPages: Bool {
        switch self {
        case .pages(let session): isReady && session.pageCount > 1
        case .book(let session): isReady && session.manifest?.details.pageList.isEmpty == false
        }
    }

    func goToPage() {
        switch self {
        case .pages(let session): session.asksPage = true
        case .book(let session): session.asksPrintPage = true
        }
    }

    var canPlay: Bool { words.map { !$0.bySentence } ?? (isReady && !isBook) }

    var playTitle: String {
        if let words { return words.playing ? "Pause" : "Play" }
        guard case .pages(let session) = self else { return "Page Timer" }
        let name = session.settings.mode == .webtoon ? "Auto-Scroll" : "Page Timer"
        return (session.isAutoScrolling || session.isAutoTurning ? "Stop " : "Start ") + name
    }

    func togglePlay() {
        switch self {
        case .pages(let session): session.togglePlay()
        case .book: words?.togglePlay()
        }
    }

    var canReadAloud: Bool {
        switch self {
        case .pages(let session): isReadingAloud || isReady && session.edge == nil && session.readAloudBook != nil
        case .book(let session): isReadingAloud || isReady && session.edge == nil && session.readAloudBook != nil
        }
    }

    var isReadingAloud: Bool {
        switch self {
        case .pages(let session): BookReadAloud.shared.isPlaying(chapter: session.chapter, series: session.series.ref)
        case .book(let session): session.isReadingAloud
        }
    }

    func toggleReadAloud() {
        switch self {
        case .pages(let session): session.toggleReadAloud()
        case .book(let session):
            if isReadingAloud { BookReadAloud.shared.pause() } else { BookReadAloud.shared.play(from: session) }
        }
    }

    var canHighlight: Bool {
        switch self {
        case .pages(let session): session.lookup.pdfText?.picked != nil
        case .book(let session): session.textSelection?.start != nil
        }
    }

    func highlight() {
        if case .book(let session) = self { session.highlightSelection() }
    }

    func turn(forward: Bool) {
        switch self {
        case .pages(let session):
            if session.settings.mode == .webtoon {
                session.scrollStep(forward: forward)
            } else if forward {
                session.forward()
            } else {
                session.backward()
            }
        case .book(let session): Task { await session.turn(forward: forward) }
        }
    }

    func jumpChapter(forward: Bool) {
        switch self {
        case .pages(let session): session.jumpChapter(forward: forward)
        case .book(let session):
            guard session.chapterStop(forward: forward) != nil else { return }
            Task {
                await session.goToChapter(forward: forward)
                session.wordByWord?.startOver()
            }
        }
    }

    /// Pages zoom; a book's text grows.
    var canZoom: Bool {
        switch self {
        case .pages(let session): isReady && session.settings.mode == .paged && session.edge == nil
        case .book: isReady
        }
    }

    func zoom(_ zoom: Zoom) {
        switch self {
        case .pages(let session):
            session.lookup.dismiss() // the card points at a word that moves
            session.zoomTo?(zoom)
        case .book(let session):
            switch zoom {
            case .closer: session.updateSettings(session.saved.larger())
            case .away: session.updateSettings(session.saved.smaller())
            case .fit, .toggle: break
            }
        }
    }

    /// Nil: this page can't have one.
    var isBookmarked: Bool? {
        switch self {
        case .pages(let session): isReady && session.edge == nil && !session.isTutorial ? session.isShowingBookmarkedPage : nil
        case .book(let session): (isReady || words != nil) && session.canBookmark ? session.isShowingBookmarkedPage : nil
        }
    }

    func toggleBookmark() {
        switch self {
        case .pages(let session): session.toggleBookmark()
        case .book(let session): session.toggleBookmark()
        }
    }

    /// Picked in a book, in the language Look Up knows there.
    var pickedWord: String? {
        guard case .book(let session) = self, let text = session.textSelection?.text, text.contains(where: JapaneseText.isJapanese) else { return nil }
        return text
    }

    /// As Look Up's card does. It opens instead where there's more to it: several
    /// words, one that's in no dictionary, or no dictionary yet.
    func savePickedWord() {
        guard case .book(let session) = self, let text = pickedWord else { return }
        let lookup = LookupSession.ofBook(session.model)
        lookup.show(text: text)
        defer { lookup.dismiss() }
        guard let tokens = lookup.selection?.tokens, tokens.filter({ $0.isWord || $0.isUnknownJapanese }).count == 1,
              let entry = lookup.wordEntry else { return session.textLookUp = text }
        let words = WordListModel.shared
        words.bind(session.model) // this profile's list may not be loaded yet
        let isNew = !words.list.contains(entry.id)
        if isNew { words.save(entry, at: nil) }
        session.show(ReaderNotice(text: isNew ? "Added \u{201C}\(entry.text)\u{201D} to the Word List" : "\u{201C}\(entry.text)\u{201D} is in the Word List",
                                  systemImage: "character.book.closed.fill"))
    }

    var canLookUp: Bool {
        switch self {
        case .pages(let session): isReady && session.edge == nil && session.settings.lookUp
        case .book(let session): isReady && session.edge == nil
        }
    }

    var canFind: Bool {
        switch self {
        case .pages(let session): session.canSearchText
        case .book(let session): session.loadState == .loaded && session.wordByWord == nil
        }
    }

    /// Find has places in this book. A PDF's aren't marked on its pages.
    var hasFound: Bool {
        guard case .book(let session) = self else { return false }
        return canFind && !session.searchHits.isEmpty
    }

    func findNext(_ step: Int) {
        guard case .book(let session) = self else { return }
        Task { await session.findNext(step) }
    }
}

/// Right-click on a highlight, on the page and in Contents: what its card has.
struct BookHighlightMenuItems: View {
    let session: BookReaderSession
    let highlight: BookHighlight
    /// At the pointer: on the page only.
    var lookUp: (() -> Void)?
    /// Its card, for the note.
    let edit: () -> Void

    var body: some View {
        ForEach(BookHighlightColor.allCases, id: \.self) { color in
            Toggle(color.title, isOn: Binding(get: { highlight.color == color }, set: { _ in
                var changed = highlight
                changed.color = color
                session.model.setBookHighlight(changed)
            }))
        }
        Divider()
        Button(highlight.note.isEmpty ? "Add Note…" : "Edit Note…", action: edit)
        Button("Copy") { UIPasteboard.general.string = highlight.text }
        if let lookUp, !highlight.text.contains(where: \.isWhitespace) { Button("Look Up", action: lookUp) }
        Divider()
        Button("Remove Highlight", role: .destructive) { session.model.removeBookHighlight(highlight) }
    }
}

/// Right-click on a page.
struct MacPageMenu: View {
    let window: MacReadingWindowModel
    @Environment(AppModel.self) private var model

    var body: some View {
        if let reader = window.reader, reader.isReady {
            if case .book(let session) = reader, let picked = session.textSelection {
                Button("Look Up") { window.lookUp?() }
                if picked.start != nil {
                    Button("Highlight") { session.highlightSelection() }
                }
                if reader.pickedWord != nil {
                    Button("Add to Word List") { reader.savePickedWord() }
                }
                Button("Copy") { UIPasteboard.general.string = picked.text }
                if session.readAloudBook != nil, session.edge == nil {
                    Divider()
                    Button("Read Aloud from Here") { window.readAloud?() }
                }
            } else if case .book(let session) = reader, let marked = window.highlightAtClick {
                BookHighlightMenuItems(session: session, highlight: marked, lookUp: window.lookUp) { session.openHighlightID = marked.id }
            } else {
                page(reader)
            }
        }
    }

    @ViewBuilder
    private func page(_ reader: MacReader) -> some View {
        if let marked = reader.isBookmarked {
            Button(marked ? "Remove Bookmark" : "Bookmark This Page") { reader.toggleBookmark() }
        }
        if case .pages(let session) = reader, session.edge == nil {
            Button("Share Page…") { window.sharesPage = true }
        }
        if model.offersBookShare(reader.chapter.0) {
            Button("Share Book…") { window.sharesBook = true }
        }
        Divider()
        if reader.canLookUp {
            Button("Look Up") { window.lookUp?() }
        }
        switch reader {
        case .pages:
            if reader.canZoom {
                Button("Zoom In") { reader.zoom(.closer) }
                Button("Fit to Window") { reader.zoom(.fit) }
            }
        case .book(let session):
            Button("Read in One Word") { window.pick(.oneWord) }
            if session.readAloudBook != nil, session.edge == nil {
                Button("Read Aloud from Here") { window.readAloud?() }
            }
        }
        Divider()
        Button("Options") { window.open(.options) }
        Button("Close Window") { window.close?() }
    }
}

/// Help > Keyboard Shortcuts.
struct MacShortcutsWindow: View {
    var body: some View {
        NavigationStack {
            Form {
                ForEach(ReaderControls.mac, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.entries) { entry in
                            LabeledContent(entry.action, value: entry.input)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Keyboard Shortcuts")
            .navigationBarTitleDisplayMode(.inline)
        }
        .windowMinimum(CGSize(width: MacWindowMetrics.shortcuts.width, height: 360))
        .macFront(.other)
        .followsAppAppearance()
    }
}
#endif
