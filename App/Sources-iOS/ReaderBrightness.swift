import SwiftUI
import UIKit
import MangaCore

// Screen brightness in the paged reader (docs/IOS.md §3). iPhone and iPad
// have no Brightness row in the reader options (John, 2026-11-29): sliding
// a finger up or down on the page raises or lowers the screen's own
// brightness, as e-book apps do. The rules (which drags count, how far a
// slide goes) are MangaCore's `ReaderTouch`; this file sets the screen and
// draws the indicator.

/// The screen's brightness while a reader is open.
///
/// The level set by sliding belongs to the reader: closing the reader (or
/// leaving the app) puts back the level the screen had before the first
/// slide, and coming back to the reader from the Home Screen applies the
/// reader's level again. If the brightness was changed some other way
/// meanwhile (Control Center, auto-brightness), that newer level is left
/// alone.
@MainActor
@Observable
final class ReaderScreenBrightness {
    static let shared = ReaderScreenBrightness()

    /// The level the indicator shows (0...1); nil while it's hidden.
    private(set) var indicator: Double?

    /// The screen's level before the reader first changed it.
    @ObservationIgnored private var before: Double?
    /// The level the reader last set.
    @ObservationIgnored private var ours: Double?
    /// The level, and the finger's travel, when the current slide began.
    @ObservationIgnored private var slideStart: (level: Double, dy: Double)?
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private let screen: Screen

    /// Reads and sets a screen's brightness.
    struct Screen {
        var get: @MainActor () -> Double
        var set: @MainActor (Double) -> Void

        /// The device's screen. The simulator has no backlight (it always
        /// reports 0.5 and ignores changes), so there a stored value stands
        /// in and UI tests can still follow the level.
        static var device: Screen {
            #if targetEnvironment(simulator)
            let stored = Stored()
            return Screen(get: { stored.level }, set: { stored.level = $0 })
            #else
            return Screen(get: { Double(current?.brightness ?? 0.5) },
                          set: { current?.brightness = CGFloat($0) })
            #endif
        }

        /// Main actor only (through `get` and `set`).
        private final class Stored: @unchecked Sendable {
            var level = 0.5
        }

        /// The screen the app's window is on.
        @MainActor private static var current: UIScreen? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.screen
        }
    }

    /// The reader set the level and nothing else has changed it since.
    private static let sameLevel = 0.02
    /// The indicator stays this long after the last movement...
    private static let lingerMoving: Duration = .milliseconds(1500)
    /// ...and this long once the finger lifts. UI tests pass
    /// `-readerBrightnessSeconds N` so a slow simulator can still read it.
    private static let lingerLifted: Duration = {
        let seconds = UserDefaults.standard.double(forKey: "readerBrightnessSeconds")
        return seconds > 0 ? .milliseconds(Int(seconds * 1000)) : .milliseconds(800)
    }()

    init(screen: Screen = .device) {
        self.screen = screen
    }

    /// A finger sliding on the page: `dy` is its travel since it touched
    /// (negative = up), `height` the reader's height.
    func slide(dy: Double, height: Double) {
        if slideStart == nil {
            let level = screen.get()
            slideStart = (level, dy)
            // Changed outside the reader since the last slide: that's the
            // level to go back to now.
            if before == nil || !isOurs(level) { before = level }
        }
        guard let start = slideStart else { return }
        let level = ReaderTouch.brightness(start: start.level, dy: dy - start.dy, height: height)
        screen.set(level)
        ours = level
        indicator = level
        hide(after: max(Self.lingerMoving, Self.lingerLifted))
    }

    func slideEnded() {
        slideStart = nil
        if indicator != nil { hide(after: Self.lingerLifted) }
    }

    /// The reader closed: back to the level from before, and forget ours.
    func readerClosed() {
        restore()
        before = nil
        ours = nil
    }

    /// The app went to the background with the reader open.
    func appLeft() {
        restore()
    }

    /// The app came back with the reader still open.
    func appReturned() {
        guard let ours, before != nil else { return }
        before = screen.get()
        screen.set(ours)
    }

    private func restore() {
        slideStart = nil
        hiding?.cancel()
        indicator = nil
        guard let before else { return }
        if isOurs(screen.get()) {
            screen.set(before)
        } else {
            // Someone set a newer level; keep it and stop tracking.
            self.before = nil
            ours = nil
        }
    }

    private func isOurs(_ level: Double) -> Bool {
        guard let ours else { return false }
        return abs(level - ours) <= Self.sameLevel
    }

    private func hide(after delay: Duration) {
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.indicator = nil
        }
    }
}

/// The brightness level for a moment while a finger slides: a sun, a bar
/// and the percentage on a dark pill in the middle of the screen. Only a
/// picture: it takes no touches and fades on its own.
struct ReaderBrightnessIndicator: View {
    private let brightness = ReaderScreenBrightness.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let track = CGSize(width: 120, height: 4)

    var body: some View {
        ZStack {
            if let level = brightness.indicator {
                HStack(spacing: Space.m) {
                    Image(panelName: "sun.max.fill")
                        .font(AppFont.ui(.body, weight: .semibold))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.3))
                        Capsule().fill(.white)
                            .frame(width: max(Self.track.height, Self.track.width * level))
                    }
                    .frame(width: Self.track.width, height: Self.track.height)
                    // As wide as "100%", so the pill doesn't change size.
                    ZStack(alignment: .trailing) {
                        Text(verbatim: "100%").hidden()
                        Text(verbatim: ReaderTouch.brightnessLabel(level))
                    }
                    .font(AppFont.numbers(.footnote, weight: .semibold))
                    .lineLimit(1) // full-text: fixed label
                    .fixedSize()
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.horizontal, Space.l)
                .frame(minHeight: Size.minTarget)
                // Darker than the default plate: the bar and number must
                // read over black line art as well as over white paper.
                .infoPlate(in: Capsule(), opacity: 0.75)
                .transition(.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Brightness")
                .accessibilityValue(ReaderTouch.brightnessLabel(level))
                .accessibilityIdentifier("reader.brightness")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: brightness.indicator == nil)
        .allowsHitTesting(false)
    }
}
