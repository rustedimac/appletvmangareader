import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@main
struct AtoWidgets: WidgetBundle {
    var body: some Widget {
        ReadingTodayWidget()
        #if !targetEnvironment(macCatalyst)
        ReadAloudLiveActivity()
        #endif
    }
}

#if !targetEnvironment(macCatalyst)
/// Read Aloud on the Lock Screen and in the Dynamic Island
/// (docs/READ_ALOUD.md, "Live Activity"). The logo's ring (the 。 of
/// "ato。") is the progress through the chapter: its orange gradient fills
/// clockwise from the top over a faint full ring.
struct ReadAloudLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReadAloudActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Brand.midnight)
                .activitySystemActionForegroundColor(Brand.ivory)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RingWithPercent(progress: context.state.progress, size: 52)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Titles(context: context)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let data = context.state.cover, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 36, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(.trailing, 4)
                            .accessibilityHidden(true)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Transport(isPlaying: context.state.isPlaying, size: 44)
                        .padding(.top, 4)
                }
            } compactLeading: {
                AtoRing(progress: context.state.progress)
                    .frame(width: 22, height: 22)
                    .accessibilityLabel("Read Aloud, \(percent(context.state.progress)) percent")
            } compactTrailing: {
                Image(context.state.isPlaying ? "panel.speaker-fill" : "panel.pause")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Brand.ringMiddle)
                    .contentTransition(.identity)
                    .accessibilityLabel(context.state.isPlaying ? "Reading" : "Paused")
            } minimal: {
                AtoRing(progress: context.state.progress)
                    .frame(width: 22, height: 22)
                    .accessibilityLabel("Read Aloud, \(percent(context.state.progress)) percent")
            }
            .keylineTint(Brand.ringMiddle)
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<ReadAloudActivityAttributes>

    var body: some View {
        HStack(spacing: 14) {
            RingWithPercent(progress: context.state.progress, size: 52)
            Titles(context: context)
            Spacer(minLength: 0)
            Transport(isPlaying: context.state.isPlaying, size: 32)
        }
        .padding(16)
        .foregroundStyle(Brand.ivory)
    }
}

private struct Titles: View {
    let context: ActivityViewContext<ReadAloudActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let series = context.state.series {
                Text(series)
                    .font(Brand.font("Pretendard-SemiBold", 15, relativeTo: .subheadline))
                    .lineLimit(1)
            }
            Text(context.state.title)
                .font(Brand.font("Pretendard-Regular", 13, relativeTo: .footnote))
                .opacity(0.75)
                .lineLimit(1)
        }
        .foregroundStyle(Brand.ivory)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Back (re-read the sentence, twice for the one before), play or pause,
/// forward (the next sentence), as on On Deck.
private struct Transport: View {
    let isPlaying: Bool
    let size: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            button(ReadAloudBackIntent(), glyph: "panel.skip-back", label: "Back")
            // A toggle, not a button: iOS flips it at the tap, before the
            // app answers.
            Toggle(isOn: isPlaying, intent: ReadAloudPlayPauseIntent()) { Text("Read Aloud") }
                .toggleStyle(PlayPauseStyle(size: size))
            button(ReadAloudForwardIntent(), glyph: "panel.skip-forward", label: "Forward")
        }
    }

    private func button(_ intent: some LiveActivityIntent, glyph: String, label: String) -> some View {
        Button(intent: intent) {
            Image(glyph)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Brand.ivory)
        .accessibilityLabel(label)
    }
}

/// Pause while reading, else Play, swapped with no fade.
private struct PlayPauseStyle: ToggleStyle {
    let size: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Image(configuration.isOn ? "panel.pause" : "panel.play")
            .font(.system(size: 22, weight: .semibold))
            .frame(width: size, height: size)
            .contentShape(Circle())
            .contentTransition(.identity)
            .foregroundStyle(Brand.ivory)
            .accessibilityLabel(configuration.isOn ? "Pause" : "Play")
    }
}

private struct RingWithPercent: View {
    let progress: Double
    let size: CGFloat

    var body: some View {
        ZStack {
            AtoRing(progress: progress)
            Text(verbatim: "\(percent(progress))%")
                .font(Brand.font("Pretendard-SemiBold", size * 0.24, relativeTo: .caption2).monospacedDigit())
                .foregroundStyle(Brand.ivory)
                .minimumScaleFactor(0.6)
                .padding(size * 0.2)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(percent(progress)) percent of the chapter read aloud")
    }
}

#endif

/// The 。 ring from the logo (radius 29, stroke 14 in its native units, so
/// the stroke is 14/72 of the outside width), with its gradient top to bottom.
struct AtoRing: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let line = side * 14 / 72
            ZStack {
                Circle()
                    .inset(by: line / 2)
                    .stroke(Brand.ivory.opacity(0.18), lineWidth: line)
                // The round line end would leave a dot on an empty ring.
                if progress > 0 {
                    Circle()
                        .inset(by: line / 2)
                        .trim(from: 0, to: min(1, max(0.001, progress)))
                        .rotation(.degrees(-90))
                        .stroke(Brand.ring, style: StrokeStyle(lineWidth: line, lineCap: .round))
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private func percent(_ progress: Double) -> Int { Int((min(1, max(0, progress)) * 100).rounded()) }

/// The logo's colours on dark grounds (design/logo BRAND_GUIDE: ring-gradient,
/// logo-ivory, logo-midnight), and the app's typeface, Pretendard.
enum Brand {
    static let ivory = Color(red: 0xFF / 255, green: 0xF1 / 255, blue: 0xE1 / 255)
    static let midnight = Color(red: 0x19 / 255, green: 0x10 / 255, blue: 0x23 / 255)
    static let ringMiddle = Color(red: 0xFF / 255, green: 0x94 / 255, blue: 0x2A / 255)
    static let ring = LinearGradient(stops: [
        .init(color: Color(red: 0xFF / 255, green: 0xC9 / 255, blue: 0x79 / 255), location: 0),
        .init(color: Color(red: 0xFF / 255, green: 0xB4 / 255, blue: 0x5E / 255), location: 0.38),
        .init(color: ringMiddle, location: 0.70),
        .init(color: Color(red: 0xFC / 255, green: 0x79 / 255, blue: 0x09 / 255), location: 1),
    ], startPoint: .top, endPoint: .bottom)

    static func font(_ name: String, _ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom(name, size: size, relativeTo: style)
    }
}
