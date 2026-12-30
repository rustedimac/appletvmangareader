/// The Mac's menu keys, in one place so a test can tell two commands in a
/// window never share one. Help > Keyboard Shortcuts (`ReaderControls.mac`) and
/// docs/CONTROLS.md list them all. Plain keys are `ReaderKey`'s.
public enum MacKey: CaseIterable, Sendable {
    // Every window
    case settings, find
    // Main window
    case newList, home, row2, row3, row4, row5, row6, row7, row8
    case back, backBracket, refresh, asCovers, asTable, biggerCovers, smallerCovers, quickLook, details, favorite, markRead, download
    // Reading window
    case nextChapter, previousChapter, zoomIn, zoomOut, fit
    case findNext, findPrevious, goToPage, pages, bookmarks, options, play, annotate, readAloud
    case bookmark, lookUp, highlight, saveWord
    case oneWord, oneSentence, mini, tall, onePage, twoPages, keepOnTop

    public enum Window: Sendable { case every, main, reading }

    /// Modifiers in menu order, then the key.
    public var keys: String { entry.keys }
    public var window: Window { entry.window }

    /// The Collection rows of the main window's sidebar, from its top.
    public static let rows: [MacKey] = [.row2, .row3, .row4, .row5, .row6, .row7, .row8]

    private var entry: (keys: String, window: Window) {
        switch self {
        case .settings: ("⌘,", .every)
        case .find: ("⌘F", .every)
        case .newList: ("⌘N", .main)
        case .home: ("⌘1", .main)
        case .row2: ("⌘2", .main)
        case .row3: ("⌘3", .main)
        case .row4: ("⌘4", .main)
        case .row5: ("⌘5", .main)
        case .row6: ("⌘6", .main)
        case .row7: ("⌘7", .main)
        case .row8: ("⌘8", .main)
        case .back: ("⌘←", .main)
        case .backBracket: ("⌘[", .main)
        case .refresh: ("⌘R", .main)
        case .asCovers: ("⌥⌘←", .main)
        case .asTable: ("⌥⌘→", .main)
        case .biggerCovers: ("⌘+", .main)
        case .smallerCovers: ("⌘-", .main)
        case .quickLook: ("⌘Y", .main)
        case .details: ("⌘I", .main)
        case .favorite: ("⌘L", .main)
        case .markRead: ("⇧⌘U", .main)
        case .download: ("⇧⌘D", .main)
        case .nextChapter: ("⌘]", .reading)
        case .previousChapter: ("⌘[", .reading)
        case .zoomIn: ("⌘+", .reading)
        case .zoomOut: ("⌘-", .reading)
        case .fit: ("⌘0", .reading)
        case .findNext: ("⌘G", .reading)
        case .findPrevious: ("⇧⌘G", .reading)
        case .goToPage: ("⌥⌘G", .reading)
        case .pages: ("⌥⌘P", .reading)
        case .bookmarks: ("⌥⌘B", .reading)
        case .options: ("⌥⌘I", .reading)
        case .play: ("⇧⌘P", .reading)
        case .annotate: ("⇧⌘A", .reading)
        case .readAloud: ("⌥⌘R", .reading)
        case .bookmark: ("⌘D", .reading)
        case .lookUp: ("⌃⌘D", .reading)
        case .highlight: ("⌃⌘H", .reading)
        case .saveWord: ("⌥⌘L", .reading)
        case .oneWord: ("⌥⌘1", .reading)
        case .oneSentence: ("⌥⌘2", .reading)
        case .mini: ("⌥⌘3", .reading)
        case .tall: ("⌥⌘4", .reading)
        case .onePage: ("⌥⌘5", .reading)
        case .twoPages: ("⌥⌘6", .reading)
        case .keepOnTop: ("⌥⌘T", .reading)
        }
    }
}
