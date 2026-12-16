import SwiftUI
import MangaCore

/// The always-on chapter progress bar's line, shared by iPhone, iPad
/// (`ReaderProgressStrip`) and Apple TV (`ReaderProgressStripTV`): the
/// chapter's progress in orange over a track, and nothing else (John,
/// 2026-12-16). It sits on a band of the page background along the
/// screen's bottom edge (`band`), so no picture shows under it even where
/// a page or a vertical strip draws past its own frame.
struct ReaderProgressLine: View {
    let session: ReaderSession
    let content: ChapterProgressStrip.Content
    let height: CGFloat
    @Environment(\.appIsDark) private var appIsDark

    /// The page background's band under the line, across the whole width.
    static func band(_ session: ReaderSession, height: CGFloat, appIsDark: Bool) -> some View {
        session.settings.background.color(appIsDark: appIsDark)
            .frame(height: height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea()
    }

    var body: some View {
        let rtl = session.settings.mode == .paged && session.settings.direction == .rightToLeft
        // Dark on a white page, light on black and grey ones.
        let track: Color = session.settings.background.resolved(appIsDark: appIsDark) == .white
            ? .black.opacity(0.2) : .white.opacity(0.3)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(AppColor.progress)
                    .frame(width: max(height, geo.size.width * content.fraction))
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.2), value: content.fraction)
        // Page 1 on the right for right-to-left manga, as on the slider.
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .ignore)
        // A volume label already says "Vol."; a bare number is a chapter.
        .accessibilityLabel(Text(content.current.hasPrefix("Vol.") ? content.current : "Chapter \(content.current)"))
        .accessibilityValue(Text("\(Int((content.fraction * 100).rounded())) percent"))
        .accessibilityIdentifier("reader.progressStrip")
    }
}
