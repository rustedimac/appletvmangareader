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
                        .font(.title3)
                        .foregroundStyle(Self.ivory)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let word {
                    Text(word)
                        .font(.callout)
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
                        .font(.caption)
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
    func file() -> URL? {
        guard let data = image()?.pngData() else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SharePanel", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let url = folder.appendingPathComponent("Panel.png")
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

/// The ato。 mark (v6.40 lettering and ring, the lockup's own spacing),
/// sized to the frame it's given: ivory with the orange ring (`.dark`, for
/// a dark ground) or the `_LIGHT` masters (`.light`).
struct AtoMark: View {
    var palette: LaunchSplashMotion.Palette = .dark

    /// Width over height of the mark.
    static var aspect: CGFloat { bounds.height > 0 ? bounds.width / bounds.height : 2.4 }

    var body: some View {
        Canvas { context, size in
            let b = Self.bounds
            guard b.width > 0, b.height > 0 else { return }
            let s = min(size.width / b.width, size.height / b.height)
            var c = context
            c.translateBy(x: (size.width - b.width * s) / 2, y: (size.height - b.height * s) / 2)
            c.scaleBy(x: s, y: s)
            c.translateBy(x: -b.minX, y: -b.minY)
            let colors = LaunchSplashMotion.Colors(palette)
            c.fill(Self.letters, with: .color(colors.lettering), style: FillStyle(eoFill: true))
            var ring = c
            ring.translateBy(x: Self.ringAt.x, y: Self.ringAt.y)
            ring.stroke(LaunchSplashMotion.Shapes.ring,
                        with: .linearGradient(colors.ring, startPoint: CGPoint(x: 0, y: 15), endPoint: CGPoint(x: 0, y: 87)),
                        lineWidth: 14)
        }
    }

    /// Where the ring sits in the lockup's units (`LaunchSplashMotion.draw`).
    private static let ringAt = CGPoint(x: 558.652, y: 475.087)

    /// a, t and o in the lockup's units.
    private static let letters: Path = {
        var p = Path()
        p.addPath(LaunchSplashMotion.Shapes.a, transform: CGAffineTransform(translationX: 180, y: 406))
        p.addPath(LaunchSplashMotion.Shapes.t, transform: CGAffineTransform(translationX: 350, y: 368))
        p.addPath(LaunchSplashMotion.Shapes.o, transform: CGAffineTransform(translationX: 435, y: 406))
        return p
    }()

    /// The lettering and the ring's outer edge (its centre line ± 7).
    private static let bounds: CGRect = {
        let ring = CGRect(x: ringAt.x + 15, y: ringAt.y + 15, width: 72, height: 72)
        return letters.boundingRect.union(ring)
    }()
}
