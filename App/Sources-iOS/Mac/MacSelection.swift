#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit
import MangaCore

/// What's selected among the covers of a page or the chapters beside them, by
/// Finder's rules (MangaCore `PointerSelection`). No mode and no checkboxes:
/// those are iPhone's and iPad's (`SelectionSession`).
@MainActor @Observable
final class MacSelection<ID: Hashable & Sendable> {
    fileprivate(set) var rules = PointerSelection<ID>() {
        didSet {
            changes += 1
            for id in oldValue.selected.symmetricDifference(rules.selected) { marks[id]?.isOn = rules.selected.contains(id) }
            if isEmpty != rules.selected.isEmpty { isEmpty.toggle() }
        }
    }
    private(set) var isEmpty = true
    @ObservationIgnored private(set) var changes = 0
    /// One per item that asked: a step redraws the items it changes, not all.
    @ObservationIgnored private var marks: [ID: Mark] = [:]

    @Observable
    final class Mark { fileprivate(set) var isOn = false }

    /// The items on the page, in its order.
    @ObservationIgnored var blocks: () -> [PointerSelection<ID>.Block] = { [] }
    /// Where each item drawn now is, in window coordinates.
    @ObservationIgnored var frames: [ID: CGRect] = [:]
    /// Takes the keys: the last place clicked has them.
    @ObservationIgnored var tookKeys: () -> Void = {}
    /// Pressed on one of several selected: only that one, once it's let go.
    @ObservationIgnored private var pressed: ID?

    /// A table's header covers this much of the rows' top.
    @ObservationIgnored var topRoom: CGFloat = 0

    var selected: Set<ID> { rules.selected }
    func isSelected(_ id: ID) -> Bool {
        if let mark = marks[id] { return mark.isOn }
        let mark = Mark()
        mark.isOn = _rules.selected.contains(id) // not observed: the mark is
        marks[id] = mark
        return mark.isOn
    }

    func press(_ id: ID, _ keys: UIKeyModifierFlags, isSecondary: Bool = false) {
        // ⌃-click opens the menu: `secondary` has it.
        if keys.contains(.control) { return }
        UIResponder.endTyping() // the arrows are the covers' now
        tookKeys()
        pressed = nil
        if isSecondary {
            if !isSelected(id) { rules.click(id) }
        } else if keys.contains(.command) {
            rules.toggle(id)
        } else if keys.contains(.shift) {
            rules.extend(to: id, in: blocks())
        } else if isSelected(id), selected.count > 1 {
            pressed = id
        } else {
            rules.click(id)
        }
    }

    func release() {
        if let pressed { rules.click(pressed) }
        pressed = nil
    }

    func clear() { if !selected.isEmpty { rules.clear() } }
    func selectAll() { rules.selectAll(in: blocks()) }
    func box(_ ids: Set<ID>, adding before: Set<ID>) {
        // Each move of the pointer asks; most change nothing.
        guard before.union(ids) != selected else { return }
        rules.box(ids, adding: before)
    }

    /// Lets go of what the page no longer shows.
    func keepShown() {
        guard rules.lead != nil || !selected.isEmpty else { return }
        rules.keep(blocks())
    }

    func move(_ step: PointerSelection<ID>.Step, extending: Bool, in view: UIView) {
        let before = rules.lead
        rules.move(step, extending: extending, in: blocks())
        guard let lead = rules.lead else { return }
        if lead != before {
            if let frame = frames[lead] ?? estimate(lead) {
                MacScroll.reveal(CGRect(x: frame.minX, y: frame.minY - topRoom, width: frame.width, height: frame.height + topRoom), in: view)
            }
        } else if step == .up || step == .down, let frame = frames[lead] {
            // The next row isn't there until it's scrolled to.
            MacScroll.reveal(frame.offsetBy(dx: 0, dy: step == .up ? -frame.height : frame.height), in: view)
        }
    }

    /// Typed letters: the next of `titles` that starts with them. While the word
    /// grows, the one selected can be it still.
    func type(_ word: String, isNew: Bool, titles: [(id: ID, title: String)], in view: UIView) {
        let at = titles.firstIndex { $0.id == rules.lead }
        let start = at.map { $0 + (isNew ? 1 : 0) } ?? 0
        if let found = AlphabetIndex.title(startingWith: word, in: titles.map(\.title), from: start) { pick(titles[found].id, in: view) }
    }

    /// Selects it and goes there, however far it is.
    func pick(_ id: ID, in view: UIView) {
        rules.click(id)
        Task {
            // From an estimate first; exact once it's drawn.
            for _ in 0..<3 where rules.lead == id {
                if let frame = frames[id] ?? estimate(id) {
                    MacScroll.reveal(CGRect(x: frame.minX, y: frame.minY - topRoom, width: frame.width, height: frame.height + topRoom), in: view)
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// Where an item that isn't drawn yet will be, counted on from one that is.
    private func estimate(_ id: ID) -> CGRect? {
        guard let block = blocks().first(where: { $0.ids.contains(id) }), let index = block.ids.firstIndex(of: id) else { return nil }
        let drawn = block.ids.enumerated().compactMap { i, id in frames[id].map { (i, $0) } }
        guard let near = drawn.min(by: { abs($0.0 - index) < abs($1.0 - index) }) else { return nil }
        let (row, column) = (index / block.columns, index % block.columns)
        let (nearRow, nearColumn) = (near.0 / block.columns, near.0 % block.columns)
        func pitch(_ along: (CGRect) -> CGFloat, _ size: CGFloat, _ place: (Int) -> Int, _ same: (Int) -> Bool) -> CGFloat {
            guard let other = drawn.first(where: { same($0.0) && place($0.0) != place(near.0) }) else { return size }
            return (along(other.1) - along(near.1)) / CGFloat(place(other.0) - place(near.0))
        }
        let across = pitch(\.minX, near.1.width, { $0 % block.columns }, { $0 / block.columns == nearRow })
        let down = pitch(\.minY, near.1.height, { $0 / block.columns }, { $0 % block.columns == nearColumn })
        return near.1.offsetBy(dx: CGFloat(column - nearColumn) * across, dy: CGFloat(row - nearRow) * down)
    }
}

extension MacSelection<MacSlot> {
    /// The same series, drawn anew: sorted another way, or as a table.
    func renameBlock(_ old: String, _ new: String) {
        func renamed(_ slot: MacSlot) -> MacSlot { slot.block == old ? MacSlot(block: new, ref: slot.ref, item: slot.item) : slot }
        guard selected.contains(where: { $0.block == old }) else { return }
        let slots = Set(selected.map(renamed))
        if let lead = rules.lead { rules.click(renamed(lead)) }
        rules.box(slots, adding: [])
    }
}

/// Scrolls what an item is in, its shelf and its page, until it shows.
@MainActor
enum MacScroll {
    static func reveal(_ rect: CGRect, in view: UIView) {
        guard let root = view.window?.rootViewController?.view else { return }
        var rect = rect
        // The shelf first: beside it the page doesn't find the item.
        for scroll in scrollViews(in: root).reversed() {
            let frame = scroll.convert(scroll.bounds, to: nil).inset(by: scroll.adjustedContentInset)
            var offset = scroll.contentOffset
            if scroll.contentSize.width > scroll.bounds.width + 1, (frame.minY...frame.maxY).contains(rect.midY) {
                offset.x += shift(rect.minX, rect.maxX, into: frame.minX, frame.maxX)
                offset.x = min(max(offset.x, -scroll.adjustedContentInset.left),
                               scroll.contentSize.width + scroll.adjustedContentInset.right - scroll.bounds.width)
            }
            if scroll.contentSize.height > scroll.bounds.height + 1, (frame.minX...frame.maxX).contains(rect.midX) {
                offset.y += shift(rect.minY, rect.maxY, into: frame.minY, frame.maxY)
                offset.y = min(max(offset.y, -scroll.adjustedContentInset.top),
                               scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            }
            guard offset != scroll.contentOffset else { continue }
            rect = rect.offsetBy(dx: scroll.contentOffset.x - offset.x, dy: scroll.contentOffset.y - offset.y)
            scroll.setContentOffset(offset, animated: false)
        }
    }

    /// What the page itself scrolls in: the biggest that goes down.
    static func page(in window: UIWindow) -> UIScrollView? {
        guard let root = window.rootViewController?.view else { return nil }
        return scrollViews(in: root).filter { $0.contentSize.height > $0.bounds.height + 1 }.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    /// How far to go so that `low...high` is inside, with a little air.
    private static func shift(_ low: CGFloat, _ high: CGFloat, into from: CGFloat, _ to: CGFloat) -> CGFloat {
        if low < from + Space.m { return low - from - Space.m }
        return high > to - Space.m ? high - to + Space.m : 0
    }

    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        guard !view.isHidden, view.alpha > 0.01 else { return [] }
        return ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
    }
}

/// The press that selects, at once as the button goes down, with the keys held.
struct MacPress: UIGestureRecognizerRepresentable {
    let pressed: (Press) -> Void
    let isShared: Bool

    /// `at`: in the window. `isShared`: the list it's in selects by the same press.
    init(isShared: Bool = false, pressed: @escaping (_ at: CGPoint, _ keys: UIKeyModifierFlags) -> Void,
         released: @escaping () -> Void = {}) {
        self.isShared = isShared
        self.pressed = { press in
            switch press.state {
            case .began: pressed(press.location(in: nil), press.modifierFlags)
            case .ended: released()
            default: break
            }
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> MacSimultaneous { MacSimultaneous() }

    func makeUIGestureRecognizer(context: Context) -> Press {
        let press = Press()
        press.delegate = context.coordinator
        press.cancelsTouchesInView = !isShared
        return press
    }

    func handleUIGestureRecognizerAction(_ recognizer: Press, context: Context) { pressed(recognizer) }

    /// At once, and it never stops a scroll or a double-click.
    final class Press: UIGestureRecognizer {
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { state = .began }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .ended }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
    }
}

struct MacDoubleClick: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> MacSimultaneous { MacSimultaneous() }

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer()
        tap.numberOfTapsRequired = 2
        tap.delegate = context.coordinator
        return tap
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended, CACurrentMediaTime() - Self.buttonPressed > 0.5 { action() }
    }

    /// When a button inside a row was last pressed (`ownsDoubleClick`).
    fileprivate static var buttonPressed: CFTimeInterval = 0
}

extension View {
    /// A button inside a row: two quick clicks on it aren't the row's double-click.
    func ownsDoubleClick() -> some View {
        gesture(MacPress { _, _ in MacDoubleClick.buttonPressed = CACurrentMediaTime() })
    }
}

final class MacSimultaneous: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// A box dragged from empty space, in window coordinates.
struct MacBoxDrag: UIGestureRecognizerRepresentable {
    let changed: (_ from: CGPoint, _ to: CGPoint, _ keys: UIKeyModifierFlags, UIGestureRecognizer.State) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> MacSimultaneous { MacSimultaneous() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.allowedScrollTypesMask = []
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let now = recognizer.location(in: nil), moved = recognizer.translation(in: nil)
        changed(CGPoint(x: now.x - moved.x, y: now.y - moved.y), now, recognizer.modifierFlags, recognizer.state)
    }
}

/// The page's keys: the arrows, Return, Escape, ⌘A and letters. They work as soon as the
/// page is there, and go to a text field while one is being typed in.
struct MacPageKeys: UIViewRepresentable {
    let step: (_ input: String, _ extending: Bool, UIView) -> Void
    let read: () -> Void
    let clear: () -> Void
    let selectAll: () -> Void
    let delete: () -> Void
    let type: (_ letters: String, UIView) -> Void
    /// A right-click in the window, before its menu opens.
    let secondary: (_ at: CGPoint, _ isOnPage: Bool) -> Void
    /// Without covers the keys are the page's own: Escape closes one opened
    /// from a link.
    let hasCovers: () -> Bool
    /// A page without covers that takes letters: a series', a chapter's number.
    var takesLetters = false
    /// Something is selected that Delete takes away: Edit > Delete too.
    var canDelete: () -> Bool = { false }
    /// Goes up when the page should have the keys again.
    let turns: Int

    func makeUIView(context: Context) -> KeyView { KeyView() }

    func updateUIView(_ view: KeyView, context: Context) {
        view.keys = self
        if context.coordinator.turns != turns {
            context.coordinator.turns = turns
            view.takeKeys()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var turns = 0 }

    final class KeyView: UIView {
        var keys: MacPageKeys?
        private static let all = NSHashTable<KeyView>.weakObjects()
        private static let hearsSecondary: Void = MacBridge.shared?.onSecondaryPress { title, at in
            MainActor.assumeIsolated {
                // The page on screen: one under a pushed page has no window.
                for view in all.allObjects where view.window?.windowScene?.title == title {
                    view.keys?.secondary(at, view.bounds.contains(view.convert(at, from: nil)))
                    view.window?.layoutIfNeeded() // as `rightClicked`
                }
            }
        } ?? ()

        override init(frame: CGRect) {
            super.init(frame: frame)
            // A field keeps the keys while it's typed in; they come back after.
            for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(takeKeys), name: name, object: nil)
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

        override var canBecomeFirstResponder: Bool { true }
        private static let arrows = [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow,
                                     UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow]

        override var keyCommands: [UIKeyCommand]? {
            let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escape))
            // The keys are the question's then (`returnCancels`).
            guard !isUnderAnother else { return nil }
            guard keys?.hasCovers() == true else {
                // Suggestions, or nothing found: it closes the search.
                return MacPages.shared.front(MacSearch.self)?.words.isEmpty == false ? [escape] : nil
            }
            let arrows = Self.arrows.flatMap { arrow in
                [UIKeyCommand(input: arrow, modifierFlags: [], action: #selector(arrow(_:))),
                 UIKeyCommand(input: arrow, modifierFlags: .shift, action: #selector(arrow(_:)))]
            }
            let all = arrows + [UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(enter)),
                                escape,
                                UIKeyCommand(input: UIKeyCommand.inputDelete, modifierFlags: [], action: #selector(remove))]
            for command in all {
                command.wantsPriorityOverSystemBehavior = true
                command.allowsAutomaticMirroring = false
            }
            return all
        }

        /// Letters go to a title, as in Finder; a space only within a word.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            guard let keys, !isUnderAnother, keys.hasCovers() || keys.takesLetters, let key = presses.first?.key, key.characters.count == 1,
                  key.modifierFlags.isDisjoint(with: [.command, .control, .alternate]),
                  key.characters.unicodeScalars.allSatisfy(Self.letters.contains) else { return super.pressesBegan(presses, with: event) }
            keys.type(key.characters, self)
        }
        private static let letters = CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).union([" "])

        @objc private func arrow(_ command: UIKeyCommand) {
            keys?.step(command.input ?? "", command.modifierFlags.contains(.shift), self)
        }
        @objc private func enter() { keys?.read() }
        @objc private func escape() { keys?.clear() }
        @objc private func remove() { keys?.delete() }
        override func selectAll(_ sender: Any?) { keys?.selectAll() }
        override func delete(_ sender: Any?) { keys?.delete() }
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            if action == #selector(delete(_:)) { return !isUnderAnother && keys?.canDelete() == true }
            return action == #selector(selectAll(_:)) ? !isUnderAnother : super.canPerformAction(action, withSender: sender)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            Self.hearsSecondary
            Self.all.add(self)
            takeKeys()
        }

        private var page: UIViewController? { sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first }

        /// A question or a sheet is up. Not a popover: Return goes on in the page.
        private var isUnderAnother: Bool {
            page?.presentedViewController.map { $0.modalPresentationStyle != .popover } == true
        }

        static func takeKeysAgain() { for view in all.allObjects where view.window != nil { view.takeKeys() } }

        /// Not from a field being typed in: Search opens in its own.
        @objc func takeKeys() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window, MacCommands.editedText(in: window) == nil,
                      MacFront.shared.questions == 0 || !isUnderAnother else { return }
                // The Word List has its rows' own beside the page's. A page that is
                // leaving has them no more.
                if keys?.hasCovers() != true, let other = UIResponder.withTheKeys as? KeyView, other.keys?.hasCovers() == true, other.page === page { return }
                becomeFirstResponder()
            }
        }
    }
}
#endif
