import SwiftUI
import UIKit
import MangaCore

// Sideways swipe to turn in the book reader (iPhone and iPad), the image
// readers' rules (MangaCore `ReaderTouch.swipeTurn`): far enough or fast
// enough turns, anything less springs back. On a WebKit page the page
// slides with the finger: the next and previous screen pages are the
// same web view's neighbouring columns, so the finger moves its scroll
// position. Past a chapter's first or last page it gives a little; the
// turn then opens the next section (or the end card). TextKit pages and
// books read right to left turn on release without sliding.

extension View {
    /// Swipe left for the next page, right for the previous one (the
    /// other way round in a book read right to left).
    func bookSwipeToTurn(session: BookReaderSession, isEnabled: Bool) -> some View {
        modifier(BookSwipeToTurn(session: session, isEnabled: isEnabled))
    }
}

private struct BookSwipeToTurn: ViewModifier {
    let session: BookReaderSession
    let isEnabled: Bool
    @Environment(\.readerCloseDrag) private var closeDrag
    @State private var width: CGFloat = 0
    /// Decided at the drag's first move, kept until the finger lifts: a
    /// swipe down (to close) never slides the page. Gesture state, so a
    /// drag the system cancels (a call, Control Center, the swipe down
    /// closing) resets it too.
    @GestureState private var sideways: Bool?
    /// The finger lifted (`onEnded` ran); a cancelled drag never sets it.
    @State private var released = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .simultaneousGesture(drag, including: isEnabled ? .all : .subviews)
            .onChange(of: sideways) { old, new in
                guard new == nil else { return }
                // After this pass, `onEnded` has run if it's going to;
                // a sideways drag without it was cancelled: the page
                // slides back.
                DispatchQueue.main.async {
                    if old == true, !released { Task { await session.endSlide(nil) } }
                    released = false
                }
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($sideways) { value, state, _ in
                if state == nil { state = abs(value.translation.width) > abs(value.translation.height) }
                if state == true { session.slidePage(by: value.translation.width) }
            }
            .onEnded { value in
                // Pulled down to close first: the page behind the card stays.
                guard closeDrag?.isPulled != true else { return }
                guard abs(value.translation.width) > abs(value.translation.height) || sideways == true else { return }
                released = true
                let turn = ReaderTouch.swipeTurn(dx: Double(value.translation.width), dy: Double(value.translation.height),
                                                 velocity: Double(value.velocity.width), width: Double(width))
                Task { await session.endSlide(turn) }
            }
    }
}

extension BookReaderSession {
    /// Moves the page in view with the finger (`dx`, positive to the
    /// right). Beyond the chapter's first or last page it moves a third
    /// as far.
    /// shortcut: assumes paged columns, one screen wide; a continuous
    /// scroll would need its own clamp.
    func slidePage(by dx: CGFloat) {
        guard slidesWithFinger, let web = currentWebSection, web.fixed == nil, web.pageCount > 0 else { return }
        let width = web.viewport.width
        let page = CGFloat(min(cursor.page, web.pageCount - 1))
        let shift = -dx
        let most = page < CGFloat(web.pageCount - 1) ? width : 0
        let least = page > 0 ? -width : 0
        let clamped = shift > most ? most + (shift - most) / 3 : shift < least ? least + (shift - least) / 3 : shift
        web.webView.scrollView.contentOffset = CGPoint(x: page * width + clamped, y: 0)
    }

    /// Left to right only, where the next page is the column to the right.
    private var slidesWithFinger: Bool { ReaderTouch.forwardScreenDirection(readingDirection) == .right }

    /// The finger lifted: slides the rest of the way and turns toward
    /// `turn`'s side (the reading direction says which way is next), or
    /// slides back.
    func endSlide(_ turn: ScreenDirection?) async {
        let forward = turn.map { $0 == ReaderTouch.forwardScreenDirection(readingDirection) }
        if slidesWithFinger, let web = currentWebSection, web.fixed == nil, web.pageCount > 0 {
            let page = min(cursor.page, web.pageCount - 1)
            let target = forward.map { page + ($0 ? 1 : -1) } ?? page
            let stop = (0..<web.pageCount).contains(target) ? target : page
            let offset = CGPoint(x: CGFloat(stop) * web.viewport.width, y: 0)
            if UIAccessibility.isReduceMotionEnabled {
                web.webView.scrollView.contentOffset = offset
            } else {
                _ = await UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                    web.webView.scrollView.contentOffset = offset
                }
            }
        }
        if let forward { await self.turn(forward: forward) }
    }
}
