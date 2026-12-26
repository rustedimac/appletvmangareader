#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit
import MangaCore

extension FocusedValues {
    /// The main window's tab (`RootView`), while it's in front.
    @Entry var macTab: Binding<String>?
}

/// The menu bar (docs/MAC.md, "Keys, trackpad and menus").
struct MacCommands: Commands {
    let launch: AppLaunch
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.readingWindow) private var window
    @FocusedValue(\.macTab) private var tab
    @AppStorage(MacSettingsPage.key) private var settingsPage: MacSettingsPage?

    private var model: AppModel? { launch.model?.isPickingProfile == false ? launch.model : nil }
    private var reader: MacReader? { window?.reader }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openSettings(nil) }
                .keyboardShortcut(",")
                .disabled(model == nil)
        }
        // One main window, back after it was closed.
        CommandGroup(replacing: .newItem) {
            Button("Main Window") { openWindow(id: MacWindow.main, value: MacWindow.main) }
            Divider()
            Button("Add Server…") { openSettings(.servers) }
                .disabled(model?.isGuest != false)
            Button("Back Up or Restore…") { openSettings(.sync) }
                .disabled(model?.isGuest != false)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find…") {
                if let reader { reader.find() } else { tab?.wrappedValue = "search" }
            }
            .keyboardShortcut("f")
            .disabled(reader.map { !$0.canFind } ?? (tab == nil))
        }
        SidebarCommands()
        CommandGroup(after: .sidebar) {
            if let window {
                ReadingSpaceItems(window: window)
                Divider()
            }
        }
        CommandMenu("Go") {
            go("Home", to: "home", key: "1")
            go("Library", to: "library", key: "2")
            go("Collection", to: CollectionSection.tab, key: "3")
            Divider()
            Button("Back") { Self.goBack() }
                .keyboardShortcut(.leftArrow)
                .disabled(tab == nil)
        }
        CommandMenu("Reader") {
            MacReaderItems(window: window)
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { openWindow(id: MacWindow.shortcuts, value: MacWindow.shortcuts) }
        }
    }

    private func go(_ title: String, to place: String, key: KeyEquivalent) -> some View {
        Button(title) { tab?.wrappedValue = place }
            .keyboardShortcut(key)
            .disabled(tab == nil)
    }

    private func openSettings(_ page: MacSettingsPage?) {
        if let page { settingsPage = page }
        openWindow(id: MacWindow.settings, value: MacWindow.settings)
    }

    /// The main window's. Every scene's window says it's the key one.
    static weak var mainScene: UIWindowScene?

    /// The page before, in the main window.
    /// `key`: ⌘←, which is a text field's own while typing.
    static func goBack(key: Bool = true) {
        func pages(_ controller: UIViewController) -> UINavigationController? {
            for child in controller.children.reversed() {
                if let found = pages(child) { return found }
            }
            guard let own = controller as? UINavigationController, own.viewControllers.count > 1 else { return nil }
            return own
        }
        guard let window = mainScene?.keyWindow else { return }
        // While typing, the key is the text's: to the start of the line.
        if key, let text = editedText(in: window), let caret = text.selectedTextRange?.start {
            let start = text.tokenizer.position(from: caret, toBoundary: .line, inDirection: .storage(.backward)) ?? caret
            text.selectedTextRange = text.textRange(from: start, to: start)
            return
        }
        guard let root = window.rootViewController, root.presentedViewController == nil else { return }
        pages(root)?.popViewController(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private static func editedText(in view: UIView) -> UITextInput? {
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

    var body: some View {
        let reader = window?.reader
        // Space and ⇧Space turn too: `ReaderKeyCatcher` has the plain keys,
        // which repeat while held and stay out of text fields.
        Group {
            Button("Next Page") { reader?.turn(forward: true) }
            Button("Previous Page") { reader?.turn(forward: false) }
        }
        .disabled(reader?.isReady != true)
        Divider()
        Group {
            Button("Next Chapter") { reader?.jumpChapter(forward: true) }.keyboardShortcut("]")
            // The key only with a reader in front: greyed out, the item still took
            // it from the main window's Back.
            Button("Previous Chapter") { reader?.jumpChapter(forward: false) }
                .keyboardShortcut(reader == nil ? nil : KeyboardShortcut("["))
        }
        .disabled(reader?.isReady != true)
        Divider()
        Group {
            Button("Zoom In") { reader?.zoom(.closer) }.keyboardShortcut("+")
            Button("Zoom Out") { reader?.zoom(.away) }.keyboardShortcut("-")
            Button("Fit to Window") { reader?.zoom(.fit) }.keyboardShortcut("0")
                .disabled(reader?.isBook == true)
        }
        .disabled(reader?.canZoom != true)
        Divider()
        Button(reader?.isBookmarked == true ? "Remove Bookmark" : "Bookmark This Page") { reader?.toggleBookmark() }
            .keyboardShortcut("d")
            .disabled(reader?.isBookmarked == nil)
        Button("Look Up") { window?.lookUp?() }
            .keyboardShortcut("d", modifiers: [.command, .control])
            .disabled(reader?.canLookUp != true)
        Button("Reader Options…") { reader?.showOptions() }
            .disabled(reader?.isReady != true)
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
        case .book(let session): Task { await session.goToChapter(forward: forward) }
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
        case .pages(let session): session.zoomTo?(zoom)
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
        case .book(let session): isReady && session.canBookmark ? session.isShowingBookmarkedPage : nil
        }
    }

    func toggleBookmark() {
        switch self {
        case .pages(let session): session.toggleBookmark()
        case .book(let session): session.toggleBookmark()
        }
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

    func find() {
        switch self {
        case .pages(let session):
            session.openScrubber(fromMenu: false)
            session.showsTextSearch = true
        case .book(let session):
            session.isMenuPresented = false
            session.panel = .search
        }
    }

    func showOptions() {
        switch self {
        case .pages(let session): session.isMenuPresented = true
        case .book(let session):
            session.panel = nil
            session.isMenuPresented = true
        }
    }
}

/// Right-click on a page.
struct MacPageMenu: View {
    let window: MacReadingWindowModel

    var body: some View {
        if let reader = window.reader, reader.isReady {
            if case .book(let session) = reader, let picked = session.textSelection {
                Button("Look Up") { window.lookUp?() }
                if picked.start != nil {
                    Button("Highlight") { session.highlightSelection() }
                }
                Button("Copy") { UIPasteboard.general.string = picked.text }
                if session.readAloudBook != nil, session.edge == nil {
                    Divider()
                    Button("Read Aloud from Here") { window.readAloud?() }
                }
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
            Button("Read Word by Word") { window.pick(.oneWord) }
            if session.readAloudBook != nil, session.edge == nil {
                Button("Read Aloud from Here") { window.readAloud?() }
            }
        }
        Divider()
        Button("Reader Options…") { reader.showOptions() }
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
        .followsAppAppearance()
    }
}
#endif
