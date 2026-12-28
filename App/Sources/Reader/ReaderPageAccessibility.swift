import SwiftUI
import MangaCore

// Page turns for VoiceOver, Switch Control and Voice Control in the manga
// readers. The book reader has its own (`BookAccessibilityPage`).

extension ReaderSession {
    /// Where the reader is, as VoiceOver says it: "Page 3 of 20", "Pages 2
    /// and 3 of 20", "Page 3 of 20, right half" on a split wide page, or
    /// the chapter card's side. Nil while a chapter loads.
    var spokenPage: String? {
        guard loadState == .loaded, pageCount > 0 else { return nil }
        if let edge { return edge == .end ? "End of chapter" : "Start of chapter" }
        let pages = visiblePages.map { String($0 + 1) }
        let half = currentSpread?.half.map { ", \($0.rawValue) half" } ?? ""
        return "\(pages.count > 1 ? "Pages" : "Page") \(pages.formatted(.list(type: .and))) of \(pageCount)\(half)"
    }
}

extension View {
    /// Says the page after every turn, however it was turned.
    func speaksPageTurns(_ session: ReaderSession) -> some View {
        modifier(SpokenPageTurns(session: session))
    }

    /// iPhone and iPad: VoiceOver's three-finger swipe turns the page, and
    /// Next Page and Previous Page are in the actions of VoiceOver, Switch
    /// Control and Voice Control. (On Apple TV the remote turns it.)
    @ViewBuilder func pageTurnActions(_ session: ReaderSession) -> some View {
        #if os(iOS)
        accessibilityAction(named: "Next Page") { session.forward() }
            .accessibilityAction(named: "Previous Page") { session.backward() }
            .accessibilityScrollAction { edge in
                switch edge {
                // The fingers' way, as a swipe: left goes on in a
                // left-to-right chapter.
                case .leading: session.turn(.right)
                case .trailing: session.turn(.left)
                default: break
                }
            }
        #else
        self
        #endif
    }
}

/// Its own view, so a page turn redraws only this.
private struct SpokenPageTurns: ViewModifier {
    let session: ReaderSession

    func body(content: Content) -> some View {
        content.onChange(of: session.spokenPage) { _, page in
            if let page { UIAccessibility.post(notification: .pageScrolled, argument: page) }
        }
    }
}
