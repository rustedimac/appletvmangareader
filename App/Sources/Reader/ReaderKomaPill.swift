import SwiftUI
import MangaCore

/// "Panel by panel", for 4 seconds the first time a series' 4-koma page
/// zooms in by itself (`ReaderSession.noteKomaZoomed`; John, 2026-12-23).
/// iPhone and iPad: with a Turn off button, on glass as it holds a control.
/// Apple TV: the way to move and to turn it off, on a flat plate, since a
/// button there would take focus from the page.
struct ReaderKomaPill: View {
    let session: ReaderSession

    /// Turn off takes it away at once.
    private var isShown: Bool { session.isKomaPillShown && session.komaIsOn }

    var body: some View {
        ZStack {
            if isShown, session.edge == nil, !session.isMenuPresented {
                pill.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isShown)
    }

    #if os(tvOS)
    private var pill: some View {
        HStack(spacing: Space.s) {
            Text("Panel by panel")
            // Text arrows (U+FE0E), not emoji.
            Text("\u{25C0}\u{FE0E} \u{25B6}\u{FE0E} to move · Options to turn off").opacity(0.8)
        }
        .textStyle(.caption)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .infoPlate(in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Panel by panel. Left and right to move, Options to turn off")
        .accessibilityIdentifier("reader.komaPill")
        .padding(.bottom, ReaderPill.secondRowInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
    #else
    private var pill: some View {
        HStack(spacing: Space.m) {
            Text("Panel by panel")
                .accessibilityIdentifier("reader.komaPill")
            Button("Turn off") {
                session.updateSettings(session.settings.with(\.fourKoma, .off))
            }
            .buttonStyle(.plain)
            .fontWeight(.semibold)
            .frame(minHeight: Size.minTarget)
            .contentShape(Rectangle())
            .accessibilityIdentifier("reader.komaPill.off")
        }
        .font(AppFont.ui(.subheadline))
        .lineLimit(1) // full-text: fixed label
        .padding(.horizontal, Space.l)
        .glassChrome(in: Capsule())
        .glassGroup(spacing: 0)
        .padding(.bottom, Space.s)
    }
    #endif
}
