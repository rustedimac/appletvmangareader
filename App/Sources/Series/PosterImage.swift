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
/// A series cover full size: the whole image, fitted to the screen on
/// black, never cropped (John, 2026-11-29). Menu closes it.
struct CoverViewer: View {
    let url: URL?
    let server: MangaServer?
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if url != nil {
                RemoteImage(url: url, server: server, contentMode: .fit)
                    .padding(.vertical, Layout.safeTop)
            } else {
                Text(title)
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        // Holds focus so Menu reaches this screen; draws nothing.
        .focusable() // focus-ok: full-screen image with nothing to press
        .onExitCommand { dismiss() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cover of \(title)")
        .accessibilityIdentifier("series.coverViewer")
    }
}
#endif
