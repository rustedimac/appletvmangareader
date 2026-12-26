import SwiftUI
import Combine
import CoreImage
import MangaCore

/// The series page's backdrop: the cover, zoomed in and blurred past
/// recognition, behind the top of the page under a tint of the page
/// color, fading out before the chapter list (John, 2026-12-04). It
/// scrolls away with the page. Nothing with Reduce Transparency on, or
/// for a series with no cover.
///
/// The art is drawn faint (23 % in Dark, 28 % in Light), which is the page
/// color at 77 % or 72 % over it, so the title and the lines under it stay
/// readable on a bright or busy cover (John's values, 2026-12-05, checked
/// on 24 covers; Apple TV Dark needs at least 77 %), and it blends into
/// whatever ground the platform draws.
///
/// The art drifts slowly along a small circle (`SeriesBackdropMotion`):
/// the blurred picture moves, the tint and fade stay put.
struct SeriesBackdrop: ViewModifier {
    let url: URL?
    let server: MangaServer?
    /// A full-screen page (the reader) is over this one, which stays drawn
    /// behind it: the drift pauses.
    var isCovered = false

    @State private var scrolled: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if Self.shows(url: url, reduceTransparency: reduceTransparency) {
            content
                .modifier(ScrollDistance(distance: $scrolled))
                .background(alignment: .top) {
                    SeriesBackdropArt(url: url, server: server, isCovered: isCovered)
                        // Pulling down past the top leaves it in place.
                        .offset(y: -max(0, scrolled))
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                }
        } else {
            content
        }
    }

    static func shows(url: URL?, reduceTransparency: Bool) -> Bool {
        url != nil && !reduceTransparency
    }
}

/// How far a vertical scroll view has moved from its resting place.
private struct ScrollDistance: ViewModifier {
    @Binding var distance: CGFloat

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self,
                                       // Two panes at a fold scroll by themselves: the art stays.
                                       of: { FoldLine.current?.isVertical == true ? 0 : ($0.contentOffset.y + $0.contentInsets.top).rounded() },
                                       action: { _, new in distance = new })
    }
}

enum SeriesBackdropMetrics {
    /// From the top of the screen (under the top bar).
    static let height: CGFloat = platformValue(tv: 1080, touch: 560)
    /// Where the fade to the page starts and ends, as parts of `height`.
    static let fadeStart: CGFloat = platformValue(tv: 0.5, touch: 0.55)
    static let fadeEnd: CGFloat = platformValue(tv: 0.8, touch: 1)
    /// How much of the page color covers the art.
    static let tintDark = 0.77
    static let tintLight = 0.72
    /// The meta lines over the backdrop: the label at 80 %, which is the
    /// secondary grey (60 %) pulled 50 % toward the label.
    static let metaOpacity = 0.80
    /// The cover is drawn small, blurred, then enlarged: a soft, zoomed-in
    /// wash for a fraction of the cost of blurring it full size.
    /// 10 pt at a sixth of the size: a 60 pt blur at full size.
    static let downscale: CGFloat = 6
    static let blur: CGFloat = 10
    static let zoom: CGFloat = 1.5
    /// The drift: a circle with a radius of 4 % of the page width, one turn
    /// in 40 s. The zoom leaves 25 % spare on each side, so no edge shows,
    /// and the text keeps 4.5:1 at every point of the circle on all 24 test
    /// covers (worst 4.51, Apple TV Light). Redrawn 30 times a second: at
    /// this speed a step is under half a pixel.
    static let driftRadius: CGFloat = 0.04
    static let driftPeriod: TimeInterval = 40
    static let driftFrameInterval: TimeInterval = 1.0 / 30

    static func drift(seconds: TimeInterval, width: CGFloat) -> CGSize {
        let angle = seconds / driftPeriod * 2 * .pi
        let radius = width * driftRadius
        return CGSize(width: radius * cos(angle), height: radius * sin(angle))
    }
}

/// Settings > Display > Moving Backdrop (John, 2026-12-13): the series
/// page's blurred backdrop drifts slowly. A setting of this device, like
/// Appearance, on by default. It stays still with Reduce Motion and pauses
/// in Low Power Mode and while the app isn't active.
enum SeriesBackdropMotion {
    static let storageKey = "mangareader.seriesBackdropMoves"
    static let standard = true

    /// UI tests keep the backdrop still (screenshots compare, and an endless
    /// redraw keeps the app from idling) unless they pass
    /// `-uiTestingBackdropMotion`.
    static var allowedInThisRun: Bool {
        !UITestingSeed.isUITesting || UITestingSeed.arguments.contains("-uiTestingBackdropMotion")
    }
}

private struct SeriesBackdropArt: View {
    let url: URL?
    let server: MangaServer?
    let isCovered: Bool
    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SeriesBackdropMotion.storageKey) private var moves = SeriesBackdropMotion.standard
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var clock = PausableClock()
    @State private var art: UIImage?
    /// The last few blurred covers, so a series opened again shows its
    /// backdrop in the first frame.
    private static let recent: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 8
        return cache
    }()

    /// Drifts at all (else it sits centred, as before).
    private var drifts: Bool { moves && !reduceMotion && SeriesBackdropMotion.allowedInThisRun }
    /// Drifting now; otherwise frozen where it is.
    private var running: Bool { drifts && !lowPower && !isCovered && scenePhase == .active }

    var body: some View {
        GeometryReader { geo in
            let small = CGSize(width: geo.size.width / SeriesBackdropMetrics.downscale,
                               height: geo.size.height / SeriesBackdropMetrics.downscale)
            let shown = art ?? url.flatMap { Self.recent.object(forKey: Self.key($0, small)) } ?? UIImage()
            TimelineView(.animation(minimumInterval: SeriesBackdropMetrics.driftFrameInterval, paused: !running)) { context in
                Image(uiImage: shown)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: small.width, height: small.height)
                    .clipped()
                    .scaleEffect(SeriesBackdropMetrics.downscale * SeriesBackdropMetrics.zoom)
                    // Moves a picture blurred once. A `.blur` here would be
                    // redone by the graphics chip on every frame.
                    .offset(drifts ? SeriesBackdropMetrics.drift(seconds: clock.seconds(at: context.date),
                                                                 width: geo.size.width) : .zero)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .task(id: ArtKey(url: url, size: small)) { await loadArt(size: small) }
            // The art at 23 % (Dark) or 28 % (Light) over the page is
            // the page color at 77 % or 72 % over the art, whatever the
            // page color is (Apple TV draws its own ground).
            .opacity(1 - (scheme == .dark ? SeriesBackdropMetrics.tintDark : SeriesBackdropMetrics.tintLight))
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: SeriesBackdropMetrics.fadeStart),
                                       .init(color: .clear, location: SeriesBackdropMetrics.fadeEnd)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .frame(height: SeriesBackdropMetrics.height)
        .allowsHitTesting(false)
        .onChange(of: running, initial: true) { clock.run(running) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private struct ArtKey: Hashable {
        let url: URL?
        let width, height: CGFloat

        init(url: URL?, size: CGSize) {
            self.url = url
            width = size.width
            height = size.height
        }
    }

    private static func key(_ url: URL, _ size: CGSize) -> NSString {
        "\(url.absoluteString)|\(Int(size.width))x\(Int(size.height))" as NSString
    }

    private func loadArt(size: CGSize) async {
        guard let url, let server, size.width > 0, size.height > 0 else { return }
        // As in `RemoteImage`: the art shown is stretched while a window is resized.
        if art != nil, (try? await Task.sleep(for: RemoteImage.settling)) == nil { return }
        let target = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        guard let cover = try? await pipeline.load(url, server: server, targetSize: target, scaling: .fill),
              let blurred = await Self.blurred(cover.cgImage, filling: size), !Task.isCancelled else { return }
        Self.recent.setObject(blurred, forKey: Self.key(url, size))
        art = blurred
    }

    /// `cover` blurred as `.blur(radius:opaque:)` does when it fills `size`,
    /// off the main thread.
    private nonisolated static func blurred(_ cover: CGImage, filling size: CGSize) async -> UIImage? {
        let pixelsPerPoint = min(CGFloat(cover.width) / size.width, CGFloat(cover.height) / size.height)
        let source = CIImage(cgImage: cover)
        let output = source.clampedToExtent()
            .applyingGaussianBlur(sigma: SeriesBackdropMetrics.blur * pixelsPerPoint)
            .cropped(to: source.extent)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.15])
        // No working color space: blurs the sRGB values, as Core Animation does.
        let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
        return context.createCGImage(output, from: source.extent, format: .BGRA8,
                                     colorSpace: CGColorSpace(name: CGColorSpace.sRGB)).map { UIImage(cgImage: $0) }
    }
}
