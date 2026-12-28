import SwiftUI
import MangaCore

/// A cover image through the shared image pipeline (`RemoteImage`), with
/// the series title shown on a tinted card while it loads or when there is
/// no cover.
///
/// `blurred` is for series a profile's content filter blurs
/// (`ContentLevel.blursCover`): the cover is blurred past recognition, with
/// nothing on top (no lock), so only the title (under the poster) tells
/// what it is. The title card is left out too, since it would sit unblurred.
struct PosterImage: View {
    let url: URL?
    let server: MangaServer?
    var title: String = ""
    /// `.fill` for posters; `.fit` shows the whole cover (CoverViewer).
    var contentMode: ContentMode = .fill
    var blurred = false
    /// The corners its place gives it, for the line round a pale cover.
    var radius = Radius.cover
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            PosterPlaceholder.fill
            // No empty title: its padding alone is larger than the On Deck
            // bar's cover, which it zoomed in.
            if !blurred, !title.isEmpty {
                Text(title)
                    .textStyle(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(PosterPlaceholder.text)
                    .padding(Platform.isMac ? Space.s : 16) // the Mac's small cover beside the grid
                    // The caption under the cover grows; here a word would break.
                    .dynamicTypeSize(...(Platform.isTV ? DynamicTypeSize.accessibility5 : .large))
            }
            if url != nil {
                RemoteImage(url: url, server: server, contentMode: contentMode,
                            fades: contentMode == .fill && !Platform.isTV,
                            showsFailure: !Platform.isMac || blurred || title.isEmpty)
                    .blur(radius: blurred ? BlurredPoster.radius : 0, opaque: true)
            }
        }
        .overlay {
            // A white cover on a white page has no edge of its own.
            if Platform.isMac, colorScheme == .light, contentMode == .fill {
                RoundedRectangle(cornerRadius: radius).strokeBorder(.black.opacity(0.11), lineWidth: 0.5) // chrome-ok: a cover's edge
                    .allowsHitTesting(false)
            }
        }
    }
}

/// How a Blurred series' poster looks.
enum BlurredPoster {
    /// Enough that shapes and faces can't be made out at poster size.
    static let radius: CGFloat = platformValue(tv: 44, touch: 24)
}
