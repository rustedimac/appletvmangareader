import AppKit

@objc(MacBridge) final class MacBridge: NSObject, MacBridging {
    /// The names each window's frame is saved under (`NSWindow.saveFrame`).
    private let names = NSMapTable<NSWindow, NSArray>.weakToStrongObjects()
    private let onTop = NSHashTable<NSWindow>.weakObjects()
    /// Asked for a window that must not show before `place`.
    private var hidesNext = false
    private let hidden = NSHashTable<NSWindow>.weakObjects()
    /// How far down the middle of a window's buttons is, where the reader's
    /// top bar has them beside it.
    private let buttonsMiddle = NSMapTable<NSWindow, NSNumber>.weakToStrongObjects()
    /// Waits for a window to leave full screen.
    private let afterFullScreen = NSMapTable<NSWindow, Work>.weakToStrongObjects()

    private(set) var cameByUpArrow = false
    var isFromKey: Bool { NSApp.currentEvent?.type == .keyDown }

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
        center.addObserver(self, selector: #selector(entersFullScreen), name: NSWindow.willEnterFullScreenNotification, object: nil)
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            self?.cameByUpArrow = event.type == .keyDown && event.keyCode == 126
            return event
        }
        center.addObserver(self, selector: #selector(leftFullScreen), name: NSWindow.didExitFullScreenNotification, object: nil)
    }

    func window(titled title: String) -> NSObject? {
        NSApp.windows.first { $0.title == title }
    }

    func hideNextWindow() {
        // At launch the next one is the main window.
        guard NSApp.windows.contains(where: \.isVisible) else { return }
        hidesNext = true
        // No window came, or it was never placed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.hidesNext = false
            self?.hidden.allObjects.forEach { self?.reveal($0) }
        }
    }

    private func reveal(_ window: NSWindow) {
        window.alphaValue = 1
        hidden.remove(window)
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
        reveal(window)
        self.names.setObject(names as NSArray, forKey: window)
        save(window)
    }

    func setOnTop(_ window: NSObject, _ isOnTop: Bool) {
        guard let window = window as? NSWindow else { return }
        if isOnTop { onTop.add(window) } else { onTop.remove(window) }
        guard !window.styleMask.contains(.fullScreen) else { return } // `leftFullScreen`
        window.level = isOnTop ? .floating : .normal
        window.collectionBehavior = isOnTop ? [.canJoinAllSpaces, .fullScreenPrimary] : .fullScreenPrimary
    }

    func setButtons(_ window: NSObject, hidden: Bool, middle: CGFloat) {
        guard let window = window as? NSWindow else { return }
        for button in buttons(of: window) { button.isHidden = hidden }
        buttonsMiddle.setObject(middle as NSNumber, forKey: window)
        alignButtons(window)
        // AppKit lays it out again at other times too, as when the window's name changes.
        guard let titleBar = buttons(of: window).first?.superview?.superview else { return }
        titleBar.postsFrameChangedNotifications = true
        let changed = NSView.frameDidChangeNotification
        NotificationCenter.default.removeObserver(self, name: changed, object: titleBar)
        NotificationCenter.default.addObserver(self, selector: #selector(titleBarChanged), name: changed, object: titleBar)
    }

    @objc private func titleBarChanged(_ note: Notification) {
        guard let window = (note.object as? NSView)?.window else { return }
        // AppKit moves the buttons after it, without a word: at once or a turn later.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            self?.alignButtons(window)
            DispatchQueue.main.async { self?.alignButtons(window) }
        }
    }

    private func buttons(of window: NSWindow) -> [NSButton] {
        [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
    }

    /// AppKit lays the title bar out again at every resize.
    private func alignButtons(_ window: NSWindow) {
        guard let middle = buttonsMiddle.object(forKey: window)?.doubleValue,
              !window.styleMask.contains(.fullScreen),
              let bar = buttons(of: window).first?.superview, let holder = bar.superview else { return }
        let height = middle == 0 ? window.frame.height - window.contentLayoutRect.height : middle * 2
        holder.frame = NSRect(x: 0, y: window.frame.height - height, width: window.frame.width, height: height)
        for (i, button) in buttons(of: window).enumerated() {
            let size = button.frame.height
            // As far from the side as AppKit has them, or as far as from the top bar.
            button.setFrameOrigin(NSPoint(x: (middle == 0 ? 9 : 20) + CGFloat(i) * 23, y: (height - size) / 2))
        }
    }

    func drag(_ window: NSObject) {
        if let event = NSApp.currentEvent { (window as? NSWindow)?.performDrag(with: event) }
    }

    func setTextPointer(_ isOverText: Bool) { (isOverText ? NSCursor.iBeam : .arrow).set() }

    func setResizePointer() { NSCursor.resizeLeftRight.set() }

    func onSecondaryPress(_ action: @escaping (String, CGPoint) -> Void) {
        NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            if let window = event.window, window.styleMask.contains(.titled),
               event.type == .rightMouseDown || event.modifierFlags.contains(.control) {
                action(window.title, CGPoint(x: event.locationInWindow.x, y: window.frame.height - event.locationInWindow.y))
            }
            return event
        }
    }

    func onVerticalArrow(_ action: @escaping (_ isDown: Bool) -> Bool) {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 125 || event.keyCode == 126,
                  event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return event }
            return action(event.keyCode == 125) ? nil : event
        }
    }

    /// In front of the window's own delegate, which gets everything else. A
    /// window doesn't keep its delegate: this does.
    private var closing: Closing?

    private final class Closing: NSObject, NSWindowDelegate {
        weak var window: NSWindow?
        let own: NSWindowDelegate?
        let ask: () -> Void

        init(_ window: NSWindow, _ ask: @escaping () -> Void) {
            (self.window, own, self.ask) = (window, window.delegate, ask)
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            ask()
            return false
        }
        override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || own?.responds(to: selector) == true }
        override func forwardingTarget(for selector: Selector!) -> Any? { own }
    }

    func askBeforeClosing(_ window: NSObject, _ ask: (() -> Void)?) {
        if let closing, closing.window?.delegate === closing { closing.window?.delegate = closing.own }
        closing = nil
        guard let window = window as? NSWindow, let ask else { return }
        closing = Closing(window, ask)
        window.delegate = closing
    }

    func toggleFullScreen(_ window: NSObject) {
        (window as? NSWindow)?.toggleFullScreen(nil)
    }

    /// Also by the green button and View > Enter Full Screen.
    @objc private func entersFullScreen(_ note: Notification) {
        guard let window = note.object as? NSWindow, onTop.contains(window) else { return }
        // A window on every desktop can't take one over. `leftFullScreen` puts it back.
        window.level = .normal
        window.collectionBehavior = .fullScreenPrimary
    }

    func hidePointer() { NSCursor.setHiddenUntilMouseMoves(true) }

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
        guard let screen = (window.screen ?? .main)?.visibleFrame else { return }
        while window.frame.minX - 28 >= screen.minX,
              NSApp.windows.contains(where: { $0 !== window && $0.isVisible && $0.frame.origin == window.frame.origin }) {
            // Down too, as far as the screen goes.
            window.setFrameOrigin(NSPoint(x: window.frame.minX - 28, y: max(min(screen.minY, window.frame.minY), window.frame.minY - 28)))
        }
    }

    private func save(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let names = names.object(forKey: window) as? [String] else { return }
        for name in names { window.saveFrame(usingName: name) }
    }

    @objc private func frameChanged(_ note: Notification) {
        guard let window = note.object as? NSWindow else { return }
        if hidesNext, !window.isVisible {
            hidesNext = false
            hidden.add(window)
            window.alphaValue = 0
        }
        alignButtons(window)
        save(window)
    }

    @objc private func leftFullScreen(_ note: Notification) {
        guard let window = note.object as? NSWindow else { return }
        if onTop.contains(window) { setOnTop(window, true) }
        alignButtons(window)
        let work = afterFullScreen.object(forKey: window)
        afterFullScreen.removeObject(forKey: window)
        work?.run()
    }
}
