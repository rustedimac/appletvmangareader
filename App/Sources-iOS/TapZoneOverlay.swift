import SwiftUI
import MangaCore

/// The tap zones drawn over the page for a moment (as Mihon and Suwayomi
/// do): red where a tap goes back, green where it goes forward, gray where
/// it shows or hides the controls, each area labeled. It draws MangaCore's
/// `TapZoneGrid`, the same grid the reader hit-tests taps with, so it
/// already follows the reading direction and Invert Tap Zones. A tap
/// on the page while it shows only puts it away (the reader's catcher
/// under the bars; John, 2026-11-30): no page turn, no bars.
struct TapZoneOverlay: View {
    let grid: TapZoneGrid

    var body: some View {
        GeometryReader { geo in
            ForEach(Array(grid.areas.enumerated()), id: \.offset) { index, area in
                let frame = CGRect(x: area.x * geo.size.width, y: area.y * geo.size.height,
                                   width: area.width * geo.size.width, height: area.height * geo.size.height)
                ZStack {
                    // An even dark layer first, so a zone looks the same
                    // over a white page and over the black margins around
                    // it (a see-through fill alone splits a band in two).
                    Rectangle().fill(.black.opacity(0.5))
                    Rectangle().fill(Self.fill(area.action))
                    // Thin edges, so two areas with the same action (the
                    // L-shape's top band and left square) read as two.
                    Rectangle().strokeBorder(.white.opacity(0.7), lineWidth: 1)
                    Text(area.action.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, Space.xxs)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(Space.xs)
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
        case .previous: return Color.red.opacity(0.6)
        case .next: return Color.green.opacity(0.6)
        case .menu: return Color.gray.opacity(0.6)
        }
    }
}

/// Shows the overlay the first time a reader opens on this device and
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
                    // Drawn over everything but takes no touches: the
                    // reader's catcher under the bars (`tapZonesShowing`)
                    // takes a tap on the page and puts the zones away, so a
                    // bar button still works. Left alone, they go after
                    // `duration`.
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
        TapZoneGrid(zones: s.tapZones, mode: s.mode, direction: s.direction, invert: s.tapZoneInvert)
    }

    /// What the zones depend on.
    static func key(_ s: ReaderSettings) -> TapZoneGrid { grid(s) }
}

extension View {
    func tapZoneOverlay(session: ReaderSession?) -> some View {
        modifier(TapZoneOverlayModifier(session: session))
    }
}

/// Remembers that the first-open overlay was shown.
struct TapZoneOverlayTracker {
    let defaults: UserDefaults
    private static let key = "reader.tapZones.firstOpenShown"

    func takeFirstOpen() -> Bool {
        guard !defaults.bool(forKey: Self.key) else { return false }
        defaults.set(true, forKey: Self.key)
        return true
    }

    /// UI tests don't see it (it would cover the first page's check)
    /// unless they pass `-tapZoneOverlay`, which starts from a clean slate.
    @MainActor static let app: TapZoneOverlayTracker? = {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uiTesting") else { return TapZoneOverlayTracker(defaults: .standard) }
        guard args.contains("-tapZoneOverlay"),
              let defaults = UserDefaults(suiteName: "uiTesting.tapZoneOverlay") else { return nil }
        defaults.removePersistentDomain(forName: "uiTesting.tapZoneOverlay")
        return TapZoneOverlayTracker(defaults: defaults)
    }()
}
