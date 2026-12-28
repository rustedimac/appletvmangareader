#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// A row of Settings as its search knows it. `row` is the row's
/// accessibility identifier (`settingsRow`); tools/check_settings_search.py
/// keeps this list and the rows the same.
struct MacSettingsEntry: Identifiable {
    let row: String
    let title: String
    /// Other words for it.
    var words = ""
    var part = MacSettingsPage.reader
    var reader: ReaderPart?
    /// The row that brings `row`: a switch or choice above it, or the link to
    /// its page. Shown instead while `row` isn't there.
    var under: String?
    /// Not for a guest.
    var isOwners = false
    /// Only for a guest.
    var isGuests = false

    var id: String { "\(part.rawValue).\(reader?.rawValue ?? "").\(row)" }
    /// "Reader, Manga"
    var place: String { [part.title, reader?.title].compactMap { $0 }.joined(separator: ", ") }

    @MainActor static func found(_ typed: String, isGuest: Bool) -> [MacSettingsEntry] {
        let parts = MacSettingsPage.available(isGuest: isGuest)
        return all.filter { parts.contains($0.part) && !(isGuest ? $0.isOwners : $0.isGuests) }.enumerated()
            .compactMap { at, entry in SettingsSearch.rank(typed, name: entry.title, words: entry.words).map { ($0, at, entry) } }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    @MainActor static let all: [MacSettingsEntry] = servers + allReaders + pages(.manga) + pages(.pdf) + books + display + profile + rest
        + ReaderPart.allCases.map { reader($0, "readerDefaults.reset", "Reset \($0.title)…", "defaults") }

    private static let servers = [
        MacSettingsEntry(row: "settings.addServer", title: "Add Server…", words: "kavita komga suwayomi opds login new", part: .servers),
        MacSettingsEntry(row: "settings.addFreeLibrary", title: "Add the Free Library", words: "gutenberg public domain", part: .servers, under: "settings.addServer"),
        MacSettingsEntry(row: "settings.trackers", title: TrackersSettingsView.title, words: "anilist myanimelist mangaupdates mal", part: .servers),
        MacSettingsEntry(row: "settings.servers.awayFromHome", title: "Away from Home", words: "tailscale vpn remote", part: .servers, under: "settings.addServer"),
    ]

    private static func reader(_ part: ReaderPart, _ row: String, _ title: String, _ words: String = "", under: String? = nil,
                               isOwners: Bool = false) -> MacSettingsEntry {
        MacSettingsEntry(row: row, title: title, words: words, reader: part, under: under, isOwners: isOwners)
    }

    private static let allReaders = everyMacs + (LookupModelPick.isEligibleDevice
        ? [reader(.allReaders, "readerDefaults.lookUpModelPick", "Apple Intelligence", "look up ai")] : [])

    private static let everyMacs = [
        reader(.allReaders, "readerDefaults.clickTurnsPages", "Click to Turn Manga Pages", "mouse tap"),
        reader(.allReaders, "tapZones.invert", "Click Zones", "tap zones layout edge kindle invert mouse", under: "readerDefaults.clickTurnsPages"),
        reader(.allReaders, "readerDefaults.scrollTurnsPages", "Two-Finger Swipe Turns Pages", "trackpad scroll gesture"),
        reader(.allReaders, "readerDefaults.hidesPointer", "Hide Pointer While Reading", "mouse cursor"),
        reader(.allReaders, "readerDefaults.doubleTapZoom", ReaderMenuItem.doubleTapZoom.title),
        reader(.allReaders, "readerDefaults.zoomScale", ReaderMenuItem.zoom.touchTitle, "size", under: "readerDefaults.doubleTapZoom"),
        reader(.allReaders, "readerDefaults.directionCue", ReaderMenuItem.directionCue.title),
        reader(.allReaders, "readerDefaults.progressStrip", ReaderMenuItem.progressStrip.title),
        reader(.allReaders, "readerDefaults.keepsSmallOnTop", "Keep Small Windows on Top", "float mini", isOwners: true),
        reader(.allReaders, "readerDefaults.lookUp", ReaderMenuItem.lookUp.title, "dictionary japanese korean words"),
        reader(.allReaders, "readerDefaults.lookUpPageLanguage", ReaderMenuItem.lookUpPageLanguage.title, "look up japanese korean"),
        reader(.allReaders, "readerDefaults.lookUpLanguage", "Translate Into", "look up translation language"),
        reader(.allReaders, "readerDefaults.lookUpHold", "Click-and-Hold Time", "look up long press"),
        reader(.allReaders, "readerDefaults.lookUpChipColors", "Word Chip Colors", "look up"),
        reader(.allReaders, "readerDefaults.lookUpRecents", "Keep Recently Looked Up", "history words"),
        reader(.allReaders, "readerDefaults.lookUpVoice", "Voice", "look up speak speech read aloud speaking rate japanese korean"),
        reader(.allReaders, "readerDefaults.lookUpDictionary", "Dictionary", "look up download meanings"),
        reader(.allReaders, "readerDefaults.preload", "Preload Chapters", "download ahead", isOwners: true),
        reader(.allReaders, "readerDefaults.preloadCache", "Preload Cache", "storage space", under: "readerDefaults.preload", isOwners: true),
    ]

    /// Manga's and PDF's pages have the same rows.
    private static func pages(_ part: ReaderPart) -> [MacSettingsEntry] {
        let koma = [
            reader(part, "readerDefaults.fourKoma", ReaderMenuItem.fourKoma.title, "4-koma strip"),
            reader(part, "readerDefaults.komaView", ReaderMenuItem.komaView.title, "4-koma strip", under: "readerDefaults.fourKoma"),
        ]
        return [
            reader(part, "readerDefaults.mode", ReaderMenuItem.mode.title, "vertical webtoon paged scroll"),
            reader(part, "readerDefaults.direction", ReaderMenuItem.direction.title, "right to left"),
            reader(part, "readerDefaults.layout", ReaderMenuItem.layout.title, "two pages spread single double"),
            reader(part, "readerDefaults.firstPageAlone", ReaderMenuItem.firstPageAlone.title, "spread first"),
            reader(part, "readerDefaults.splitWidePages", ReaderMenuItem.splitWidePages.title, "spread"),
        ] + (part == .manga ? koma : []) + [
            reader(part, "readerDefaults.fit", ReaderMenuItem.fit.title, "size width height"),
            reader(part, "readerDefaults.cropBorders", ReaderMenuItem.cropBorders.title, "margins white edges"),
            reader(part, "readerDefaults.background", ReaderMenuItem.background.title, "color black white"),
            reader(part, "readerDefaults.dimInDarkMode", ReaderMenuItem.dimInDarkMode.title, "night brightness"),
            reader(part, "readerDefaults.webtoonWidth", ReaderMenuItem.webtoonWidth.title, "vertical webtoon"),
            reader(part, "readerDefaults.webtoonScrollStep", "Scroll per Click", "vertical webtoon"),
            reader(part, "readerDefaults.picturePresets", "Picture Presets", "color"),
            reader(part, "readerDefaults.brightness", PictureMenuItem.brightness.title, "picture dark light"),
            reader(part, "readerDefaults.contrast", PictureMenuItem.contrast.title, "picture"),
            reader(part, "readerDefaults.color", PictureMenuItem.color.title, "picture saturation gray"),
            reader(part, "readerDefaults.tint", PictureMenuItem.tint.title, "picture sepia warm"),
            reader(part, "readerDefaults.tone", PictureMenuItem.tone.title, "picture scan yellow"),
            reader(part, "readerDefaults.denoise", PictureMenuItem.denoise.title, "picture noise"),
            reader(part, "readerDefaults.sharpen", PictureMenuItem.sharpen.title, "picture blurry"),
            reader(part, "readerDefaults.upscaling", PictureMenuItem.upscaling.title, "picture resolution"),
        ]
    }

    private static let books = [
        reader(.books, "readerDefaults.fonts", "Fonts", "typeface serif sans japanese korean chinese"),
        reader(.books, "readerDefaults.textSize", "Text Size", "font bigger smaller large"),
        reader(.books, "readerDefaults.lineSpacing", "Line Spacing", "font"),
        reader(.books, "readerDefaults.bookTheme", "Theme", "color dark light sepia"),
        reader(.books, "readerDefaults.bookLightTheme", "Light Theme", "color sepia", under: "readerDefaults.bookTheme"),
        reader(.books, "readerDefaults.bookDarkTheme", "Dark Theme", "color black gray night", under: "readerDefaults.bookTheme"),
        reader(.books, "readerDefaults.bookBoldText", "Bold Text", "font"),
        reader(.books, "readerDefaults.bookPublisherStyles", "Publisher Styles", "font original look"),
        reader(.books, "readerDefaults.bookMargins", "Margins", "edges width"),
        reader(.books, "readerDefaults.bookIndent", "First-line Indent", "paragraph"),
        reader(.books, "readerDefaults.bookHyphenation", "Hyphenation", "split words"),
        reader(.books, "readerDefaults.bookDirection", "Book Direction", "right to left"),
        reader(.books, "readerDefaults.wordsPerMinute", "Word by Word Speed", "wpm fast"),
        reader(.books, "readerDefaults.timesWordLength", "Timing by Word Length", "word by word"),
        reader(.books, "readerDefaults.bookWriting", "Book Writing", "vertical horizontal japanese"),
    ]

    private static func display(_ row: String, _ title: String, _ words: String = "", under: String? = nil, isOwners: Bool = false) -> MacSettingsEntry {
        MacSettingsEntry(row: row, title: title, words: words, part: .display, under: under, isOwners: isOwners)
    }

    private static let display = [
        display("settings.appearance", "Appearance", "dark light mode theme night"),
        display("settings.backdropMotion", "Moving Backdrop", "animation motion"),
        display("settings.keepScreenOn", "Keep Screen On", "sleep dim awake"),
        display("settings.customizeHome", "Customize Home", "rows order"),
        display("homeLayout.continueStyle", "Continue Reading", "home cards posters", under: "settings.customizeHome"),
        display("homeLayout.serverRows", "Server Rows", "home merged", under: "settings.customizeHome"),
        display("homeLayout.serverLabel", "Server Name", "posters covers", under: "settings.customizeHome"),
        display("browse.density", "Poster Size", "covers bigger smaller", under: "settings.customizeHome"),
        display("browse.showsPercent", "Show Percentage Read", "posters covers progress", under: "settings.customizeHome"),
        display("browse.showsAuthor", "Show Author", "posters covers", under: "settings.customizeHome"),
        display("browse.showsFavoriteMark", "Show Favorite Mark", "posters covers heart", under: "settings.customizeHome"),
        display("browse.fillReleaseGaps", "Fill Release Gaps", "group scanlation", under: "settings.customizeHome"),
        display("browse.bookmarksSection", "Bookmarks", "series page", under: "settings.customizeHome"),
        display("browse.groupByVolume", "Group by Volume", "series page", under: "settings.customizeHome"),
        display("browse.chapterLayout", "Chapter Layout", "series page grid list", under: "settings.customizeHome"),
        display("browse.chapterOrder", "Chapter Order", "series page newest oldest", under: "settings.customizeHome"),
        display("settings.libraryDefaults", "Library Defaults"),
        display("libraryDefaults.sort", "Sort By", "library order", under: "settings.libraryDefaults"),
        display("libraryFilter.read", "Read Progress", "library filter unread finished", under: "settings.libraryDefaults"),
        display("libraryDefaults.gridOrder", "Shelf Direction", "library right to left", under: "settings.libraryDefaults"),
        display("settings.notifications", "Notifications", "new chapters alerts badge", isOwners: true),
        display("settings.searchResults", "Results", "search merged by server", isOwners: true),
        display("settings.keepRecentSearches", "Keep Recent Searches", "history", isOwners: true),
        display("settings.searchFilters", "Search Filters", isOwners: true),
        display("settings.lists.sort", "Sort", "lists order", isOwners: true),
        display("settings.lists.order", "Order", "lists sort", under: "settings.lists.sort", isOwners: true),
        display("settings.lists.skipsFinished", "Start Reading Skips Finished Series", "lists", isOwners: true),
        display("settings.lists.moveOnAfter", "Next Series After", "lists", isOwners: true),
        display("settings.lists.offersFavorites", "Ask to Add to Favorites", "lists", isOwners: true),
    ]

    private static func owner(_ part: MacSettingsPage, _ row: String, _ title: String, _ words: String = "", under: String? = nil) -> MacSettingsEntry {
        MacSettingsEntry(row: row, title: title, words: words, part: part, under: under, isOwners: true)
    }

    private static let profile = [
        owner(.profile, "settings.profileCard", "Name and Picture", "profile avatar user"),
        owner(.profile, "settings.content", ContentSettingsView.title, "parental pin age limit nsfw hide blur genres"),
        owner(.profile, "settings.forgotPIN", "Forgot Parental PIN?", "reset", under: "settings.content"),
        owner(.profile, "settings.sharedDevice", "Shared Device", "profiles family people"),
        owner(.profile, "settings.switchProfile", "Switch Profile", "user", under: "settings.sharedDevice"),
        owner(.profile, "settings.manageProfiles", "Manage Profiles", "user add", under: "settings.sharedDevice"),
        owner(.profile, "settings.startGuest", "Read as Guest", "visitor", under: "settings.sharedDevice"),
        MacSettingsEntry(row: "settings.endGuest", title: "End Guest Session", words: "stop", part: .profile, isGuests: true),
    ]

    private static let rest = [
        owner(.history, "settings.readingGoals", "Reading Goals", "streak minutes daily"),
        owner(.history, "settings.exportReadingLog", "Export Reading Log…", "csv"),
        owner(.history, "settings.exportFinishedBooks", "Export Finished Books…", "csv storygraph"),
        owner(.history, "settings.showStats", "Show Stats", "statistics"),
        owner(.history, "settings.pauseStats", "Pause Stats", "statistics private incognito"),
        owner(.history, "settings.clearHistory", "Clear History and Stats…", "delete remove"),
        owner(.sync, "sync.service", "Sync With", "icloud google drive cloud"),
        owner(.sync, "icloud.syncNow", "Sync Now", under: "sync.service"),
        owner(.sync, "googleDrive.signOut", "Sign Out", "google drive", under: "sync.service"),
        owner(.sync, "icloud.backup", "Back Up and Restore", "export import file"),
        owner(.files, "settings.folders", "Folders", "local smb network add"),
        owner(.files, "settings.addFolder", "Add Folder…", "local smb network", under: "settings.folders"),
        owner(.files, "settings.downloads", "Downloads", "offline"),
        owner(.files, "settings.downloads.cellular", "Download over Personal Hotspot", under: "settings.downloads"),
        owner(.files, "settings.downloads.limit", "Storage Limit", "space", under: "settings.downloads"),
        owner(.files, "settings.downloads.deleteAll", "Delete All Downloads", "space remove", under: "settings.downloads"),
        owner(.files, "settings.downloads.lookAheadCache", "Look-Ahead Cache", under: "settings.downloads"),
        owner(.files, "settings.downloads.removeAfterReading", "Remove After Reading", under: "settings.downloads"),
        owner(.files, "settings.downloads.keepNextUnread", "Keep Next Chapters Downloaded", under: "settings.downloads"),
        owner(.files, "settings.downloads.autoNew", "Auto-Download New Chapters", "favorites automatic", under: "settings.downloads"),
        MacSettingsEntry(row: "settings.guides", title: "Guides", words: "help how to", part: .about),
        MacSettingsEntry(row: "settings.acknowledgements", title: "Acknowledgements", words: "credits licenses", part: .about),
    ]
}

/// The row a search leads to: the page scrolls to it and it lights up for a moment.
@MainActor @Observable
final class MacSettingsReveal {
    static let shared = MacSettingsReveal()

    /// Counts what was asked for; `entry` is the last, until a page has taken it.
    fileprivate(set) var asks = 0
    @ObservationIgnored fileprivate(set) var entry: MacSettingsEntry?
    fileprivate(set) var lit: String?
    /// Counts the pages that didn't have the row: the window goes back to the
    /// part's first page, which takes `entry` then.
    fileprivate(set) var misses = 0
    @ObservationIgnored fileprivate var present: Set<String> = []

    func forget() { entry = nil }

    func show(_ entry: MacSettingsEntry) {
        self.entry = entry
        asks += 1
    }

    fileprivate func scroll(_ page: ScrollViewProxy) async {
        guard entry != nil else { return }
        // The page may have come a moment ago; the one it replaces is cancelled
        // meanwhile and must leave the request to it.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled, let entry else { return }
        self.entry = nil
        for row in [entry.under, entry.row].compactMap({ $0 }) { page.scrollTo(row, anchor: .center) }
        try? await Task.sleep(for: .milliseconds(120))
        guard let row = [entry.row, entry.under].compactMap({ $0 }).first(where: present.contains) else {
            self.entry = entry
            misses += 1
            return
        }
        lit = row
        try? await Task.sleep(for: .seconds(1.2))
        if lit == row { lit = nil }
    }
}

/// On a form: scrolls to what a search asked for.
struct MacSettingsScroll: ViewModifier {
    @Environment(\.isMacSettings) private var isMacSettings

    func body(content: Content) -> some View {
        if isMacSettings {
            ScrollViewReader { page in
                content.task(id: MacSettingsReveal.shared.asks) { await MacSettingsReveal.shared.scroll(page) }
            }
        } else { content }
    }
}

struct MacSettingsRow: ViewModifier {
    let row: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let reveal = MacSettingsReveal.shared, isLit = reveal.lit == row
        content
            .listRowBackground(isLit ? AppColor.tintSoft : nil)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: isLit)
            .onAppear { reveal.present.insert(row) }
            .onDisappear { reveal.present.remove(row) }
            .id(row)
    }
}

/// The field on top of the sidebar.
struct MacSettingsField: View {
    @Binding var text: String
    let submit: () -> Void
    /// Command-F's asks.
    let asks: Int
    @FocusState private var takesKeys: Bool
    @State private var hasKeys = false

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(panelName: "magnifyingglass").imageScale(.small).foregroundStyle(.secondary)
            TextField("Search", text: $text, prompt: Text("Search").foregroundStyle(Color.primary.opacity(0.6)))
                .textFieldStyle(.plain)
                .font(SettingsFieldFont.text)
                .autocorrectionDisabled()
                .characterLimit(.search, text: $text)
                .focused($takesKeys)
                .onSubmit(submit)
                .accessibilityIdentifier("mac.settings.search")
            if !text.isEmpty {
                Button { text = "" } label: { Image(panelName: "xmark.circle.fill").imageScale(.small).foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .help("Clear the search")
                    .accessibilityLabel("Clear the Search")
                    .accessibilityIdentifier("mac.settings.search.clear")
            }
        }
        .font(AppFont.ui(.body))
        .padding(.horizontal, Space.s)
        .frame(height: MacWindowMetrics.sidebarRow)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: Radius.small))
        .background { MacFieldKeys { hasKeys = $0 }.accessibilityHidden(true) }
        .background { if hasKeys { Color.clear.closesOnEscape { text = ""; UIResponder.endTyping() } } }
        .overlay { if hasKeys { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(AppColor.tintFill, lineWidth: 2) } } // chrome-ok: a text field's focus ring
        // A dialog may have taken them without a word to the focus state.
        .onChange(of: asks) {
            takesKeys = false
            Task {
                takesKeys = true
                try? await Task.sleep(for: .milliseconds(50))
                (UIResponder.withTheKeys as? UITextField)?.selectAll(nil) // typing starts over
            }
        }
        // A row was opened: the keys, Command-Z too, are the page's.
        .onChange(of: MacSettingsReveal.shared.asks) { takesKeys = false; UIResponder.endTyping() }
    }
}
#endif
