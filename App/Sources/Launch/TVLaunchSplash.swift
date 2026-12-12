#if os(tvOS)
import SwiftUI

/// Apple TV's launch splash (Look rollout step 6; John 2026-12-07).
///
/// Every cold launch, in this order:
/// 1. The launch screen (`TVLaunchFrame`: the logo in the iOS icon's pose
///    on the logo's ground) hands over to this splash's first frame, the
///    same picture, which stays while Home loads.
/// 2. Once Home is ready (every server loaded, or past its timeout; or
///    "Who's reading?" or the welcome is what comes next), the full motion
///    plays (`LaunchSplashMark`), ending on the 6.41 square bracket lockup
///    of the Apple TV icon. It can't be skipped. Reduce Motion shows the
///    last frame instead.
/// 3. The splash fades to Home. A server that didn't answer in time is
///    named in a short notice at the bottom.
///
/// No sound, no haptic. Coming back from the background never replays it.
/// After a profile is picked, the last frame covers Home until it loads,
/// without the motion.
struct TVLaunchSplashOverlay: View {
    /// Home is still loading for the main tabs (RootView's splash rules:
    /// `LaunchSplashPolicy`, the per-server timeout and the time limit).
    let waiting: Bool
    /// The servers Home couldn't reach, read when the splash leaves.
    let unreachableServers: () -> [String]

    @State private var stage: Stage = LaunchSplashPolicy.isEnabled ? .holding : .done
    @State private var notice: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Stage: Equatable {
        /// The launch screen's picture, until Home is ready.
        case holding
        /// The motion, from this moment.
        case playing(Date)
        /// Cold launch over.
        case done
    }

    /// The last frame stays this long before the splash fades.
    static let settle: Duration = .milliseconds(350)
    /// How long the notice about unreachable servers stays.
    static let noticeTime: Duration = .seconds(6)

    private var visible: Bool { stage != .done || waiting }

    var body: some View {
        ZStack {
            if visible {
                TVLaunchSplash(stage: stage)
                    .transition(.opacity)
            }
            if let notice {
                TVServerNotice(text: notice)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: visible)
        .animation(.easeOut(duration: 0.3), value: notice)
        .onChange(of: waiting, initial: true) { _, isWaiting in
            if !isWaiting, stage == .holding { play() }
        }
    }

    private func play() {
        let start = reduceMotion ? LaunchSplashMotion.finishedStart : Date()
        stage = .playing(start)
        Task { @MainActor in
            let left = max(0, LaunchSplashMotion.duration / 1000 - Date().timeIntervalSince(start))
            try? await Task.sleep(for: .milliseconds(Int(left * 1000)) + Self.settle)
            stage = .done
            await showNotice()
        }
    }

    private func showNotice() async {
        let names = unreachableServers()
        guard !names.isEmpty else { return }
        let text = Self.noticeText(names)
        notice = text
        AccessibilityNotification.Announcement(text).post()
        try? await Task.sleep(for: Self.noticeTime)
        notice = nil
    }

    /// "Can't connect to Demo Kavita", "… to Komga and Kavita at Home".
    static func noticeText(_ names: [String]) -> String {
        let list = ListFormatter.localizedString(byJoining: names)
        return String(localized: "Can't connect to \(list)")
    }
}

/// The splash's picture: the launch screen's own image while holding, then
/// the logo's ground with the moving mark, as large as the screen is tall
/// (the motion file's min(width, height) × K, K = 1), centred.
private struct TVLaunchSplash: View {
    let stage: TVLaunchSplashOverlay.Stage

    var body: some View {
        ZStack {
            if stage == .holding {
                // Pixel for pixel what the launch screen showed.
                Image("TVLaunchFrame")
                    .resizable()
            } else {
                Image("TVSplashBackground")
                    .resizable()
                GeometryReader { geometry in
                    let side = min(geometry.size.width, geometry.size.height)
                    LaunchSplashMarkPlayer(startedAt: startedAt, ending: .squareBrackets)
                        .frame(width: side, height: side)
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }
            }
        }
        .ignoresSafeArea()
        // The logo's own ground in both appearances, like the app icon.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ato Reader")
        .accessibilityIdentifier("launchSplash")
    }

    /// After the cold launch, the last frame.
    private var startedAt: Date? {
        if case .playing(let start) = stage { return start }
        return LaunchSplashMotion.finishedStart
    }
}

/// "Can't connect to Demo Kavita" at the bottom of Home after the splash.
/// Information only: never focusable, and the Library tab's "!" stays.
private struct TVServerNotice: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            // Red like the server's "Can't connect" (`ServerIssue.tint`):
            // warnings are red, orange is reading progress only.
            Image(panelName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
        .font(TextStyle.detail)
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, Space.l)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("launchSplash.serverNotice")
    }
}
#endif
