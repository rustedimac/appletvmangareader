import SwiftUI
import MangaCore

/// The open 。 ring that marks the chapter you are in (Look update,
/// "You are here", 2026-12-07): an orange arc from 12 o'clock, clockwise,
/// filled to your page, over a faint full track. A status, not a button:
/// it never pulses, and the row around it is the control. The line keeps
/// the logo's 。 proportions at any size (14/72 of the width, the same
/// ratio as `CompletionRing`).
///
/// The goal ring on Stats is the same ring with its own line width; with
/// `closesWithDot`, a full ring gets a dot in the middle, the logo's 。
/// (visual elements sheet, John 2026-12-20).
struct ProgressRing: View {
    /// How far round, 0 to 1.
    var fraction: Double
    var diameter: CGFloat = 14
    var lineWidth: CGFloat?
    var closesWithDot = false
    var color: Color = AppColor.progressOnPage
    var track: Color = AppColor.progressTrack

    var body: some View {
        let line = lineWidth ?? diameter * CompletionMotion.lineWidth / CompletionMotion.diameter
        ZStack {
            Circle().inset(by: line / 2).stroke(track, lineWidth: line)
            Circle().inset(by: line / 2)
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            if closesWithDot, fraction >= 1 {
                Circle().fill(color).frame(width: (diameter - line) * 0.34)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}
