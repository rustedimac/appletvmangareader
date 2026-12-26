import SwiftUI
import UIKit
import MangaCore

// Sideways swipe to turn in the book reader (iPhone and iPad), the image
// readers' rules (MangaCore `ReaderTouch.swipeTurn`): far enough or fast
// enough turns, anything less springs back. On a WebKit page the page
// slides with the finger: the next and previous screen pages are the
// same web view's neighbouring columns, so the finger moves its scroll
// position. Between two sections (a picture is often a section of its own)
// the two web views slide side by side. Past the chapter's first or last
// page it gives a little; the turn then opens the end card. TextKit and
// fixed-layout pages and books read right to left turn on release without
// sliding.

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
            // On the Mac a drag picks text (`BookTextHold`).
            .simultaneousGesture(drag, including: isEnabled && !Platform.isMac ? .all : .subviews)
            #if targetEnvironment(macCatalyst)
            .modifier(MacPageScroll(isEnabled: isEnabled, drag: { value, ended in
                guard ended else { return session.slidePage(by: value.translation.width) }
                let turn = ReaderTouch.swipeTurn(dx: Double(value.translation.width), dy: Double(value.translation.height),
                                                 velocity: Double(value.velocity.width), width: Double(width))
                Task { await session.endSlide(value.isCancelled ? nil : turn) }
            }, turn: { forward in Task { await session.turn(forward: forward) } }))
            #endif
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
    /// right). At a section's first or last page the neighbouring section's
    /// page comes in beside it; with none there (the chapter's ends, or
    /// not loaded yet) the page moves a third as far.
    /// shortcut: assumes paged columns, one screen wide; a continuous
    /// scroll would need its own clamp.
    func slidePage(by dx: CGFloat) {
        guard slideEnd == nil, slidesWithFinger, let web = currentWebSection, web.slides, web.pageCount > 0 else { return }
        let width = web.viewport.width
        let page = CGFloat(min(cursor.page, web.pageCount - 1))
        let within = min(max(-dx, page > 0 ? -width : 0), page < CGFloat(web.pageCount - 1) ? width : 0)
        let past = -dx - within
        let next = past == 0 ? nil : neighbor(forward: past > 0)
        webStage.slide(web.webView, by: next == nil ? 0 : -past, next: next, onRight: past > 0)
        web.webView.scrollView.contentOffset = CGPoint(x: page * width + within + (next == nil ? past / 3 : 0), y: 0)
    }

    /// Left to right only, where the next page is the column to the right.
    private var slidesWithFinger: Bool { ReaderTouch.forwardScreenDirection(readingDirection) == .right }

    /// The next or previous section's web view, showing the page a turn
    /// opens, when that turn leaves this section and the page is ready.
    private func neighbor(forward: Bool) -> UIView? {
        var place = cursor
        let move = forward ? place.forward(pageCounts: pageCounts, sectionCount: sectionCount)
                           : place.backward(pageCounts: pageCounts)
        guard case .moved = move, place.section != cursor.section,
              let web = layouts[place.section] as? BookWebSection, web.slides else { return nil }
        web.show(pageNow: place.page)
        return web.webView
    }

    /// The finger lifted: slides the rest of the way and turns toward
    /// `turn`'s side (the reading direction says which way is next), or
    /// slides back. A quick second swipe waits for the first.
    func endSlide(_ turn: ScreenDirection?) async {
        let earlier = slideEnd
        let mine = Task {
            await earlier?.value
            await finishSlide(turn.map { $0 == ReaderTouch.forwardScreenDirection(readingDirection) })
        }
        slideEnd = mine
        await mine.value
        if slideEnd == mine { slideEnd = nil }
    }

    private func finishSlide(_ forward: Bool?) async {
        guard slidesWithFinger, let web = currentWebSection, web.slides, web.pageCount > 0 else {
            if let forward { await turn(forward: forward) }
            return
        }
        let page = min(cursor.page, web.pageCount - 1)
        let target = forward.map { page + ($0 ? 1 : -1) } ?? page
        let stays = (0..<web.pageCount).contains(target)
        let next = stays ? nil : neighbor(forward: target > page)
        if let forward, !stays, next == nil {
            // The end card, or a section still loading: no sliding back first.
            await self.turn(forward: forward)
            guard currentWebSection === web else {
                web.show(pageNow: page) // In place when the card goes.
                return
            }
        }
        let width = webStage.bounds.width
        // Where the pages are now, so the animation starts from there.
        if let next { webStage.slide(web.webView, by: web.webView.transform.tx, next: next, onRight: target > page) }
        let settle = { [webStage] in
            web.webView.scrollView.contentOffset = CGPoint(x: CGFloat(stays ? target : page) * web.viewport.width, y: 0)
            let shift = (next == nil ? 0 : target > page ? -width : width) - web.webView.transform.tx
            for view in webStage.subviews where view.alpha > 0 { view.transform.tx += shift }
        }
        if UIAccessibility.isReduceMotionEnabled {
            settle()
        } else {
            // Not `await UIView.animate`: that picks the overload that
            // returns at once, and the turn hid the old page mid-slide.
            await withCheckedContinuation { done in
                UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState],
                               animations: settle) { _ in done.resume() }
            }
        }
        if let forward, stays || next != nil { await turn(forward: forward) }
        // Still here (slid back): the neighbor goes behind again.
        if currentWebSection === web { webStage.show(web.webView) }
    }
}

private extension BookWebSection {
    /// Pages side by side in one strip: not a fixed-layout or vertical one.
    var slides: Bool { fixed == nil && !isVertical }
}
