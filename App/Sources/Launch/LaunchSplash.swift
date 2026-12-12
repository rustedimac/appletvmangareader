import SwiftUI
import MangaCore

/// Covers the app while Home loads at launch and after picking a profile
/// (John 2026-12-01: "need some kind of splash screen to mask home screen
/// loads"), so Home appears whole instead of row by row.
///
/// It starts as the launch screen's plain color, so a quick load goes
/// straight from the launch screen to Home with nothing in between. Only a
/// load that takes a moment brings in the name and a spinner, and a long
/// one (a server that is slow or off; each gets `HomeLoader.serverTimeout`)
/// says what it's waiting for.
struct LaunchSplash: View {
    /// Shown from launch for loads longer than this.
    static let markDelay: Duration = .milliseconds(500)
    /// From launch until the caption shows.
    static let captionDelay: Duration = .seconds(3)

    @State private var showsMark = false
    @State private var showsCaption = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.launchBackground.ignoresSafeArea()
            VStack(spacing: LaunchSplashMetrics.markSpacing) {
                Image(systemName: "books.vertical.fill") // system-symbol: launch splash stays Apple's (keep_system)
                    .font(.system(size: LaunchSplashMetrics.symbol, weight: .regular))
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
                Text(AppName.written)
                    .font(LaunchSplashMetrics.titleFont)
                    .foregroundStyle(.primary)
                    .accessibilityLabel(AppName.spoken)
                ProgressView()
                    .tint(Color.primary)
                    .padding(.top, LaunchSplashMetrics.spinnerGap)
                // Always laid out, so the mark doesn't move when it shows.
                Text("Loading your servers…")
                    .font(LaunchSplashMetrics.captionFont)
                    .foregroundStyle(.secondary)
                    .opacity(showsCaption ? 1 : 0)
                    .accessibilityHidden(!showsCaption)
            }
            .opacity(showsMark ? 1 : 0)
        }
        // Light or dark with the app (Settings > Appearance), like the
        // launch screen: `LaunchBackground` has a value for each.
        // A container, so UI tests find both it and the name inside it.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("launchSplash")
        .task {
            try? await Task.sleep(for: Self.markDelay)
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.25)) { showsMark = true }
            try? await Task.sleep(for: Self.captionDelay - Self.markDelay)
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.25)) { showsCaption = true }
        }
    }
}

enum LaunchSplashMetrics {
    /// The mark's symbol: the size of the empty-screen symbols
    /// (`Size.heroSymbol` on tvOS), smaller on a hand-held screen.
    static let symbol: CGFloat = platformValue(tv: 96, touch: 56)
    static let markSpacing: CGFloat = platformValue(tv: 24, touch: 12)
    /// Extra room above the spinner, so it reads apart from the name.
    static let spinnerGap: CGFloat = platformValue(tv: 24, touch: 12)
    static let titleFont: Font = .title2.weight(.semibold)
    static let captionFont: Font = .callout
}

extension Color {
    /// The launch screen's color (`UILaunchScreen` › `UIColorName`).
    static let launchBackground = Color("LaunchBackground")
}

/// When the splash is up: from launch, and again after a profile is
/// picked, until Home has loaded for what's on screen.
enum LaunchSplashPolicy {
    /// UI tests drive the tabs from the first frame, so they only get the
    /// splash with `-splash` (LaunchSplashUITests).
    static var isEnabled: Bool {
        !UITestingSeed.isUITesting || ProcessInfo.processInfo.arguments.contains("-splash")
    }

    /// The longest the splash stays, whatever happens: preparation, every
    /// server's timeout, and a moment to put the rows up.
    static func limit(serverTimeout: Duration) -> Duration {
        AppModel.homePreparationLimit + serverTimeout + .milliseconds(1500)
    }
}
