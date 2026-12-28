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
                            fades: contentMode == .fill && !Platform.isTV)
                    .blur(radius: blurred ? BlurredPoster.radius : 0, opaque: true)
            }
        }
    }
}

/// How a Blurred series' poster looks.
enum BlurredPoster {
    /// Enough that shapes and faces can't be made out at poster size.
    static let radius: CGFloat = platformValue(tv: 44, touch: 24)
}
