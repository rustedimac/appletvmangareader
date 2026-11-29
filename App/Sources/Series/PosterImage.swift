import SwiftUI
import MangaCore

/// A cover image through the shared image pipeline (`RemoteImage`), with
/// the series title shown on a tinted card while it loads or when there is
/// no cover.
///
/// `blurred` is for series a profile's content filter blurs
/// (`ContentLevel.blurred`): the cover is blurred past recognition under a
/// dark scrim with a lock, so only the title (under the poster) tells what
/// it is. The title card is left out too, since it would sit unblurred.
struct PosterImage: View {
    let url: URL?
    let server: MangaServer?
    var title: String = ""
    var blurred = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.28), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
            if !blurred {
                Text(title)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(16)
            }
            if url != nil {
                RemoteImage(url: url, server: server, contentMode: .fill)
                    .blur(radius: blurred ? BlurredPoster.radius : 0, opaque: true)
            }
            if blurred {
                Color.black.opacity(BlurredPoster.scrimOpacity)
                Image(systemName: "lock.fill")
                    .font(BlurredPoster.lockFont)
                    .foregroundStyle(.white.opacity(0.85))
                    .accessibilityHidden(true)
            }
        }
    }
}

/// How a Blurred series' poster looks.
enum BlurredPoster {
    /// Enough that shapes and faces can't be made out at poster size.
    static let radius: CGFloat = platformValue(tv: 44, touch: 24)
    static let scrimOpacity = 0.35
    #if os(tvOS)
    static let lockFont: Font = .title2
    #else
    static let lockFont: Font = .title3
    #endif
}
