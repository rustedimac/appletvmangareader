import Foundation

// MARK: Hardware keys (iPhone and iPad)

/// A key the readers act on: external keyboards, Bluetooth page turners
/// and foot pedals (which pair as a keyboard and send arrows, Page Up /
/// Page Down, Space or Enter, depending on their mode switch), and on
/// iPhone and iPad a game controller's d-pad, which is treated as the
/// arrow keys.
public enum ReaderKey: String, CaseIterable, Sendable {
    case left
    case right
    case up
    case down
    case space
    case pageUp
    case pageDown
    /// Return, or Enter on a number pad.
    case enter
    case escape
    /// The Mac only.
    case home
    case end
}

/// What a key press does in a reader.
public enum ReaderKeyAction: Hashable, Sendable {
    /// Page and book readers: turn as if that side of the screen was pressed.
    case turn(ScreenDirection)
    /// Vertical reader: scroll one step down (forward) or up.
    case scroll(forward: Bool)
    /// Vertical reader: the next or previous page's top to the top.
    case jumpPage(forward: Bool)
    /// The chapter's (a book's) last page, or its first.
    case jumpToEnd(forward: Bool)
    /// Close what's open (Look Up, the options), zoom out, stop auto-scroll
    /// or the page timer, otherwise close the reader.
    case back
}

/// Which key does what in the readers. Kept out of the UI so the mapping is
/// unit tested and the same in every reader (docs/CONTROLS.md, "Keyboards
/// and page turners").
///
/// - **Left / Right** are sides of the screen, like the tap zones and the
///   Siri Remote: in a right-to-left book Left goes forward. The vertical
///   reader is never mirrored: Right is the next page.
/// - **Down, Page Down, Space, Enter** always go forward and **Up, Page Up,
///   Shift-Space, Shift-Enter** always go back, whatever the reading
///   direction, so a pedal's "next" stays "next" in manga.
/// - With the reader options open only Escape does anything, so the keys
///   stay with the options.
public enum ReaderKeyMapping {
    public static func action(for key: ReaderKey, shift: Bool = false, mode: ReadingMode,
                              direction: ReadingDirection, menuOpen: Bool = false) -> ReaderKeyAction? {
        if key == .escape { return .back }
        if menuOpen { return nil }
        if key == .home || key == .end { return .jumpToEnd(forward: key == .end) }
        switch mode {
        case .paged:
            let forward = ReaderTouch.forwardScreenDirection(direction)
            let backward: ScreenDirection = forward == .left ? .right : .left
            switch key {
            case .left: return .turn(.left)
            case .right: return .turn(.right)
            case .down, .pageDown: return .turn(forward)
            case .up, .pageUp: return .turn(backward)
            case .space, .enter: return .turn(shift ? backward : forward)
            case .escape, .home, .end: return nil
            }
        case .webtoon:
            switch key {
            case .left: return .jumpPage(forward: false)
            case .right: return .jumpPage(forward: true)
            case .down, .pageDown: return .scroll(forward: true)
            case .up, .pageUp: return .scroll(forward: false)
            case .space, .enter: return .scroll(forward: !shift)
            case .escape, .home, .end: return nil
            }
        }
    }

    /// Seconds a key is held before it starts repeating.
    public static let repeatDelay = 0.4

    /// Seconds between repeats while a key stays held, or nil for keys that
    /// act once per press. The app times repeats itself, so the pace is
    /// the same on every keyboard and pedal.
    public static func repeatInterval(for action: ReaderKeyAction) -> Double? {
        switch action {
        case .turn: return 0.2
        case .scroll: return 0.18
        case .jumpPage: return 0.3
        case .jumpToEnd, .back: return nil
        }
    }
}

/// A game controller's d-pad and B as reader keys, for iPhone and iPad
/// (Apple TV turns them into remote presses by itself). The d-pad is the
/// arrow keys, so it follows the same rules; B goes back like Escape, as
/// Menu does on Apple TV. A is the remote's click (`GamepadButton.buttonA`),
/// as on Apple TV.
public enum GamepadKeys {
    public static let buttonB = ReaderKey.escape

    /// The arrow key for a d-pad position (-1...1 on each axis, up and
    /// right positive, as GameController reports it), or nil at rest.
    /// Diagonals go to the axis pushed further; a tie goes sideways.
    public static func dpadKey(x: Double, y: Double) -> ReaderKey? {
        guard max(abs(x), abs(y)) >= 0.5 else { return nil }
        if abs(x) >= abs(y) { return x > 0 ? .right : .left }
        return y > 0 ? .up : .down
    }
}
