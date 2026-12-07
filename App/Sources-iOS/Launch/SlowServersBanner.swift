import SwiftUI
import MangaCore

/// Comes in with the app after the launch splash when a server didn't
/// answer before Home stopped waiting (`SlowServersNotice`): one short
/// line above the tab bar naming the servers, gone by itself after a few seconds.
/// A tap opens Library, where each server's row says what's wrong.
struct SlowServersBanner: View {
    let names: [String]
    let openLibrary: () -> Void
    let dismiss: () -> Void

    /// How long it stays.
    static let duration: Duration = .seconds(6)

    var body: some View {
        if let title = SlowServersNotice.title(for: names) {
            Button(action: openLibrary) {
                // One short line, so it covers as little of the screen
                // under it as it can while it's up.
                HStack(spacing: Space.s) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(TextStyle.detail.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.forward")
                        .font(TextStyle.fineDetail.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, Space.s)
                .padding(.horizontal, Space.l) // margin-ok: inside the capsule
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("\(SlowServersNotice.detail) Opens Library.")
            .accessibilityIdentifier("slowServersBanner")
            .padding(.horizontal, Space.l) // margin-ok: keeps the floating note off the screen edges
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task {
                UIAccessibility.post(notification: .announcement, argument: "\(title). \(SlowServersNotice.detail)")
                try? await Task.sleep(for: Self.duration)
                if !Task.isCancelled { dismiss() }
            }
        }
    }
}

/// The servers the note names, set by RootView when the launch splash
/// ends and cleared when the note goes.
@MainActor @Observable
final class SlowServersNote {
    static let shared = SlowServersNote()
    var names: [String] = []
}
