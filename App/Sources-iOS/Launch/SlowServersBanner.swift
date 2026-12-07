import SwiftUI
import MangaCore

/// Comes in with the app after the launch splash when a server didn't
/// answer before Home stopped waiting (`SlowServersNotice`): names the
/// servers, says where to look, and goes away by itself. A tap opens
/// Library, where each server's row says what's wrong.
struct SlowServersBanner: View {
    let names: [String]
    let openLibrary: () -> Void
    let dismiss: () -> Void

    /// How long it stays.
    static let duration: Duration = .seconds(6)

    var body: some View {
        if let title = SlowServersNotice.title(for: names) {
            Button(action: openLibrary) {
                HStack(spacing: Space.m) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(SlowServersNotice.detail)
                            .font(TextStyle.fineDetail)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                }
                .padding(.vertical, Space.m)
                .padding(.horizontal, Space.l) // margin-ok: inside the capsule
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens Library")
            .accessibilityIdentifier("slowServersBanner")
            .padding(.top, Space.s)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task {
                UIAccessibility.post(notification: .announcement, argument: "\(title). \(SlowServersNotice.detail)")
                try? await Task.sleep(for: Self.duration)
                if !Task.isCancelled { dismiss() }
            }
        }
    }
}
