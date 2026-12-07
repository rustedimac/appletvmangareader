import SwiftUI

/// The iPhone and iPad launch splash (John 2026-12-07; motion from
/// design/maru/app-splash-motion-devices.html, drawn by `LaunchSplashMark`).
///
/// In the order Netflix uses: the launch screen's picture (the icon pose,
/// `LaunchScreen.storyboard`) stays still while Home loads, then the whole
/// motion plays once and the app comes in. It plays on every cold launch,
/// can't be skipped, has no haptic, and never plays again on a return from
/// the background (RootView keeps it only until it has finished once). A
/// server that is still loading when its timeout runs out
/// (`HomeLoader.serverTimeout`) doesn't stop it: it plays, the app comes in,
/// and `SlowServersNotice` names that server.
///
/// With Reduce Motion it shows the last frame instead of the motion.
struct LaunchMotionSplash: View {
    enum Mode {
        /// From launch: holds the first frame, plays when `ready`.
        case launch
        /// After a profile is picked: the finished lockup, still, while
        /// that profile's Home loads.
        case mask
    }

    var mode: Mode = .launch
    /// Nothing more to wait for: Home has loaded or given up, or a screen
    /// that loads nothing (the profile picker, the welcome) is showing.
    var ready = false
    /// The motion has played and held its last frame.
    var onFinished: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// When the motion started; nil while the first frame holds.
    @State private var start: Date?
    @State private var stillAtEnd = false
    @State private var started = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LaunchBackdrop()
                TimelineView(.animation(paused: start == nil)) { context in
                    LaunchSplashMark(elapsed: elapsed(at: context.date))
                        .frame(width: LaunchSplashLayout.markSide(in: proxy.size),
                               height: LaunchSplashLayout.markSide(in: proxy.size))
                }
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
        .ignoresSafeArea()
        // One element for VoiceOver, named the way the app's name is spoken.
        .accessibilityElement(children: .ignore)
        // "ato。Reader", spoken form (the app-name rule; AppName once #384 lands).
        .accessibilityLabel("Ato Reader")
        .accessibilityValue(phase)
        .accessibilityIdentifier("launchSplash")
        .onChange(of: ready, initial: true) { _, ready in
            // Once started it always finishes, even if Home starts loading
            // again underneath.
            guard ready, mode == .launch, !started else { return }
            started = true
            Task { await play() }
        }
    }

    private var reduceMotion: Bool {
        systemReduceMotion || LaunchSplashLayout.forcesReduceMotion
    }

    /// For UI tests: "waiting", "playing" or "final".
    private var phase: String {
        if mode == .mask || stillAtEnd { return "final" }
        return start == nil ? "waiting" : "playing"
    }

    /// Milliseconds into the motion for this frame.
    private func elapsed(at date: Date) -> Double {
        if mode == .mask || stillAtEnd { return LaunchSplashMotion.duration }
        guard let start else { return 0 }
        return min(date.timeIntervalSince(start) * 1000, LaunchSplashMotion.duration)
    }

    private func play() async {
        if reduceMotion {
            withAnimation(.easeOut(duration: LaunchSplashLayout.reduceMotionFade)) { stillAtEnd = true }
            try? await Task.sleep(for: LaunchSplashLayout.reduceMotionHold)
        } else {
            start = Date()
            try? await Task.sleep(for: .milliseconds(Int(LaunchSplashMotion.duration.rounded(.up))))
            stillAtEnd = true
            start = nil
            try? await Task.sleep(for: LaunchSplashLayout.endHold)
        }
        onFinished()
    }
}

/// The splash's ground: the icon's backdrop, stretched to the screen like
/// the launch screen's (`LaunchBackdrop`, scale to fill), so the two match.
/// Dark in Light mode too: the icon has no light version, and the launch
/// screen can't follow the app's own Appearance setting.
struct LaunchBackdrop: View {
    var body: some View {
        Image("LaunchBackdrop")
            .resizable()
            .interpolation(.high)
            .accessibilityHidden(true)
    }
}

enum LaunchSplashLayout {
    /// The mark's share of the screen's shorter side (the file's K).
    static let markScale: CGFloat = 1
    /// After the motion, the finished lockup stays this long before the
    /// app fades in (RootView's 0.3 s fade).
    static let endHold: Duration = .milliseconds(250)
    /// Reduce Motion: the last frame fades in over the first, and stays.
    static let reduceMotionFade: Double = 0.2
    static let reduceMotionHold: Duration = .milliseconds(700)

    /// The square the 1024-unit mark is drawn in: min(width, height) x K,
    /// centred on the screen (not the safe area), like the launch screen.
    static func markSide(in size: CGSize) -> CGFloat {
        min(size.width, size.height) * markScale
    }

    /// `-splashReduceMotion` (UI tests): the Reduce Motion path without
    /// changing the simulator's setting.
    static var forcesReduceMotion: Bool {
        ProcessInfo.processInfo.arguments.contains("-splashReduceMotion")
    }
}
