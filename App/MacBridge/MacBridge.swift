import AppKit

@objc(MacBridge) final class MacBridge: NSObject, MacBridging {
    /// The names each window's frame is saved under (`NSWindow.saveFrame`).
    private let names = NSMapTable<NSWindow, NSArray>.weakToStrongObjects()
    private let onTop = NSHashTable<NSWindow>.weakObjects()
    /// Waits for a window to leave full screen.
    private let afterFullScreen = NSMapTable<NSWindow, Work>.weakToStrongObjects()

    private final class Work: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    override required init() {
        super.init()
        let center = NotificationCenter.default
        for moved in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            center.addObserver(self, selector: #selector(frameChanged), name: moved, object: nil)
        }
        center.addObserver(self, selector: #selector(leftFullScreen), name: NSWindow.didExitFullScreenNotification, object: nil)
    }

    func window(titled title: String) -> NSObject? {
        NSApp.windows.first { $0.title == title }
    }

    func place(_ window: NSObject, names: [String], usesSaved: Bool, size: CGSize, minimum: CGSize, corner: Int) {
        guard let window = window as? NSWindow else { return }
        if window.styleMask.contains(.fullScreen) {
            afterFullScreen.setObject(Work { [weak self, weak window] in
                guard let self, let window else { return }
                self.place(window, names: names, usesSaved: usesSaved, size: size, minimum: minimum, corner: corner)
            }, forKey: window)
            window.toggleFullScreen(nil)
            return
        }
        // The way there isn't a frame to keep under the last names.
        self.names.removeObject(forKey: window)
        window.contentMinSize = minimum
        if !usesSaved || !names.contains(where: { window.setFrameUsingName($0) }) {
            window.setFrame(frame(for: window, size: size, corner: corner), display: true)
        }
        stepAside(window)
        self.names.setObject(names as NSArray, forKey: window)
        save(window)
    }

    func setOnTop(_ window: NSObject, _ isOnTop: Bool) {
        guard let window = window as? NSWindow else { return }
        if isOnTop { onTop.add(window) } else { onTop.remove(window) }
        guard !window.styleMask.contains(.fullScreen) else { return } // `leftFullScreen`
        window.level = isOnTop ? .floating : .normal
        window.collectionBehavior = isOnTop ? [.canJoinAllSpaces, .fullScreenAuxiliary] : .fullScreenPrimary
    }

    func setButtonsHidden(_ window: NSObject, _ hidden: Bool) {
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            (window as? NSWindow)?.standardWindowButton(button)?.isHidden = hidden
        }
    }

    func toggleFullScreen(_ window: NSObject) {
        guard let window = window as? NSWindow else { return }
        if !window.styleMask.contains(.fullScreen) {
            // A window on every desktop can't take one over.
            window.level = .normal
            window.collectionBehavior = .fullScreenPrimary
        }
        window.toggleFullScreen(nil)
    }

    // MARK: Frames

    private func frame(for window: NSWindow, size: CGSize, corner: Int) -> NSRect {
        let screen = (window.screen ?? .main)?.visibleFrame ?? window.frame
        let edge: CGFloat = 24
        let width = min(size.width, screen.width)
        let height = size.height == 0 ? screen.height : min(size.height, screen.height)
        let x = corner == 0 ? screen.midX - width / 2 : screen.maxX - width - edge
        let y = corner == 0 ? screen.midY - height / 2 : corner == 1 ? screen.maxY - height - edge : screen.minY + edge
        return NSRect(x: max(screen.minX, x), y: max(screen.minY, y), width: width, height: height)
    }

    /// Off a window that sits exactly there already.
    private func stepAside(_ window: NSWindow) {
        while NSApp.windows.contains(where: { $0 !== window && $0.isVisible && $0.frame.origin == window.frame.origin }) {
            window.setFrameOrigin(NSPoint(x: window.frame.origin.x + 28, y: window.frame.origin.y - 28))
        }
    }

    private func save(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let names = names.object(forKey: window) as? [String] else { return }
        for name in names { window.saveFrame(usingName: name) }
    }

    @objc private func frameChanged(_ note: Notification) {
        if let window = note.object as? NSWindow { save(window) }
    }

    @objc private func leftFullScreen(_ note: Notification) {
        guard let window = note.object as? NSWindow else { return }
        if onTop.contains(window) { setOnTop(window, true) }
        let work = afterFullScreen.object(forKey: window)
        afterFullScreen.removeObject(forKey: window)
        work?.run()
    }
}
