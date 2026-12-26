import SwiftUI
import UIKit
import MangaCore

#if os(tvOS)
/// Apple TV picture zoom in the book reader (docs/BOOKS-AND-PDF.md,
/// "Picture zoom"; rules in MangaCore `BookPictureZoom`, John 2026-12-08):
///
/// - Press and hold the remote's centre (Select) on a page with a picture:
///   the page's first picture fills the screen, fitted (or at its own size
///   when it's smaller; never blown up). Pages without pictures ignore the
///   hold.
/// - Each click steps 1.5x, 2x of that first view, then back to it.
/// - Left and right (clicks) move to the page's other pictures, each in
///   its first view. Zoomed past the screen, a swipe on the touch surface
///   pans instead.
/// - Back (Menu) returns to the book on the same page.
struct BookTVPictureZoom {
    var pictures: [BookSectionLayout.Picture]
    /// Each picture's own size in points: its file's pixels (a book's
    /// picture is made for a page, not a 4K screen), known from the page's
    /// own load, so the first view doesn't change when the detail arrives.
    var ownSizes: [CGSize]
    var index: Int
    /// Into `BookPictureZoom.tvSteps`.
    var step = 0
    /// How far the picture is moved by the touch surface, in points.
    var pan: CGSize = .zero
    /// The pictures' own files at more detail, as they arrive.
    var full: [Int: UIImage] = [:]

    var picture: BookSectionLayout.Picture { pictures[index] }
    var image: UIImage { full[index] ?? picture.image }
    var ownSize: CGSize { ownSizes[index] }

    /// The scale for `screen` at the current step.
    func scale(on screen: CGSize) -> CGFloat {
        let size = ownSize
        let first = BookPictureZoom.tvFirstScale(width: Double(size.width), height: Double(size.height),
                                                 screenWidth: Double(screen.width), screenHeight: Double(screen.height))
        return CGFloat(first * BookPictureZoom.tvSteps[min(step, BookPictureZoom.tvSteps.count - 1)])
    }

    /// The pan kept inside the picture's edges (none along a side that
    /// fits on the screen).
    func clamped(_ pan: CGSize, on screen: CGSize) -> CGSize {
        let s = scale(on: screen)
        let w = ownSize.width * s, h = ownSize.height * s
        let mx = max(0, (w - screen.width) / 2), my = max(0, (h - screen.height) / 2)
        return CGSize(width: min(mx, max(-mx, pan.width)), height: min(my, max(-my, pan.height)))
    }

    func overflows(_ screen: CGSize) -> Bool {
        let s = scale(on: screen)
        return ownSize.width * s > screen.width + 1 || ownSize.height * s > screen.height + 1
    }
}

extension BookReaderSession {
    /// The TextKit page in view (Apple TV), when one is.
    var currentTextPage: (layout: BookSectionLayout, page: Int)? {
        guard edge == nil, loadState == .loaded, let layout = currentLayout as? BookSectionLayout else { return nil }
        return (layout, min(cursor.page, max(0, layout.pageCount - 1)))
    }

    /// Whether the page in view has a picture to zoom.
    var pageHasPicture: Bool {
        guard let (layout, page) = currentTextPage else { return false }
        return !layout.pictures(onPage: page).isEmpty
    }

    /// Hold on the page: zooms its first picture. False when it has none.
    @discardableResult
    func openPictureZoom() -> Bool {
        guard pictureZoom == nil, !isMenuPresented, let (layout, page) = currentTextPage else { return false }
        let pictures = layout.pictures(onPage: page)
        guard !pictures.isEmpty else { return false }
        let sizes = pictures.map { picture in picture.url.flatMap { pictureSizes[$0] } ?? picture.image.size }
        BookReadAloud.shared.pause() // It would turn the page.
        pictureZoom = BookTVPictureZoom(pictures: pictures, ownSizes: sizes, index: 0)
        loadFullPicture(0)
        return true
    }

    /// A click: the next zoom step, going round.
    func stepPictureZoom() {
        guard var zoom = pictureZoom else { return }
        zoom.step = BookPictureZoom.tvNextStep(after: zoom.step)
        zoom.pan = .zero
        pictureZoom = zoom
    }

    /// Left or right: the page's picture before or after, in its first view.
    func movePictureZoom(forward: Bool) {
        guard var zoom = pictureZoom,
              let next = BookPictureZoom.tvPicture(after: zoom.index, forward: forward, count: zoom.pictures.count) else { return }
        zoom.index = next
        zoom.step = 0
        zoom.pan = .zero
        pictureZoom = zoom
        loadFullPicture(next)
    }

    func panPictureZoom(to pan: CGSize, screen: CGSize) {
        guard var zoom = pictureZoom else { return }
        zoom.pan = zoom.clamped(pan, on: screen)
        pictureZoom = zoom
    }

    func closePictureZoom() {
        pictureZoomTask?.cancel()
        pictureZoomTask = nil
        pictureZoom = nil
    }

    /// The picture's own file at up to 4K, for detail when zoomed.
    private func loadFullPicture(_ index: Int) {
        guard let zoom = pictureZoom, zoom.full[index] == nil, let url = zoom.pictures[index].url else { return }
        pictureZoomTask?.cancel()
        let pipeline = self.pipeline
        let server = self.server
        pictureZoomTask = Task { [weak self] in
            guard let loaded = try? await pipeline.load(url, server: server, targetSize: CGSize(width: 3840, height: 3840),
                                                        scaling: .fit) else { return }
            guard let self, !Task.isCancelled, var zoom = self.pictureZoom,
                  zoom.pictures.indices.contains(index), zoom.pictures[index].url == url else { return }
            zoom.full[index] = loaded.image
            self.pictureZoom = zoom
        }
    }
}

/// The zoomed picture over the page, on the page's colour.
struct BookTVPictureZoomView: View {
    let session: BookReaderSession
    let zoom: BookTVPictureZoom

    var body: some View {
        GeometryReader { geo in
            let scale = zoom.scale(on: geo.size)
            ZStack {
                Color(uiColor: session.settings.theme.backgroundColor)
                Image(uiImage: zoom.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: zoom.ownSize.width * scale, height: zoom.ownSize.height * scale)
                    .offset(zoom.pan)
                    .accessibilityElement()
                    .accessibilityLabel("Picture")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityValue(zoom.pictures.count > 1 ? "\(zoom.index + 1) of \(zoom.pictures.count)" : "")
                    .accessibilityIdentifier("book.pictureZoom.image")
                if zoom.pictures.count > 1 {
                    VStack {
                        Spacer()
                        Text("\(zoom.index + 1) of \(zoom.pictures.count)")
                            .textStyle(.caption)
                            .foregroundStyle(Color(uiColor: session.settings.pageSecondaryColor))
                            .padding(.bottom, 44)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .animation(.easeInOut(duration: 0.25), value: zoom.step)
            .animation(.easeInOut(duration: 0.2), value: zoom.index)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.pictureZoom")
        .accessibilityValue("step \(zoom.step)")
    }
}
#endif
