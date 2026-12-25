import Foundation

/// What the app asks of AppKit on the Mac (docs/MAC.md, "Windows"). Mac
/// Catalyst can't call AppKit, so `MacBridge.bundle` does, loaded from the
/// app's PlugIns. A window is handed around as the object `window(titled:)`
/// returned.
@objc(MacBridging) protocol MacBridging: NSObjectProtocol {
    init()

    func window(titled title: String) -> NSObject?

    /// Gives the window its saved frame (the first of `names` that has one),
    /// or `size` at `corner` (0 the middle, 1 top right, 2 bottom right; a
    /// height of 0 fills the screen's). Its frame is saved under every one of
    /// `names` from here on. Leaves full screen first.
    func place(_ window: NSObject, names: [String], usesSaved: Bool, size: CGSize, minimum: CGSize, corner: Int)

    /// Above other apps' windows, on every desktop.
    func setOnTop(_ window: NSObject, _ onTop: Bool)

    /// Close, minimize and zoom.
    func setButtonsHidden(_ window: NSObject, _ hidden: Bool)

    func toggleFullScreen(_ window: NSObject)
}
