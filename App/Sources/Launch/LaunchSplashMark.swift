import SwiftUI

/// The launch splash's mark: the ato。 logo moving from the iOS app icon's
/// pose into the ato。 READER lockup (John's
/// `design/maru/app-splash-motion-devices.html`, 2026-12-07).
///
/// It draws only the mark, in its 1024-unit square, scaled as one piece to
/// the frame it's given (the caller passes min(width, height) × K, centred).
/// No background. Positions, timings and curves are the motion file's
/// numbers, unchanged; the shapes are the v6.40 Medium masters' paths
/// (logo handoff zip, `brand/Ato_Lockup_with_brackets_v6_40.svg`).
///
/// `elapsed` is milliseconds since the motion started: 0 is the first
/// frame (the iOS icon pose, which the launch screens show), and anything
/// from `LaunchSplashMotion.duration` on is the last.
struct LaunchSplashMark: View {
    var elapsed: Double
    var ending: LaunchSplashMotion.Ending = .cornerBrackets
    var palette: LaunchSplashMotion.Palette = .dark

    var body: some View {
        Canvas { context, size in
            LaunchSplashMotion.draw(LaunchSplashMotion.frame(at: elapsed, ending: ending),
                                    palette: palette, in: context, size: size)
        }
        .accessibilityHidden(true)
    }
}

/// Plays the mark: holds the first frame while `startedAt` is nil, then
/// runs the motion from that moment. For Reduce Motion, pass
/// `LaunchSplashMotion.finishedStart` to show the last frame at once.
struct LaunchSplashMarkPlayer: View {
    var startedAt: Date?
    var ending: LaunchSplashMotion.Ending = .cornerBrackets
    var palette: LaunchSplashMotion.Palette = .dark

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: isStill)) { timeline in
            LaunchSplashMark(elapsed: startedAt.map { max(0, timeline.date.timeIntervalSince($0) * 1000) } ?? 0,
                             ending: ending, palette: palette)
        }
    }

    /// Nothing to animate: holding the first frame, or already past the last.
    private var isStill: Bool {
        guard let startedAt else { return true }
        return Date().timeIntervalSince(startedAt) * 1000 > LaunchSplashMotion.duration
    }
}

/// The motion file's timeline and drawing, in its 1024-unit space.
enum LaunchSplashMotion {
    /// Where the brackets end.
    enum Ending: Equatable {
        /// The motion file's lockup: corner brackets around ato。 READER.
        case cornerBrackets
        /// Logo 6.41 (Apple TV icon, Top Shelf, Lockup with brackets): a
        /// square 650-unit frame centred on (415, 523.5), lettering 1.2×
        /// about that centre (`design/logo/proposals/square-lockups/final/make_square.py`).
        case squareBrackets
    }

    /// Dark: ivory lettering, for the logo's midnight ground (the motion
    /// file). Light: the `_LIGHT` masters (midnight lettering, deeper ring
    /// and brackets), for a light ground.
    enum Palette { case dark, light }

    /// One pose: translate, then a uniform scale (the file's `place`).
    struct Pose: Equatable {
        var x: Double, y: Double, s: Double
    }

    struct Frame: Equatable {
        var opening: Pose
        var closing: Pose
        /// The a and the 。 ring in the icon pose (true) or in the lockup.
        var iconLetters: Bool
        /// The a and the ring.
        var markOpacity: Double
        /// t, o and READER.
        var restOpacity: Double
        var ending: Ending
    }

    // MARK: Timeline (ms, the file's T at 1.5x speed)

    static let hold = 193.0
    static let closeEnd = 493.0
    static let squareEnd = 540.0
    static let expandEnd = 1073.0
    static let markIn = (start: 673.0, end: 873.0)
    static let restIn = (start: 620.0, end: 973.0)
    /// The whole motion; from here on it's the last frame.
    static let duration = expandEnd

    /// A start that shows the last frame at once (Reduce Motion).
    static var finishedStart: Date { Date(timeIntervalSinceNow: -(duration / 1000) - 1) }

    // MARK: Poses (the file's SQ, S_O, S_C, S_A, S_R, MAP, E_*)

    static let square = Pose(x: 368.25, y: 368.25, s: 2.3)
    static let iconOpening = Pose(x: 136, y: 136, s: 2.3)
    static let iconClosing = Pose(x: 600.5, y: 600.5, s: 2.3)
    static let iconA = Pose(x: 184.7, y: 333.65, s: 2.3)
    static let iconRing = Pose(x: 549.5, y: 481.05, s: 2.3)

    /// The lockup's own units onto the 1024 canvas (the file's `toCanvas`,
    /// MAP = translate(135.5 207.5) scale(0.9) translate(3.4 -185.6)).
    static func toCanvas(_ x: Double, _ y: Double) -> Pose {
        Pose(x: 135.5 + 0.9 * (x + 3.4), y: 207.5 + 0.9 * (y - 185.6), s: 0.765)
    }

    static let squareCentre = (x: 415.0, y: 523.5)
    static let squareSide = 650.0
    static let squareLettering = 1.2

    static func endOpening(_ ending: Ending) -> Pose {
        switch ending {
        case .cornerBrackets: toCanvas(53.875, 241.875)
        case .squareBrackets: toCanvas(squareCentre.x - squareSide / 2, squareCentre.y - squareSide / 2)
        }
    }

    static func endClosing(_ ending: Ending) -> Pose {
        switch ending {
        case .cornerBrackets: toCanvas(669.875, 698.875)
        case .squareBrackets:
            toCanvas(squareCentre.x + squareSide / 2 - 106.25, squareCentre.y + squareSide / 2 - 106.25)
        }
    }

    // MARK: Frames

    static func frame(at ms: Double, ending: Ending) -> Frame {
        let endO = endOpening(ending), endC = endClosing(ending)
        let opening: Pose, closing: Pose
        if ms < hold {
            (opening, closing) = (iconOpening, iconClosing)
        } else if ms < closeEnd {
            let t = easeClose((ms - hold) / (closeEnd - hold))
            (opening, closing) = (mix(iconOpening, square, t), mix(iconClosing, square, t))
        } else if ms < squareEnd {
            (opening, closing) = (square, square)
        } else if ms < expandEnd {
            let t = easeExpand((ms - squareEnd) / (expandEnd - squareEnd))
            (opening, closing) = (mix(square, endO, t), mix(square, endC, t))
        } else {
            (opening, closing) = (endO, endC)
        }

        let iconLetters = ms < squareEnd
        let markOpacity: Double
        if iconLetters {
            // The icon's a and ring fade out between a quarter and 45 percent of the close.
            let fadeStart = hold + 0.25 * (closeEnd - hold)
            let fadeEnd = hold + 0.45 * (closeEnd - hold)
            markOpacity = ms < fadeStart ? 1 : 1 - clamp((ms - fadeStart) / (fadeEnd - fadeStart))
        } else {
            markOpacity = ms < markIn.start ? 0 : easeOut(clamp((ms - markIn.start) / (markIn.end - markIn.start)))
        }
        let restOpacity = easeOut(clamp((ms - restIn.start) / (restIn.end - restIn.start)))
        return Frame(opening: opening, closing: closing, iconLetters: iconLetters,
                     markOpacity: markOpacity, restOpacity: restOpacity, ending: ending)
    }

    // MARK: Curves

    static let easeClose = CubicBezier(0.3, 0.25, 0.25, 1)
    static let easeExpand = CubicBezier(0.25, 0.05, 0.2, 1)
    static let easeOut = CubicBezier(0.2, 0.7, 0.3, 1)

    static func clamp(_ v: Double) -> Double { min(1, max(0, v)) }

    static func mix(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
        Pose(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, s: a.s + (b.s - a.s) * t)
    }

    /// CSS cubic-bezier(x1, y1, x2, y2), solved the way the motion file does.
    struct CubicBezier: Sendable {
        let ax, bx, cx, ay, by, cy: Double

        init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
            cx = 3 * x1; bx = 3 * (x2 - x1) - cx; ax = 1 - cx - bx
            cy = 3 * y1; by = 3 * (y2 - y1) - cy; ay = 1 - cy - by
        }

        func callAsFunction(_ x: Double) -> Double {
            var t = x
            for _ in 0..<10 {
                let e = ((ax * t + bx) * t + cx) * t - x
                let d = (3 * ax * t + 2 * bx) * t + cx
                if abs(e) < 1e-7 || abs(d) < 1e-7 { break }
                t -= e / d
            }
            t = min(1, max(0, t))
            return ((ay * t + by) * t + cy) * t
        }
    }

    // MARK: Drawing

    static func draw(_ frame: Frame, palette: Palette, in context: GraphicsContext, size: CGSize) {
        var canvas = context
        let side = min(size.width, size.height)
        canvas.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
        canvas.scaleBy(x: side / 1024, y: side / 1024)
        let colors = Colors(palette)

        drawBracket(at: frame.opening, rotated: false, colors: colors, in: canvas)
        drawBracket(at: frame.closing, rotated: true, colors: colors, in: canvas)

        if frame.markOpacity > 0 {
            var mark = canvas
            mark.opacity = frame.markOpacity
            if frame.iconLetters {
                placed(mark, iconA).fill(Shapes.a, with: .color(colors.lettering), style: FillStyle(eoFill: true))
                strokeRing(colors: colors, in: placed(mark, iconRing))
            } else {
                var a = lockupSpace(mark, ending: frame.ending)
                a.translateBy(x: 180, y: 406)
                a.fill(Shapes.a, with: .color(colors.lettering), style: FillStyle(eoFill: true))
                var ring = lockupSpace(mark, ending: frame.ending)
                ring.translateBy(x: 558.652, y: 475.087)
                strokeRing(colors: colors, in: ring)
            }
        }

        if frame.restOpacity > 0 {
            var rest = lockupSpace(canvas, ending: frame.ending)
            rest.opacity = frame.restOpacity
            var t = rest
            t.translateBy(x: 350, y: 368)
            t.fill(Shapes.t, with: .color(colors.lettering), style: FillStyle(eoFill: true))
            var o = rest
            o.translateBy(x: 435, y: 406)
            o.fill(Shapes.o, with: .color(colors.lettering), style: FillStyle(eoFill: true))
            rest.fill(Shapes.reader, with: .color(colors.lettering))
        }
    }

    /// The canvas in the lockup's own units (the file's MAP), with the
    /// 6.41 lettering scale for the square ending.
    private static func lockupSpace(_ canvas: GraphicsContext, ending: Ending) -> GraphicsContext {
        var c = canvas
        c.translateBy(x: 135.5, y: 207.5)
        c.scaleBy(x: 0.9, y: 0.9)
        c.translateBy(x: 3.4, y: -185.6)
        if ending == .squareBrackets {
            c.translateBy(x: squareCentre.x, y: squareCentre.y)
            c.scaleBy(x: squareLettering, y: squareLettering)
            c.translateBy(x: -squareCentre.x, y: -squareCentre.y)
        }
        return c
    }

    private static func placed(_ canvas: GraphicsContext, _ pose: Pose) -> GraphicsContext {
        var c = canvas
        c.translateBy(x: pose.x, y: pose.y)
        c.scaleBy(x: pose.s, y: pose.s)
        return c
    }

    private static func drawBracket(at pose: Pose, rotated: Bool, colors: Colors, in canvas: GraphicsContext) {
        var c = placed(canvas, pose)
        if rotated {
            c.translateBy(x: 62.5, y: 62.5)
            c.rotate(by: .degrees(180))
            c.translateBy(x: -62.5, y: -62.5)
        }
        c.fill(Shapes.bracket, with: .radialGradient(colors.bracket, center: CGPoint(x: 18, y: 18),
                                                      startRadius: 0, endRadius: 110))
    }

    private static func strokeRing(colors: Colors, in c: GraphicsContext) {
        c.stroke(Shapes.ring, with: .linearGradient(colors.ring, startPoint: CGPoint(x: 0, y: 15),
                                                   endPoint: CGPoint(x: 0, y: 87)), lineWidth: 14)
    }

    // MARK: Colours (the masters' own gradients: logo art, not UI colours)

    struct Colors {
        let lettering: Color
        let ring: Gradient
        let bracket: Gradient

        init(_ palette: Palette) {
            switch palette {
            case .dark:
                lettering = Self.hex(0xFFF1E1) // color-ok: logo art
                ring = Gradient(stops: [.init(color: Self.hex(0xFFC979), location: 0), // color-ok: logo art
                                        .init(color: Self.hex(0xFFB45E), location: 0.38), // color-ok: logo art
                                        .init(color: Self.hex(0xFF942A), location: 0.70), // color-ok: logo art
                                        .init(color: Self.hex(0xFC7909), location: 1)]) // color-ok: logo art
                bracket = Self.bracketGradient([0xFFC078, 0xFFAC70, 0xE78AA5, 0xC363BE, // color-ok: logo art
                                                0x913BA8, 0x752D93, 0x672184, 0x672184]) // color-ok: logo art
            case .light:
                lettering = Self.hex(0x191023) // color-ok: logo art
                ring = Gradient(stops: [.init(color: Self.hex(0xC8641E), location: 0), // color-ok: logo art
                                        .init(color: Self.hex(0xB4561A), location: 1)]) // color-ok: logo art
                bracket = Self.bracketGradient([0xE07A2E, 0xD86A38, 0xC24F7A, 0xA23C9A, // color-ok: logo art
                                                0x7A2A92, 0x62207E, 0x561A74, 0x561A74]) // color-ok: logo art
            }
        }

        /// `bracket_seamless`: the same offsets and opacities in both palettes.
        private static func bracketGradient(_ hexes: [UInt32]) -> Gradient {
            let offsets = [0.0, 0.15, 0.31, 0.49, 0.67, 0.78, 0.9, 1.0]
            let alphas = [1.0, 1, 1, 1, 0.96, 0.76, 0.3, 0]
            return Gradient(stops: hexes.indices.map {
                .init(color: hex(hexes[$0]).opacity(alphas[$0]), location: offsets[$0])
            })
        }

        static func hex(_ v: UInt32) -> Color {
            Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
        }
    }

    // MARK: Shapes (v6.40 Medium masters, each in its own units)

    enum Shapes {
        /// `M 0 125 V 38 A 38 38 0 0 1 38 0 H 125 V 25.575447 H 38
        /// A 12.424553 12.424553 0 0 0 25.575447 38 V 125 Z`: both arcs are
        /// quarter circles about (38, 38).
        static let bracket: Path = {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: 125))
            p.addLine(to: CGPoint(x: 0, y: 38))
            p.addArc(center: CGPoint(x: 38, y: 38), radius: 38,
                     startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            p.addLine(to: CGPoint(x: 125, y: 0))
            p.addLine(to: CGPoint(x: 125, y: 25.575447))
            p.addLine(to: CGPoint(x: 38, y: 25.575447))
            p.addArc(center: CGPoint(x: 38, y: 38), radius: 12.424553,
                     startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
            p.addLine(to: CGPoint(x: 25.575447, y: 125))
            p.closeSubpath()
            return p
        }()

        /// The 。 ring's centre line: circle (51, 51) r 29, stroked 14.
        static let ring = Path(ellipseIn: CGRect(x: 22, y: 22, width: 58, height: 58))

        static let a = SVGPathData.path(
            """
            M 39.35 39.61 C 39.35 45.41 43.84 47.62 49.03 47.62 C 61.61 47.62 64.29 37.24 70.95 29.07 C 78.60\
             19.70 88.85 14.25 101.07 14.25 C 113.04 14.25 120.34 19.89 120.34 32.36 C 120.34 36.63 117.68 52.76\
             114.80 55.44 C 114.16 56.03 113.43 56.35 112.62 56.62 C 110.39 57.36 107.62 57.69 105.29 58.19 \
            C 100.98 59.13 96.68 60.19 92.37 61.15 C 63.98 67.51 23.26 77.43 9.17 105.81 C 6.45 111.28 4.65 117.45\
             4.65 123.59 C 4.65 141.89 20.89 150.56 37.33 150.56 C 50.70 150.56 62.32 146.17 73.66 139.40 C 77.90\
             136.86 82.71 133.47 86.53 130.32 C 88.00 129.11 89.52 127.91 90.94 126.64 C 92.34 125.40 98.50 119.12\
             99.88 119.12 C 101.03 119.12 101.13 120.17 101.28 121.11 C 101.55 122.80 101.47 124.62 101.65 126.34\
             C 102.20 131.38 104.01 136.14 107.59 139.81 C 111.65 143.98 117.47 145.96 123.22 145.96 C 136.30\
             145.96 149.53 138.01 157.62 128.05 C 158.62 126.82 161.20 123.37 161.20 121.82 C 161.20 120.92 160.96\
             120.24 160.32 119.57 C 158.12 117.24 153.22 121.84 150.94 123.00 C 149.13 123.91 147.00 124.64 144.96\
             124.64 C 138.56 124.64 135.93 120.40 135.93 114.47 C 135.93 107.88 138.28 100.56 139.90 94.16 C\
             141.49 87.94 142.76 81.68 144.43 75.45 C 146.30 68.52 148.04 61.60 149.58 54.58 C 150.66 49.66 151.92\
             44.34 151.92 39.29 C 151.92 18.48 135.92 8.23 117.22 5.27 C 113.46 4.68 109.07 4.60 105.25 4.60\
             C 97.26 4.60 89.50 5.71 81.78 7.78 C 69.10 11.17 39.35 23.94 39.35 39.61 Z M 112.18 68.80 C 112.18\
             70.49 111.46 73.00 111.05 74.69 C 110.32 77.69 109.54 80.67 108.77 83.66 C 107.77 87.54 106.81 91.43\
             105.86 95.32 C 105.35 97.40 104.76 100.71 103.80 102.53 C 102.86 104.33 100.50 106.51 99.01 107.95\
             C 90.15 116.55 75.11 124.76 62.50 124.76 C 52.75 124.76 43.36 120.20 43.36 109.21 C 43.36 83.17\
             82.73 72.18 102.99 68.00 C 104.60 67.67 110.68 66.23 111.80 67.39 C 112.18 67.79 112.18 68.28 112.18\
             68.80 Z
            """)
        static let t = SVGPathData.path(
            """
            M 4.67 56.83 C 4.67 57.56 4.57 57.89 5.22 58.38 C 6.41 59.28 15.86 59.12 17.89 59.12 C 19.13 59.12\
             23.78 58.88 24.64 59.12 C 25.79 59.44 26.34 60.45 26.34 61.58 C 26.34 63.73 25.46 66.80 24.96 68.94\
             C 23.93 73.32 22.77 77.67 21.68 82.04 C 18.34 95.38 15.20 108.76 11.90 122.11 C 9.45 132.01 5.66\
             143.51 5.66 153.67 C 5.66 173.15 18.09 184.20 37.21 184.20 C 52.96 184.20 66.95 177.58 77.06 165.52\
             C 78.17 164.18 81.00 160.94 81.00 159.25 C 81.00 157.71 79.63 155.79 77.96 155.95 C 76.60 156.08\
             73.47 158.47 72.12 159.26 C 67.67 161.86 62.20 163.92 56.99 163.92 C 46.28 163.92 40.55 156.66 40.55\
             146.34 C 40.55 143.27 41.02 140.17 41.64 137.17 C 42.55 132.71 43.80 128.24 44.92 123.82 C 46.80\
             116.40 48.67 108.94 50.47 101.50 C 53.07 90.78 55.75 80.17 58.54 69.50 C 59.11 67.30 59.94 61.75\
             61.26 60.19 C 61.60 59.78 61.95 59.51 62.47 59.35 C 63.69 58.95 67.72 59.13 69.21 59.13 C 72.54\
             59.12 94.60 59.41 95.86 58.39 C 97.18 57.33 98.95 50.27 98.95 48.47 C 98.95 47.89 98.88 47.01 98.39\
             46.62 C 97.43 45.84 81.61 45.99 79.20 45.99 C 76.69 45.99 67.79 46.38 66.11 45.00 C 65.43 44.44\
             65.32 43.83 65.32 42.99 C 65.32 40.60 66.88 36.25 67.53 33.77 C 69.22 27.24 70.88 20.69 72.48 14.13\
             C 72.86 12.58 74.05 8.69 74.05 7.31 C 74.05 5.32 72.24 4.80 70.48 4.80 C 69.28 4.80 68.16 4.98 67.20\
             5.77 C 66.08 6.69 64.80 8.60 63.82 9.77 C 61.64 12.39 59.41 15.01 57.17 17.57 C 51.79 23.70 44.26\
             30.28 37.69 35.13 C 31.85 39.44 25.57 43.09 18.99 46.15 C 16.95 47.10 14.88 47.99 12.79 48.83 C\
             10.93 49.59 7.95 50.49 6.48 51.80 C 5.18 52.96 4.67 55.14 4.67 56.83 Z
            """)
        static let o = SVGPathData.path(
            """
            M 4.43 88.84 C 4.43 94.08 4.86 99.63 6.16 104.71 C 7.40 109.53 9.48 113.94 12.01 118.21 C 22.68 136.23\
             40.92 144.53 61.45 144.53 C 105.36 144.53 143.57 105.46 143.57 61.73 C 143.57 34.17 128.43 12.17\
             100.77 6.42 C 98.32 5.91 95.35 5.33 92.88 5.12 C 90.85 4.95 88.43 5.00 86.38 5.00 C 42.48 5.00 4.43\
             45.46 4.43 88.84 Z M 109.00 51.61 C 109.00 59.78 108.37 66.68 106.70 74.69 C 102.56 94.59 87.99\
             134.36 63.21 134.36 C 43.70 134.36 39.01 109.83 39.01 94.63 C 39.01 70.47 49.81 30.43 72.75 18.34\
             C 76.75 16.23 81.34 14.77 85.89 14.77 C 101.19 14.77 107.34 29.62 108.76 42.62 C 109.08 45.55 109.00\
             48.66 109.00 51.61 Z
            """)
        /// READER: outlined Zen Kaku Gothic New Medium (OFL 1.1, docs/CREDITS.md).
        static let reader = SVGPathData.path(
            """
            M184.468 674.8V616.0H210.76Q219.076 616.0 223.654 619.864Q228.232 623.728 228.232 632.1279999999999\
            Q228.232 639.6039999999999 224.62 643.5519999999999Q221.00799999999998 647.5 214.12 648.1719999999999\
            L227.812 674.8H218.824L206.05599999999998 648.5079999999999H192.112V674.8ZM192.112 641.1999999999999\
            H209.83599999999998Q214.876 641.1999999999999 217.522 639.058Q220.168 636.9159999999999 220.168 632.1279999999999\
            Q220.168 627.424 217.522 625.324Q214.876 623.2239999999999 209.83599999999998 623.2239999999999H192.112\
            ZM255.712 674.8V616.0H293.764V623.2239999999999H263.356V641.116H291.076V648.424H263.356V667.5759999999999\
            H294.772V674.8ZM316.792 674.8 339.724 616.0H346.52799999999996L369.46 674.8H360.808L355.17999999999995\
             659.764H330.904L325.276 674.8ZM333.508 652.54H352.57599999999996L343.168 627.0039999999999ZM394.50399999999996\
             674.8V616.0H412.56399999999996Q421.8039999999999 616.0 428.14599999999996 619.612Q434.48799999999994\
             623.2239999999999 437.8059999999999 629.818Q441.1239999999999 636.4119999999999 441.1239999999999\
             645.4Q441.1239999999999 654.304 437.8059999999999 660.9399999999999Q434.48799999999994 667.5759999999999\
             428.14599999999996 671.1879999999999Q421.8039999999999 674.8 412.56399999999996 674.8ZM402.14799999999997\
             667.5759999999999H412.05999999999995Q419.11599999999993 667.5759999999999 423.7779999999999 664.762\
            Q428.43999999999994 661.948 430.7919999999999 656.95Q433.14399999999995 651.952 433.14399999999995\
             645.4Q433.14399999999995 638.764 430.7919999999999 633.808Q428.43999999999994 628.852 423.7779999999999\
             626.038Q419.11599999999993 623.2239999999999 412.05999999999995 623.2239999999999H402.14799999999997\
            ZM468.436 674.8V616.0H506.48799999999994V623.2239999999999H476.08V641.116H503.79999999999995V648.424\
            H476.08V667.5759999999999H507.496V674.8ZM534.8079999999999 674.8V616.0H561.0999999999999Q569.4159999999999\
             616.0 573.9939999999999 619.864Q578.5719999999999 623.728 578.5719999999999 632.1279999999999Q578.5719999999999\
             639.6039999999999 574.9599999999999 643.5519999999999Q571.348 647.5 564.4599999999999 648.1719999999999\
            L578.1519999999999 674.8H569.1639999999999L556.396 648.5079999999999H542.4519999999999V674.8ZM542.4519999999999\
             641.1999999999999H560.1759999999999Q565.2159999999999 641.1999999999999 567.8619999999999 639.058\
            Q570.5079999999999 636.9159999999999 570.5079999999999 632.1279999999999Q570.5079999999999 627.424\
             567.8619999999999 625.324Q565.2159999999999 623.2239999999999 560.1759999999999 623.2239999999999\
            H542.4519999999999Z
            """)
    }
}

/// Reads the absolute commands the logo masters use (M L H V C Q Z).
enum SVGPathData {
    static func path(_ data: String) -> Path {
        // Tokens: command letters and numbers ("-" and a second "." start a new number).
        var tokens: [String] = []
        var number = ""
        func endNumber() { if !number.isEmpty { tokens.append(number); number = "" } }
        for ch in data {
            if ch.isLetter {
                endNumber(); tokens.append(String(ch))
            } else if ch == " " || ch == "," {
                endNumber()
            } else if (ch == "-" && !number.isEmpty) || (ch == "." && number.contains(".")) {
                endNumber(); number = String(ch)
            } else {
                number.append(ch)
            }
        }
        endNumber()

        var p = Path()
        var i = 0
        var command = "M"
        var current = CGPoint.zero
        var start = CGPoint.zero
        func next() -> Double { defer { i += 1 }; return Double(tokens[i]) ?? 0 }
        func point() -> CGPoint { let x = next(); return CGPoint(x: x, y: next()) }
        while i < tokens.count {
            if Double(tokens[i]) == nil { command = tokens[i]; i += 1 }
            switch command {
            case "M":
                current = point(); start = current; p.move(to: current)
                command = "L"  // Pairs after an M are lines.
            case "L":
                current = point(); p.addLine(to: current)
            case "H":
                current.x = next(); p.addLine(to: current)
            case "V":
                current.y = next(); p.addLine(to: current)
            case "C":
                let c1 = point(), c2 = point()
                current = point(); p.addCurve(to: current, control1: c1, control2: c2)
            case "Q":
                let c = point()
                current = point(); p.addQuadCurve(to: current, control: c)
            case "Z":
                p.closeSubpath(); current = start
                command = "?"  // Nothing follows a Z but a command.
            default:
                assertionFailure("Unsupported path command \(command)")
                return p
            }
        }
        return p
    }
}
