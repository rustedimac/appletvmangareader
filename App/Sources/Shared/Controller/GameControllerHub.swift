import Foundation
import GameController
import QuartzCore
import MangaCore

/// Listens to connected game controllers (Xbox, PlayStation, MFi, 8BitDo)
/// and hands the buttons tvOS doesn't already map to whoever is on top: the
/// open reader. Mapping: `GamepadMapping`. The d-pad, A and B (and the Siri Remote) keep working through
/// the focus engine as arrow, select and Menu presses, so browsing needs
/// nothing from here.
///
/// Readers register with `push(owner:onButton:onStick:)` while they're on
/// screen and `remove(owner:)` when they go. Handlers run on the main queue.
@MainActor
final class GameControllerHub {
    static let shared = GameControllerHub()

    private struct Handler {
        let owner: ObjectIdentifier
        let onButton: (GamepadButton) -> Void
        let onStick: (_ x: Double, _ y: Double) -> Void
    }

    private var handlers: [Handler] = []
    private var started = false
    private var sticks: [ObjectIdentifier: (left: (Double, Double), right: (Double, Double))] = [:]
    /// When a stick was last pushed past the dead zone.
    private(set) var lastStickActivity: CFTimeInterval = 0
    /// When a controller's d-pad was last pressed.
    fileprivate(set) var lastDpadActivity: CFTimeInterval = 0

    /// Whether any controller with sticks and shoulder buttons is connected.
    var hasExtendedGamepad: Bool { GCController.controllers().contains { $0.extendedGamepad != nil } }

    /// True while a stick is pushed, or was a moment ago. The webtoon
    /// reader ignores arrow presses then, in case tvOS turns the stick into
    /// arrow presses as well as reporting it to us.
    var stickRecentlyActive: Bool { CACurrentMediaTime() - lastStickActivity < 0.2 }

    /// True when the arrow press just received came from a controller's
    /// d-pad, not the Siri Remote. On a controller the d-pad only
    /// navigates (no bookmark or page thumbnails from up/down).
    var dpadRecentlyActive: Bool { CACurrentMediaTime() - lastDpadActivity < 0.3 }

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { note in
            guard let controller = note.object as? GCController else { return }
            MainActor.assumeIsolated { GameControllerHub.shared.configure(controller) }
        }
        center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { note in
            guard let controller = note.object as? GCController else { return }
            MainActor.assumeIsolated { GameControllerHub.shared.disconnected(controller) }
        }
        GCController.controllers().forEach(configure)
    }

    func push(owner: AnyObject, onButton: @escaping (GamepadButton) -> Void,
              onStick: @escaping (_ x: Double, _ y: Double) -> Void) {
        start()
        remove(owner: owner)
        handlers.append(Handler(owner: ObjectIdentifier(owner), onButton: onButton, onStick: onStick))
    }

    func remove(owner: AnyObject) {
        let id = ObjectIdentifier(owner)
        if let top = handlers.last, top.owner == id { top.onStick(0, 0) }
        handlers.removeAll { $0.owner == id }
    }

    // MARK: D-pad, A and B (iPhone and iPad)

    #if os(iOS)
    // Apple TV turns the d-pad, A and B into arrow, select and Menu
    // presses by itself. iPhone and iPad don't, so there the hub reports
    // the d-pad and B as reader keys (`GamepadKeys`): the d-pad is the
    // arrow keys and B goes back like Escape; held, they repeat the way
    // held keys do. A is the remote's click: a press is `buttonA`, and
    // holding it for the remote's hold time is `buttonAHeld` (zoom in),
    // sent while still held, as on Apple TV.
    private struct KeyHandler {
        let owner: ObjectIdentifier
        let onKey: (ReaderKey, _ pressed: Bool) -> Void
    }

    private var keyHandlers: [KeyHandler] = []
    private var dpadKeys: [ObjectIdentifier: ReaderKey] = [:]
    /// Sends `buttonAHeld` once A has been down for the hold time; nil once
    /// it has (so letting go sends nothing more).
    private var aHold: DispatchWorkItem?
    private var aIsDown = false

    func pushKeys(owner: AnyObject, onKey: @escaping (ReaderKey, _ pressed: Bool) -> Void) {
        start()
        removeKeys(owner: owner)
        keyHandlers.append(KeyHandler(owner: ObjectIdentifier(owner), onKey: onKey))
    }

    func removeKeys(owner: AnyObject) {
        let id = ObjectIdentifier(owner)
        keyHandlers.removeAll { $0.owner == id }
    }

    private func key(_ key: ReaderKey, pressed: Bool) {
        keyHandlers.last?.onKey(key, pressed)
    }

    private func dpad(_ id: ObjectIdentifier, x: Double, y: Double) {
        let now = GamepadKeys.dpadKey(x: x, y: y)
        let before = dpadKeys[id]
        guard now != before else { return }
        if let before { key(before, pressed: false) }
        dpadKeys[id] = now
        if let now { key(now, pressed: true) }
    }

    private func buttonA(pressed: Bool) {
        if pressed {
            guard !aIsDown else { return }
            aIsDown = true
            let hold = DispatchWorkItem {
                MainActor.assumeIsolated {
                    GameControllerHub.shared.aHold = nil
                    GameControllerHub.shared.dispatch(.buttonAHeld)
                }
            }
            aHold = hold
            // Apple TV's hold time for Select (`SelectHoldCatcher`).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: hold)
        } else {
            guard aIsDown else { return }
            aIsDown = false
            if let hold = aHold {
                hold.cancel()
                aHold = nil
                dispatch(.buttonA)
            }
        }
    }

    private func configureKeys(_ pad: GCExtendedGamepad, id: ObjectIdentifier) {
        pad.buttonA.pressedChangedHandler = { _, _, pressed in
            MainActor.assumeIsolated { GameControllerHub.shared.buttonA(pressed: pressed) }
        }
        pad.buttonB.pressedChangedHandler = { _, _, pressed in
            MainActor.assumeIsolated { GameControllerHub.shared.key(GamepadKeys.buttonB, pressed: pressed) }
        }
    }
    #endif

    // MARK: Controllers

    private func configure(_ controller: GCController) {
        controller.handlerQueue = .main
        guard let pad = controller.extendedGamepad else { return }
        var buttons: [(GCControllerButtonInput, GamepadButton)] = [
            (pad.leftShoulder, .leftShoulder),
            (pad.rightShoulder, .rightShoulder),
            (pad.leftTrigger, .leftTrigger),
            (pad.rightTrigger, .rightTrigger),
            (pad.buttonX, .buttonX),
            (pad.buttonY, .buttonY),
        ]
        buttons.append((pad.buttonMenu, .menu))
        if let options = pad.buttonOptions { buttons.append((options, .options)) }
        for (input, button) in buttons {
            input.pressedChangedHandler = { _, _, pressed in
                guard pressed else { return }
                MainActor.assumeIsolated { GameControllerHub.shared.dispatch(button) }
            }
        }
        let id = ObjectIdentifier(controller)
        pad.dpad.valueChangedHandler = { _, x, y in
            #if os(iOS)
            MainActor.assumeIsolated { GameControllerHub.shared.dpad(id, x: Double(x), y: Double(y)) }
            #endif
            guard x != 0 || y != 0 else { return }
            MainActor.assumeIsolated { GameControllerHub.shared.lastDpadActivity = CACurrentMediaTime() }
        }
        #if os(iOS)
        configureKeys(pad, id: id)
        #endif
        pad.leftThumbstick.valueChangedHandler = { _, x, y in
            MainActor.assumeIsolated { GameControllerHub.shared.stick(id, left: (Double(x), Double(y))) }
        }
        pad.rightThumbstick.valueChangedHandler = { _, x, y in
            MainActor.assumeIsolated { GameControllerHub.shared.stick(id, right: (Double(x), Double(y))) }
        }
    }

    private func disconnected(_ controller: GCController) {
        sticks[ObjectIdentifier(controller)] = nil
        #if os(iOS)
        if let held = dpadKeys.removeValue(forKey: ObjectIdentifier(controller)) { key(held, pressed: false) }
        aHold?.cancel()
        aHold = nil
        aIsDown = false
        #endif
        report()
    }

    private func dispatch(_ button: GamepadButton) {
        handlers.last?.onButton(button)
    }

    private func stick(_ id: ObjectIdentifier, left: (Double, Double)? = nil, right: (Double, Double)? = nil) {
        var entry = sticks[id] ?? (left: (0, 0), right: (0, 0))
        if let left { entry.left = left }
        if let right { entry.right = right }
        sticks[id] = entry
        report()
    }

    /// Reports the stick pushed furthest (vertically) across all controllers.
    private func report() {
        var best: (Double, Double) = (0, 0)
        for entry in sticks.values {
            for s in [entry.left, entry.right] where abs(s.1) > abs(best.1) || (abs(s.1) == abs(best.1) && abs(s.0) > abs(best.0)) {
                best = s
            }
        }
        if GamepadStick.isDeflected(x: best.0, y: best.1) { lastStickActivity = CACurrentMediaTime() }
        handlers.last?.onStick(best.0, best.1)
    }
}
