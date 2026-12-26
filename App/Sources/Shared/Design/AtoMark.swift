import SwiftUI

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
