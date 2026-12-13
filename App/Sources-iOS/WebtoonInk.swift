import SwiftUI
import UIKit
import MangaCore

/// Ink in the vertical reader (docs/ANNOTATIONS.md): the same overlay as
/// the page reader (`InkOverlayView`, `InkOverlayCoordinator`), laid over
/// the strip in screen space. It sits outside the strip's own view so the
/// picture controls don't recolor it (only Night inverts it), and each
/// canvas is zoomed to its page's on-screen size, so ink stays sharp when
/// the strip is pinched in.
///
/// Only the pages of the chapter the reader is on carry ink: the open
/// annotations are that chapter's (`ReaderAnnotations.open`), and they
/// follow the reader into the next chapter as the strip scrolls there.
/// The strip (`WebtoonStripController`) says where those pages are and
/// calls `refresh` whenever they move.
@MainActor
final class WebtoonInk {
    var annotations: ReaderAnnotations?
    var menuPresented = false
    /// The annotated chapter's pages on screen (chapter ID, the ink view), in that view's points.
    var pages: (String, UIView) -> [InkPage] = { _, _ in [] }
    fileprivate(set) var view: InkOverlayView?
    fileprivate var coordinator: InkOverlayCoordinator?

    func refresh() {
        guard let annotations, let view, let coordinator else { return }
        let chapter = annotations.session?.book.key.chapterID
        view.acceptsInput = chapter != nil && annotations.takesInput && !menuPresented
        coordinator.update(view: view, pages: chapter.map { pages($0, view) } ?? [],
                           revision: annotations.revision, isAnnotating: annotations.isAnnotating,
                           input: view.acceptsInput, current: chapter != nil)
    }
}

/// The vertical reader's ink layer, over the strip (`WebtoonReaderView`).
struct WebtoonInkLayer: UIViewRepresentable {
    let ink: WebtoonInk
    let annotations: ReaderAnnotations
    /// Read here so SwiftUI updates the layer when they change.
    let revision: Int
    let isAnnotating: Bool
    let takesInput: Bool
    let menuPresented: Bool

    func makeCoordinator() -> InkOverlayCoordinator { InkOverlayCoordinator(annotations: annotations) }

    func makeUIView(context: Context) -> InkOverlayView {
        let view = InkOverlayView()
        view.backgroundColor = .clear
        // Ink sits on the page's paper, not on the dark reader (as in
        // `SpreadInkOverlay`).
        view.overrideUserInterfaceStyle = .light
        view.clipsToBounds = true
        view.annotations = annotations
        context.coordinator.attach(to: view)
        ink.view = view
        ink.coordinator = context.coordinator
        ink.annotations = annotations
        return view
    }

    func updateUIView(_ view: InkOverlayView, context: Context) {
        ink.annotations = annotations
        ink.menuPresented = menuPresented
        ink.refresh()
    }

    static func dismantleUIView(_ view: InkOverlayView, coordinator: InkOverlayCoordinator) {
        coordinator.tearDown()
    }
}
