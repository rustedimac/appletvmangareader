import SwiftUI
import MangaCore

/// The tap zones drawn over the page for a moment (as Mihon and Suwayomi
/// do): red where a tap goes back, green where it goes forward, gray where
/// it shows or hides the controls, each area labeled. It draws MangaCore's
/// `TapZoneGrid`, the same grid the reader hit-tests taps with, so it
/// already follows the reading direction and Invert Tap Zones. A tap
/// on the page while it shows only puts it away (`ReaderView.handleTap`;
/// John, 2026-11-30): no page turn, no bars. Swipes work as ever.
struct TapZoneOverlay: View {
    let grid: TapZoneGrid

    var body: some View {
        GeometryReader { geo in
            let barTop = geo.size.height - ReaderBarMetrics.homeIndicatorClearance - Space.s - ReaderBarMetrics.height
            ForEach(Array(grid.areas.enumerated()), id: \.offset) { index, area in
                let frame = CGRect(x: area.x * geo.size.width, y: area.y * geo.size.height,
                                   width: area.width * geo.size.width, height: area.height * geo.size.height)
                ZStack {
                    // Light, see-through tints (John, 2026-12-21): the page
                    // stays readable under them.
                    Rectangle().fill(Self.fill(area.action))
                    // Faint edges, so two areas with the same action (the
                    // L-shape's top band and left square) read as two.
                    Rectangle().strokeBorder(.white.opacity(0.3), lineWidth: 1)
                    // Dark text in a light halo reads over a white page and
                    // over a black one.
                    Text(area.action.title)
                        .font(AppFont.ui(.headline))
                        .foregroundStyle(.black)
                        .shadow(color: .white, radius: 1)
                        .shadow(color: .white, radius: 2)
                        .lineLimit(1) // full-text: fixed label
                        .minimumScaleFactor(0.6)
                        .padding(Space.xs)
                        // A sideways iPhone's bottom row is mostly under the
                        // page bar: its label sits in the part above it.
                        .offset(y: frame.midY > barTop - Size.minTarget / 2 ? (barTop - frame.maxY) / 2 : 0)
                }
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(area.action.title)
                .accessibilityIdentifier("reader.tapZones.area.\(index)")
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.tapZones.overlay")
    }

    static func fill(_ action: TapZoneAction) -> Color {
        switch action {
        case .previous: return Color.red.opacity(0.3)
        case .next: return Color.green.opacity(0.3)
        case .menu: return Color.gray.opacity(0.4)
        }
    }
}

/// Shows the overlay the first time a reader opens after each launch and
/// whenever the zones change (layout, Invert, direction or mode).
struct TapZoneOverlayModifier: ViewModifier {
    let session: ReaderSession?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false
    @State private var generation = 0
    /// The zones changed while the options were open (the sheet covers
    /// much of the page), so show them again once it closes.
    @State private var pendingAfterMenu = false

    /// How long the zones stay up. UI tests that look for the overlay
    /// (`-tapZoneOverlay`) get longer: launching and finding the reader can
    /// take more than 2.5 s on a CI simulator.
    static let duration: Duration = ProcessInfo.processInfo.arguments.contains("-tapZoneOverlay")
        ? .seconds(8) : .seconds(2.5)

    func body(content: Content) -> some View {
        content
            .overlay {
                if visible, let session {
                    // Drawn under the bars and takes no touches: the page's
                    // own tap puts it away (`tapZonesShowing`), so a swipe
                    // or a bar button still works. Left alone, it goes
                    // after `duration`.
                    TapZoneOverlay(grid: Self.grid(session.settings))
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: visible)
            .onChange(of: visible) { _, now in session?.tapZonesShowing = now }
            .onChange(of: session?.tapZonesShowing ?? false) { _, showing in
                if !showing, visible { hide() }
            }
            .onChange(of: session.map { Self.key($0.settings) }, initial: true) { old, new in
                guard let new else { return }
                // The Mac, where no click turns: nothing to show.
                if Platform.isMac, session?.settings.activeTapZones == .disabled { return }
                if old == nil || old == new {
                    // The reader just loaded (or was already loaded when
                    // this appeared: the initial call).
                    if TapZoneOverlayTracker.app?.takeFirstOpen() == true { flash() }
                } else {
                    flash()
                    if session?.isMenuPresented == true { pendingAfterMenu = true }
                }
            }
            .onChange(of: session?.isMenuPresented ?? false) { _, open in
                if !open, pendingAfterMenu {
                    pendingAfterMenu = false
                    flash()
                }
            }
    }

    private func hide() {
        generation += 1
        visible = false
    }

    private func flash() {
        generation += 1
        let mine = generation
        visible = true
        Task { @MainActor in
            try? await Task.sleep(for: Self.duration)
            if generation == mine { visible = false }
        }
    }

    static func grid(_ s: ReaderSettings) -> TapZoneGrid {
        TapZoneGrid(zones: s.activeTapZones, mode: s.mode, direction: s.direction, invert: s.tapZoneInvert)
    }

    /// What the zones depend on.
    static func key(_ s: ReaderSettings) -> TapZoneGrid { grid(s) }
}

extension View {
    func tapZoneOverlay(session: ReaderSession?) -> some View {
        modifier(TapZoneOverlayModifier(session: session))
    }
}

/// Remembers that the first-open overlay was shown in this run of the app.
/// It shows the first time a reader opens after each launch (John,
/// 2026-12-04), not just once per device: a reminder of where taps go for
/// someone coming back to the app, gone at the first tap. Nothing is saved,
/// so a fresh launch shows it again.
@MainActor
final class TapZoneOverlayTracker {
    private var shown = false

    func takeFirstOpen() -> Bool {
        guard !shown else { return false }
        shown = true
        return true
    }

    /// UI tests don't see it (it would cover the first page's check)
    /// unless they pass `-tapZoneOverlay`.
    static let app: TapZoneOverlayTracker? = {
        let args = ProcessInfo.processInfo.arguments
        guard !args.contains("-uiTesting") || args.contains("-tapZoneOverlay") else { return nil }
        return TapZoneOverlayTracker()
    }()
}
