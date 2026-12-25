import SwiftUI
import UIKit

/// The picture Share Panel shares (docs/LOOKUP.md, "Share Panel"): the
/// cropped panel framed by the logo's 「 」 brackets, optionally the bubble's
/// sentence and the selected word typed below it, then where it's from and
/// the ato。 mark. Fixed brand colours (midnight ground, ivory text) whatever
/// the app's appearance, so every shared card looks the same. No link.
struct ShareCard: View {
    let picture: CGImage
    var sentence: String?
    var word: String?
    var source: String?

    /// The card's width in points; it's rendered at 3x (1080 px).
    static let width: CGFloat = 360
    static let renderScale: CGFloat = 3
    /// The brackets' size, and the room between them and the picture.
    static let bracket: CGFloat = 26
    static let frameInset: CGFloat = 18
    /// The tallest the picture gets, in its own widths.
    static let maxAspect: CGFloat = 1.5

    static let midnight = LaunchSplashMotion.Colors.hex(0x191023) // color-ok: share card brand ground (docs/colors/tokens.json midnight)
    static let ivory = LaunchSplashMotion.Colors.hex(0xFFF1E1) // color-ok: share card brand text (docs/colors/tokens.json ivory)

    private var pictureWidth: CGFloat { Self.width - 2 * (Space.xl + Self.frameInset) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.m) {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: pictureWidth, maxHeight: pictureWidth * Self.maxAspect)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                if let sentence {
                    Text(sentence)
                        .font(AppFont.shared(.title3))
                        .foregroundStyle(Self.ivory)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let word {
                    Text(word)
                        .font(AppFont.shared(.callout))
                        .foregroundStyle(Self.ivory.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Self.frameInset)
            .overlay(alignment: .topLeading) { ShareCardBracket(closing: false).frame(width: Self.bracket, height: Self.bracket) }
            .overlay(alignment: .bottomTrailing) { ShareCardBracket(closing: true).frame(width: Self.bracket, height: Self.bracket) }
            HStack(alignment: .center, spacing: Space.m) {
                if let source {
                    Text(source)
                        .font(AppFont.shared(.caption))
                        .foregroundStyle(Self.ivory.opacity(0.72))
                        .lineLimit(2) // full-text: a shared picture; the page names the chapter in full
                }
                Spacer(minLength: 0)
                AtoMark()
                    .frame(width: AtoMark.aspect * 15, height: 15)
                    .accessibilityLabel("ato。")
            }
        }
        .padding(Space.xl)
        .frame(width: Self.width)
        .background(Self.midnight)
        .environment(\.colorScheme, .dark)
    }

    /// The card as a picture, at a fixed text size so every card looks the same.
    @MainActor
    func image() -> UIImage? {
        let renderer = ImageRenderer(content: environment(\.dynamicTypeSize, .large))
        renderer.scale = Self.renderScale
        renderer.isOpaque = true
        return renderer.uiImage
    }

    /// The card as a PNG file to share, named so it saves sensibly.
    @MainActor
    func file() -> URL? { Self.write(image(), folder: "SharePanel", name: "Panel.png") }

    /// Writes a card's picture as the only file of a temporary folder.
    static func write(_ image: UIImage?, folder: String, name: String) -> URL? {
        guard let data = image?.pngData() else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let url = folder.appendingPathComponent(name)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              (try? data.write(to: url)) != nil else { return nil }
        return url
    }
}

/// One of the logo's corner brackets (v6.40 master, `LaunchSplashMotion.Shapes.bracket`),
/// with its own gradient: logo art, not a UI colour.
struct ShareCardBracket: View {
    /// The closing 」, the opening 「 turned half a circle.
    var closing: Bool

    var body: some View {
        Canvas { context, size in
            var c = context
            let unit = min(size.width, size.height) / 125
            if closing {
                c.translateBy(x: size.width / 2, y: size.height / 2)
                c.rotate(by: .degrees(180))
                c.translateBy(x: -size.width / 2, y: -size.height / 2)
            }
            c.scaleBy(x: unit, y: unit)
            c.fill(LaunchSplashMotion.Shapes.bracket,
                   with: .radialGradient(LaunchSplashMotion.Colors(.dark).bracket, center: CGPoint(x: 18, y: 18),
                                         startRadius: 0, endRadius: 110))
        }
        .accessibilityHidden(true)
    }
}
