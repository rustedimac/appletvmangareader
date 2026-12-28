import SwiftUI
import UIKit
import MangaCore

/// Text picked on a WebKit page by holding a finger on it: the words and
/// the line boxes they cover, in the web view's coordinates.
struct BookTextSelection: Equatable {
    enum Unit: String { case character, word, paragraph }

    var text: String
    var rects: [CGRect]
    /// Where the pick starts and ends in the section's text, counted as
    /// `Bookmark.bookOffset` counts (for a highlight).
    var start: Int?
    var end: Int?

    init?(_ info: Any?) {
        guard let info = info as? [String: Any] else { return nil }
        text = (info["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        func number(_ box: [String: Any], _ key: String) -> CGFloat {
            (box[key] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
        }
        rects = ((info["rects"] as? [[String: Any]]) ?? []).map {
            CGRect(x: number($0, "x"), y: number($0, "y"), width: number($0, "width"), height: number($0, "height"))
        }.filter { $0.width > 0 && $0.height > 0 }
        guard !text.isEmpty, !rects.isEmpty else { return nil }
        start = (info["start"] as? NSNumber)?.intValue
        end = (info["end"] as? NSNumber)?.intValue
    }

    /// Around every line: where the menu goes.
    var bounds: CGRect { rects.dropFirst().reduce(rects[0]) { $0.union($1) } }
}

extension BookWebSection {
    /// Picks the word at a point in the viewport (or its paragraph, or starts
    /// a mouse's drag between two letters there), or (`extend`) stretches the
    /// pick from there to the point.
    func selectText(at point: CGPoint, extend: Bool, unit: BookTextSelection.Unit) async -> BookTextSelection? {
        let result = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.offsetOfScript + Self.selectScript, arguments: [
            "x": Double(point.x), "y": Double(point.y), "extend": extend, "unit": unit.rawValue, "isMac": Platform.isMac,
        ], in: nil, contentWorld: .defaultClient)
        return BookTextSelection(result)
    }

    func clearTextSelection() {
        webView.callAsyncJavaScript("window.getSelection().removeAllRanges(); window.atoHeld = null;",
                                   arguments: [:], in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// The first counted character at or after a point in the page.
    static let offsetOfScript = """
    const atoOffset = (R, node, offset) => {
        const p = document.createRange();
        p.setStart(node, offset);
        let lo = 0, hi = R.text.length;
        while (lo < hi) {
            const mid = (lo + hi) >> 1;
            const r = document.createRange();
            r.setStart(R.nodes[mid], R.offsets[mid]);
            if (r.compareBoundaryPoints(Range.START_TO_START, p) < 0) lo = mid + 1; else hi = mid;
        }
        return lo;
    };

    """

    private static let selectScript = """
    const caret = document.caretRangeFromPoint(x, y);
    if (!caret) return null;
    const selection = window.getSelection();
    if (!extend || !window.atoHeld) {
        selection.removeAllRanges();
        selection.addRange(caret);
        if (unit === 'character') {
            window.atoHeld = caret.cloneRange();
            return null;
        }
        if (unit === 'paragraph') {
            selection.modify('move', 'backward', 'paragraphboundary');
            selection.modify('extend', 'forward', 'paragraphboundary');
        } else {
            // One letter on first, so a hold at a word's very start picks that
            // word, not the one before.
            selection.modify('move', 'forward', 'character');
            selection.modify('move', 'backward', 'word');
            selection.modify('extend', 'forward', 'word');
        }
        if (selection.rangeCount === 0) return null;
        window.atoHeld = selection.getRangeAt(0).cloneRange();
    } else {
        const held = window.atoHeld;
        const range = document.createRange();
        if (caret.compareBoundaryPoints(Range.START_TO_START, held) < 0) {
            range.setStart(caret.startContainer, caret.startOffset);
            range.setEnd(held.endContainer, held.endOffset);
        } else {
            range.setStart(held.startContainer, held.startOffset);
            range.setEnd(caret.startContainer, caret.startOffset);
            if (range.collapsed) range.setEnd(held.endContainer, held.endOffset);
        }
        selection.removeAllRanges();
        selection.addRange(range);
    }
    if (selection.rangeCount === 0) return null;
    const rects = [];
    for (const r of selection.getRangeAt(0).getClientRects()) {
        if (r.width > 0 && r.height > 0) rects.push({ x: r.left, y: r.top, width: r.width, height: r.height });
    }
    const picked = selection.getRangeAt(0);
    const R = atoIndex();
    const text = selection.toString();
    // The Mac paints its own over the letters (`BookSelectionOverlay` tints them).
    if (isMac) selection.removeAllRanges();
    return { text: text, rects: rects,
             start: atoOffset(R, picked.startContainer, picked.startOffset),
             end: atoOffset(R, picked.endContainer, picked.endOffset) };
    """
}

extension BookReaderSession {
    /// A hold on text, in `view`'s coordinates: the first press picks the
    /// word, later moves stretch it.
    func holdText(at point: CGPoint, in view: UIView, extend: Bool, unit: BookTextSelection.Unit = .word) async {
        guard let web = currentWebSection else { return }
        let local = view.convert(point, to: web.webView)
        guard let picked = await web.selectText(at: local, extend: extend, unit: unit) else { return }
        // A light tap once the first word is picked.
        if textSelection == nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        textSelection = picked
    }

    func clearTextSelection() {
        guard textSelection != nil || isSelectingText else { return }
        textSelection = nil
        // Else Look Up opens by itself on the next pick.
        textLookUp = nil
        isSelectingText = false
        currentWebSection?.clearTextSelection()
    }
}

/// The hold on text: a long-press recognizer on the window (as the
/// picture zoom's), which begins only on a WebKit page's text, never on a
/// picture or with options, a panel or a note open. Holding then dragging
/// stretches the pick; the menu shows when the finger lifts. On the Mac a
/// drag picks from letter to letter, a double-click the word and a third
/// click the paragraph, as in any app; what to do with it is a right-click.
@MainActor
final class BookTextHold: UIView, UIGestureRecognizerDelegate {
    #if targetEnvironment(macCatalyst)
    private let drag = UIPanGestureRecognizer()
    private let word = UITapGestureRecognizer()
    private let paragraph = UITapGestureRecognizer()
    private var recognizers: [UIGestureRecognizer] { [drag, word, paragraph] }
    #else
    private let hold = UILongPressGestureRecognizer()
    private var recognizers: [UIGestureRecognizer] { [hold] }
    #endif
    private weak var host: UIView?
    /// Whether a hold may start at a point in this view.
    var canStart: (CGPoint) -> Bool = { _ in false }
    var onPress: (CGPoint, _ extend: Bool, BookTextSelection.Unit) -> Void = { _, _, _ in }
    var onBegin: () -> Void = {}
    var onEnd: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        #if targetEnvironment(macCatalyst)
        drag.addTarget(self, action: #selector(dragged))
        word.numberOfTapsRequired = 2
        paragraph.numberOfTapsRequired = 3
        for clicks in [word, paragraph] { clicks.addTarget(self, action: #selector(clicked(_:))) }
        #else
        hold.minimumPressDuration = 0.45
        hold.allowableMovement = 12
        hold.addTarget(self, action: #selector(held(_:)))
        #endif
        for recognizer in recognizers { recognizer.delegate = self }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    #if targetEnvironment(macCatalyst)
    weak var readingWindow: MacReadingWindowModel?
    #endif

    override func didMoveToWindow() {
        super.didMoveToWindow()
        for recognizer in recognizers {
            host?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
        }
        host = window
    }

    #if targetEnvironment(macCatalyst)
    @objc private func dragged() {
        let point = drag.location(in: self), moved = drag.translation(in: self)
        switch drag.state {
        case .began:
            onBegin()
            onPress(CGPoint(x: point.x - moved.x, y: point.y - moved.y), false, .character)
            onPress(point, true, .character)
        case .changed:
            onPress(point, true, .character)
        case .ended, .cancelled, .failed:
            onEnd()
        default: break
        }
    }

    @objc private func clicked(_ recognizer: UITapGestureRecognizer) {
        onPress(recognizer.location(in: self), false, recognizer === word ? .word : .paragraph)
        onEnd()
    }
    #else
    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            onBegin()
            onPress(point, false, .word)
        case .changed:
            onPress(point, true, .word)
        case .ended, .cancelled, .failed:
            onEnd()
        default: break
        }
    }
    #endif

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizers.contains(recognizer) else { return super.gestureRecognizerShouldBegin(recognizer) }
        #if targetEnvironment(macCatalyst)
        if readingWindow?.isOnBarOverPage == true { return false }
        #endif
        return window != nil && canStart(recognizer.location(in: self))
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        bounds.contains(touch.location(in: self))
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// The hold in SwiftUI, over the whole reader (it takes no touches itself).
struct BookTextHoldLayer: UIViewRepresentable {
    let session: BookReaderSession
    /// No options, panel or note open; a picture's own hold wins on it.
    let canStart: Bool
    let pictureAt: (CGPoint, UIView) -> Bool

    func makeUIView(context: Context) -> BookTextHold { BookTextHold() }

    func updateUIView(_ view: BookTextHold, context: Context) {
        #if targetEnvironment(macCatalyst)
        view.readingWindow = context.environment[MacReadingWindowModel.self]
        #endif
        let session = self.session
        let canStart = self.canStart
        let pictureAt = self.pictureAt
        view.canStart = { [weak view] point in
            guard let view, canStart, session.currentWebSection != nil, !session.isPictureZoomed else { return false }
            return !pictureAt(point, view)
        }
        view.onBegin = {
            session.textSelection = nil
            // Another pick: the Mac's card is the one before's.
            if session.textLookUp != nil { session.textLookUp = nil }
            session.isSelectingText = true
        }
        view.onPress = { [weak view] point, extend, unit in
            guard let view else { return }
            Task { await session.holdText(at: point, in: view, extend: extend, unit: unit) }
        }
        view.onEnd = {
            session.isSelectingText = false
            session.selectionEndedAt = .now
        }
    }
}
