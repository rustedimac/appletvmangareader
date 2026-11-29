import SwiftUI
import MangaCore

/// A cover image through the shared image pipeline (`RemoteImage`), with
/// the series title shown on a tinted card while it loads or when there is
/// no cover.
struct PosterImage: View {
    let url: URL?
    let server: MangaServer?
    var title: String = ""

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.28), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
            Text(title)
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.7))
                .padding(16)
            if url != nil {
                RemoteImage(url: url, server: server, contentMode: .fill)
            }
        }
    }
}

#if os(tvOS)
/// A series cover enlarged over the series page (John, 2026-11-29: "not its
/// own page or fullscreen, enlarged view only"): the whole cover, never
/// cropped, as tall as the safe area allows, on a dimmed page. The caller
/// closes it on Menu or Select.
struct CoverOverlay: View {
    let url: URL?
    let server: MangaServer?
    let title: String
    let close: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(CoverOverlayMetrics.scrimOpacity)
                .ignoresSafeArea()
            Group {
                if url != nil {
                    RemoteImage(url: url, server: server, contentMode: .fit)
                } else {
                    PosterImage(url: nil, server: server, title: title)
                        .aspectRatio(2 / 3, contentMode: .fit)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.poster))
            .shadow(color: .black.opacity(0.5), radius: Space.l)
            .padding(.vertical, Layout.safeTop)
            .padding(.horizontal, Layout.safeSide)
        }
        // Holds focus so Menu and Select reach it; draws no highlight.
        .focusable() // focus-ok: an enlarged image with nothing to press but close
        .focused($focused)
        .onTapGesture { close() }
        .onAppear { DispatchQueue.main.async { focused = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cover of \(title)")
        .accessibilityHint("Press Menu to close")
        .accessibilityIdentifier("series.coverViewer")
    }
}

enum CoverOverlayMetrics {
    /// Dims the series page behind the enlarged cover.
    static let scrimOpacity: Double = 0.7
}
#endif
