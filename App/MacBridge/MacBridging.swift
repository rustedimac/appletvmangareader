import Foundation

/// What the app asks of AppKit on the Mac (docs/MAC.md, "Windows"). Mac
/// Catalyst can't call AppKit, so `MacBridge.bundle` does, loaded from the
/// app's PlugIns. A window is handed around as the object `window(titled:)`
/// returned.
@objc(MacBridging) protocol MacBridging: NSObjectProtocol {
    init()

    func window(titled title: String) -> NSObject?

    /// The next new window stays invisible until `place`, so it doesn't show
    /// at SwiftUI's size first.
    func hideNextWindow()

    /// Gives the window its saved frame (the first of `names` that has one),
    /// or `size` at `corner` (0 the middle, 1 top right, 2 bottom right; a
    /// height of 0 fills the screen's). Its frame is saved under every one of
    /// `names` from here on. Leaves full screen first.
    func place(_ window: NSObject, names: [String], usesSaved: Bool, size: CGSize, minimum: CGSize, corner: Int)

    /// Above other apps' windows, on every desktop.
    func setOnTop(_ window: NSObject, _ onTop: Bool)

    /// Close, minimize and zoom, with their middle that far from the window's
    /// top; 0 is AppKit's own place.
    func setButtons(_ window: NSObject, hidden: Bool, middle: CGFloat)

    /// Moves the window with the pointer, from the press being handled now.
    func drag(_ window: NSObject)
    /// The pointer's shape: the I-beam over text, or the arrow.
    func setTextPointer(_ isOverText: Bool)
    /// The arrows of an edge that is dragged left and right.
    func setResizePointer()

    func toggleFullScreen(_ window: NSObject)

    /// Tells of each right-click (or ⌃-click) in a window with a title bar
    /// before the app gets it: UIKit gives that button to no gesture. The
    /// window's title, and the place from its top left.
    func onSecondaryPress(_ action: @escaping (String, CGPoint) -> Void)

    /// The up or down arrow, before a text field takes it; true: it was used.
    func onVerticalArrow(_ action: @escaping (_ isDown: Bool) -> Bool)

    /// The window stays when it's asked to close, by its button or ⌘W, and `ask`
    /// runs instead; nil lets it close again.
    func askBeforeClosing(_ window: NSObject, _ ask: (() -> Void)?)

    /// Until it moves.
    func hidePointer()

    /// The last key or click was the up arrow. Kept: by the time a page
    /// changes, the press is over.
    var cameByUpArrow: Bool { get }
    /// What runs now was started with a key, not picked with the mouse.
    var isFromKey: Bool { get }
}
