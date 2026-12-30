import Foundation

/// The reader's button map, in one place, so the Settings "Remote and
/// Controller" screen, the Controls list at the bottom of the reader
/// options, the first-use hint and docs/CONTROLS.md all say the same thing
/// as the readers do.
///
/// The scheme John chose (docs/READER_CONTROLS.md section 10): one input
/// per action. Play/Pause plays (auto-scroll, or the page-turn timer) and
/// **holding Play/Pause opens the reader options**, which are deliberately
/// not one easy press away. A tap on the touch surface (not a click) shows
/// the page number for a few seconds. Holding Select zooms in, a click
/// zooms out. Menu (Back) closes one layer at a time before leaving.
public enum ReaderControls {
    public struct Entry: Hashable, Sendable, Identifiable {
        /// "Click", "Play/Pause", "Swipe left or right".
        public var input: String
        /// What it does.
        public var action: String
        public var id: String { input }

        public init(_ input: String, _ action: String) {
            self.input = input
            self.action = action
        }
    }

    /// "Hold Play/Pause": the route to the reader options everywhere.
    public static let optionsInput = "Hold Play/Pause"

    /// Siri Remote controls for a reading mode.
    public static func remote(for mode: ReadingMode) -> [Entry] {
        switch mode {
        case .paged:
            return [
                Entry(optionsInput, "Reader options"),
                Entry("Play/Pause", "Turn pages on a timer (start or stop)"),
                Entry("Tap the touch surface", "Show the page number"),
                Entry("Swipe or click left or right", "Turn the page (follows the reading direction)"),
                Entry("Hold left or right", "Flip through pages, faster the longer it's held"),
                Entry("Click up", "Bookmark the page, or remove the bookmark"),
                Entry("Click down", "Page thumbnails"),
                Entry("Click down / up, Half Page zoom", "Next / previous half page; past the last half, the next page"),
                Entry("Swipe while zoomed", "Move the view the way your finger goes (Natural Scrolling reverses it)"),
                Entry("Hold Select", "Zoom in (no need to let go)"),
                Entry("Click", "Zoom out, or retry a page that didn't load"),
                Entry("Click after jumping pages", "Go back to the page you were on"),
                Entry("Menu (Back)", "Close what's open, zoom out, then close the reader"),
            ]
        case .webtoon:
            return [
                Entry(optionsInput, "Reader options"),
                Entry("Play/Pause", "Start or stop auto-scroll"),
                Entry("Tap the touch surface", "Show the page number"),
                Entry("Swipe up or down", "Scroll, with momentum; while auto-scrolling, faster or slower"),
                Entry("Click up or down", "Scroll a step (hold to keep scrolling); while auto-scrolling, faster or slower"),
                Entry("Click left or right", "Previous or next page"),
                Entry("Click", "Retry a page that didn't load"),
                Entry("Click after jumping pages", "Go back to the page you were on"),
                Entry("Menu (Back)", "Close what's open, stop auto-scroll, then close the reader"),
            ]
        }
    }

    /// Book reader (EPUB and text) remote controls.
    public static let bookRemote: [Entry] = [
        Entry(optionsInput, "Reader options"),
        Entry("Swipe or click left or right", "Turn the page"),
        Entry("Click up", "Bookmark the page, or remove the bookmark"),
        Entry("Click down", "Contents: jump to another chapter"),
        Entry("Menu (Back)", "Close the options, then close the book"),
    ]

    /// Game controller buttons (Xbox, PlayStation, MFi, 8BitDo and other
    /// small controllers). Matches `GamepadMapping`.
    public static let gamepad: [Entry] = [
        Entry("☰ Menu / Options / Start", "Reader options"),
        Entry("D-pad", "Navigate: turn pages (page reader; hold to flip fast) or scroll (vertical reader)"),
        Entry("A", "Hold to zoom in (page reader); press to zoom out or retry a page that didn't load"),
        Entry("B", "Back: close what's open, zoom out, stop playing, then close the reader"),
        Entry("Y", "Bookmark the page"),
        Entry("X", "Auto-scroll, or turn pages on a timer"),
        Entry("L1 / R1 (LB / RB)", "Previous or next chapter"),
        Entry("View / Share / Select", "Show the page number"),
        Entry("Either stick", "Scroll smoothly (vertical reader)"),
    ]

    /// Keyboard keys on iPhone and iPad: external keyboards and Bluetooth
    /// page turners or foot pedals, which pair as a keyboard. Matches
    /// `ReaderKeyMapping`. The book reader uses the page reader's keys.
    public static func keyboard(for mode: ReadingMode) -> [Entry] {
        switch mode {
        case .paged:
            return [
                Entry("← / →", "Turn the page on that side (follows the reading direction, like the tap zones)"),
                Entry("↓, Page Down, Space, Enter", "Next page, whatever the reading direction"),
                Entry("↑, Page Up, Shift-Space, Shift-Enter", "Previous page"),
                Entry("Hold a key", "Keep turning pages"),
                Entry("Esc", "Close what's open, zoom out, stop the page timer, then close the reader"),
            ]
        case .webtoon:
            return [
                Entry("↓, Page Down, Space, Enter", "Scroll down a step; while auto-scrolling, faster"),
                Entry("↑, Page Up, Shift-Space, Shift-Enter", "Scroll up a step; while auto-scrolling, slower"),
                Entry("← / →", "Previous or next page"),
                Entry("Hold a key", "Keep scrolling"),
                Entry("Esc", "Close what's open, stop auto-scroll, then close the reader"),
            ]
        }
    }

    /// The Mac's shortcuts, by subject (Help > Keyboard Shortcuts).
    public static let mac: [(title: String, entries: [Entry])] = [
        ("Reading", [
            Entry("← / →", "Turn the page on that side"),
            Entry("Space / ⇧Space", "Next or previous page"),
            Entry("Home / End", "First or last page"),
            Entry("⌘] / ⌘[", "Next or previous chapter"),
            Entry("⌥⌘G", "Go to a page; in books, a printed one where they have them"),
            Entry("⌥⌘P", "Open or close Contents"),
            Entry("⌥⌘B", "Bookmarks in Contents"),
            Entry("⌘F", "Find in a book or PDF"),
            Entry("⌘G / ⇧⌘G", "Next or previous place found in a book"),
            Entry("⌘+ / ⌘- / ⌘0", "Zoom in, out, fit; in a book, bigger or smaller text"),
            Entry("⇧⌘P", "Start or stop the page timer, auto-scroll or One Word"),
            Entry("⌥⌘R", "Read aloud, or pause, in books and PDFs"),
            Entry("⌥⌘I", "Open or close Options"),
            Entry("Esc", "Close what's open, then the reader"),
        ]),
        ("Marks and words", [
            Entry("⌘D", "Bookmark this page"),
            Entry("⇧⌘A / Esc", "Annotate, or stop"),
            Entry("⌃⌘H", "Highlight the picked text"),
            Entry("⌘C", "Copy the picked text"),
            Entry("⌃⌘D", "Look Up at the pointer"),
            Entry("⌥⌘L", "Add the word you looked up, or picked in a book, to the Word List"),
        ]),
        ("Reading window", [
            Entry("⌥⌘1 / ⌥⌘2", "One Word or One Sentence, in books"),
            Entry("⌥⌘3 / ⌥⌘4", "Mini or Tall"),
            Entry("⌥⌘5 / ⌥⌘6", "One Page or Two Pages"),
            Entry("⌥⌘T", "Keep on Top"),
            Entry("⌃⌘F", "Full Screen"),
            Entry("⌘W", "Close the window"),
        ]),
        ("Trackpad and mouse", [
            Entry("Click", "Full screen: keep the controls up, or let them go"),
            Entry("Drag, double-click, triple-click", "Pick text in a book: letters, the word, the paragraph"),
            Entry("Two-finger swipe, wheel", "Turn pages, or scroll a vertical series"),
            Entry("Pinch, double-click", "Zoom a page"),
            Entry("Right-click", "Page actions"),
        ]),
        ("Library", [
            Entry("⌘1", "Home"),
            Entry("⌘2 to ⌘8", "The sidebar's Collection rows, from Updates to Stats"),
            Entry("⌘← / ⌘[", "Back"),
            Entry("⌘F", "Search all servers"),
            Entry("⌘R", "Refresh a library, Favorites or Updates"),
            Entry("⌘N", "New list, with the selected covers; its name is typed in the sidebar"),
            Entry("Drag to the sidebar", "Add covers to a list or Favorites, make a list on Lists, download on Downloads"),
            Entry("Delete, in a list", "Take the selected covers out of it"),
            Entry("⌘Z / ⇧⌘Z", "Undo the last change, or make it again"),
            Entry("⌃⌘S", "Show or hide the sidebar"),
            Entry("⌘,", "Settings"),
        ]),
        ("Covers", [
            Entry("Click / ⌘-click / ⇧-click", "Select one, add or remove one, select the run up to it"),
            Entry("Drag from empty space", "Select what the box touches; with ⌘ as well as the rest"),
            Entry("← → ↑ ↓", "Move the selection; with ⇧ extend it"),
            Entry("Return, double-click", "Read"),
            Entry("Space / ⌘Y", "Quick Look at the selected cover"),
            Entry("⌘A / Esc", "Select all covers, or none"),
            Entry("⌥⌘← / ⌥⌘→", "A library, Favorites or a list as covers, as a table"),
            Entry("⌘+ / ⌘-", "Bigger or smaller covers"),
            Entry("⌘I", "Show or hide the details beside the covers"),
        ]),
        ("Selected covers, series page", [
            Entry("⌘L", "Add to Favorites, or remove"),
            Entry("⇧⌘U", "Mark as read or unread"),
            Entry("⇧⌘D", "Download the next 5 unread chapters of each"),
            Entry("Right-click", "Everything else"),
        ]),
    ]

    /// Chapter list controls on a series page.
    public static let chapterList: [Entry] = [
        Entry("Click", "Read the chapter"),
        Entry("Move right to …, then click", "Chapter options: Mark as Read, Mark as Unread, Mark Previous as Read"),
        Entry("Hold Select on a chapter", "The same chapter options"),
        Entry("More (top of the page)", "Mark the whole series as read or unread"),
    ]

    /// The one-line hint shown the first few times a reader opens.
    public static func hint(for mode: ReadingMode) -> String {
        switch mode {
        case .paged: return "Hold Play/Pause for reader options · Tap to show the page number · Menu closes the reader"
        case .webtoon: return "Hold Play/Pause for reader options · Play/Pause auto-scrolls · Menu closes the reader"
        }
    }

    /// The corner hint shown with the page number: next to a Play/Pause icon.
    public static let hudHint = "Hold for options"

    /// How many reader opens show the hint, unless the reader options are
    /// opened sooner (then it stops showing).
    public static let hintShowCount = 3
}

/// Remembers whether the reader's first-use hint is still needed, per
/// reading mode, on this Apple TV. The hint shows on the first
/// `ReaderControls.hintShowCount` opens of a mode and stops once the reader
/// options have been opened in that mode.
public struct ReaderHintTracker {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ mode: ReadingMode) -> String { "readerHint.\(mode.rawValue).shown" }

    /// Whether to show the hint now. Counts this open as one showing.
    public func takeHint(for mode: ReadingMode) -> Bool {
        let shown = defaults.integer(forKey: key(mode))
        guard shown < ReaderControls.hintShowCount else { return false }
        defaults.set(shown + 1, forKey: key(mode))
        return true
    }

    /// The reader options were opened: the hint did its job.
    public func menuOpened(in mode: ReadingMode) {
        defaults.set(ReaderControls.hintShowCount, forKey: key(mode))
    }

    private static let komaKey = "readerHint.komaSeries"

    /// Whether 4-koma pages were ever read panel by panel in this series.
    public func knowsKoma(_ series: String) -> Bool {
        defaults.stringArray(forKey: Self.komaKey)?.contains(series) == true
    }

    /// Whether to say "Panel by panel" now: once per series.
    public func takeKomaHint(for series: String) -> Bool {
        guard !knowsKoma(series) else { return false }
        defaults.set((defaults.stringArray(forKey: Self.komaKey) ?? []) + [series], forKey: Self.komaKey)
        return true
    }

    public func reset() {
        defaults.removeObject(forKey: Self.komaKey)
        for mode in ReadingMode.allCases { defaults.removeObject(forKey: key(mode)) }
    }
}
