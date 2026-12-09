import SwiftUI
import MangaCore

/// On Deck (John 2026-12-05, after the Apple Music mini player): the reader,
/// closed before the end, shrunk to a glass capsule just above the tab bar
/// (iPhone) or on the floating menu's row (iPad). Cover, title, then the
/// author and where the reader stopped; nothing else. A tap opens the reader
/// there again; a sideways swipe puts it away. An EPUB adds Read Aloud's
/// controls when a Read Aloud player is set (`ReadAloudSlot`). See docs/ON_DECK.md.
struct OnDeckBar: View {
    let entry: OnDeckEntry
    /// The bar's height: `OnDeckMetrics.phoneHeight` or `.padHeight`.
    let height: CGFloat
    let onOpen: () -> Void
    let onDismiss: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    /// Swiped away: fully faded while it flies off. Never reset; the bar is
    /// removed after the swipe and a new one starts fresh.
    @State private var leaving = false
    @State private var width: CGFloat = 0
    /// This bar's id when it tells `OnDeckMorph` where it is.
    @State private var morphID = UUID()
    private var readAloud: ReadAloudSlot { .shared }
    private var morph: OnDeckMorph { .shared }

    var body: some View {
        HStack(spacing: OnDeckMetrics.gap) {
            details
            if let player = readAloud.player, entry.isEPUB, player.canReadAloud(entry) {
                OnDeckTransport(entry: entry, player: player,
                                skips: width == 0 || width >= OnDeckMetrics.skipsMinimumWidth)
            }
        }
        .padding(.leading, coverInset)
        .padding(.trailing, OnDeckMetrics.trailingInset)
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .contentShape(Capsule())
        .glassChrome(in: Capsule())
        .shadow(color: .black.opacity(Glass.isAvailable ? 0 : 0.15), radius: 8, y: 2)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Where a closing reader morphs to (before the swipe's offset).
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { morph.reportBar(morphID, frame: $0) }
        .onDisappear { morph.removeBar(morphID) }
        .offset(x: offset)
        .opacity(leaving ? 0 : 1 - min(abs(offset) / max(width, 1), 1) * 0.7)
        // Clear while a reader closes into it, then fades in.
        .opacity(morph.barOpacity)
        // Sideways only: a vertical drag is left to the page under it.
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onDeck")
    }

    /// The cover's corners sit as far in from the capsule's curved end as
    /// the cover does from its top and bottom (John, 2026-12-05: the cover
    /// was too close to the border).
    private var coverInset: CGFloat {
        // Where the capsule's curve is at the cover's corners, plus the same
        // margin the cover has above and below.
        let radius = height / 2
        let curve = radius - (radius * radius - coverHeight * coverHeight / 4).squareRoot()
        return curve + OnDeckMetrics.coverMargin
    }
    private var coverHeight: CGFloat { height - 2 * OnDeckMetrics.coverMargin }

    /// Cover, title and the author · place line: one button.
    private var details: some View {
        HStack(spacing: OnDeckMetrics.gap) {
            PosterImage(url: entry.coverURL, server: model.client(for: entry.series), title: "",
                        blurred: model.onDeckCoverIsBlurred(entry))
                .frame(width: coverHeight * OnDeckMetrics.coverAspect, height: coverHeight)
                .clipShape(RoundedRectangle(cornerRadius: OnDeckMetrics.coverRadius, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1) // full-text: long-press menu
                Text(detailLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: long-press menu
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if offset == 0, !leaving { onOpen() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("On Deck: \(entry.title)")
        .accessibilityValue(detailLine)
        .accessibilityHint("Opens the reader where you stopped.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .accessibilityAction(named: "Remove from On Deck") { onDismiss() }
        .accessibilityIdentifier("onDeck.open")
        .fullTextMenu(entry.title, detailLine)
    }

    /// "Author · Chapter 12", or the place alone.
    private var detailLine: String {
        [entry.author, entry.label].compactMap { $0 }.joined(separator: " · ")
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !leaving, abs(value.translation.width) > abs(value.translation.height) else { return }
                offset = value.translation.width
            }
            .onEnded { value in
                let distance = value.translation.width
                let flung = abs(value.predictedEndTranslation.width) > max(width, 1) * 0.6
                if offset != 0, abs(distance) > max(width, 1) * OnDeckMetrics.dismissShare || flung {
                    // Keeps going the way it was swiped and fades out on the
                    // way. The offset stays where it ends: setting it back
                    // to 0 here made the bar slide back to its place, under
                    // the parent's spring, while its removal faded it (John,
                    // 2026-12-09).
                    let away = (distance < 0 ? -1 : 1) * (max(width, 1) + 40)
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        offset = away
                        leaving = true
                    }
                    Task {
                        try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 200))
                        onDismiss()
                    }
                } else {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) { offset = 0 }
                }
            }
    }
}

/// Read Aloud's back, play or pause, and forward, for an EPUB on deck. Play
/// starts reading from where the reader stopped, also when nothing played
/// before.
private struct OnDeckTransport: View {
    let entry: OnDeckEntry
    let player: any ReadAloudPlaying
    /// Back and forward too; a narrow bar (iPad mini upright) keeps play
    /// alone so the title stays readable.
    let skips: Bool
    @State private var lastBack: Date?

    var body: some View {
        let playing = player.isPlaying(entry)
        HStack(spacing: 0) {
            if skips {
                button("Back", systemImage: "gobackward", id: "onDeck.readAloud.back") { back() }
            }
            button(playing ? "Pause" : "Read Aloud", systemImage: playing ? "pause.fill" : "play.fill",
                   id: "onDeck.readAloud.play", large: true) {
                if playing { player.pause() } else { player.play(entry) }
            }
            if skips {
                button("Forward", systemImage: "goforward", id: "onDeck.readAloud.forward") { player.nextSentence() }
            }
        }
    }

    /// Re-reads the sentence; another press within
    /// `ReadAloudBackRule.window` of this one goes to the one before.
    private func back() {
        let now = Date()
        switch ReadAloudBackRule.action(lastPress: lastBack, now: now) {
        case .restartSentence: player.restartSentence(entry)
        case .previousSentence: player.previousSentence(entry)
        }
        lastBack = now
    }

    private func button(_ title: String, systemImage: String, id: String, large: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(panelName: systemImage)
                .font(.system(size: large ? 20 : 17, weight: .semibold))
                .frame(width: OnDeckMetrics.transportButton, height: OnDeckMetrics.transportButton)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// What the On Deck bar's Read Aloud controls drive: whatever player is set
/// in `ReadAloudSlot.shared.player` (none in the app today, so EPUBs on deck
/// show no controls). Make the conforming type `@Observable` so the play
/// button follows it.
@MainActor
protocol ReadAloudPlaying: AnyObject {
    /// Whether this book can be read aloud (a voice for its language, a
    /// section to start from).
    func canReadAloud(_ entry: OnDeckEntry) -> Bool
    func isPlaying(_ entry: OnDeckEntry) -> Bool
    /// Starts (or resumes) reading the book from where its reader stopped.
    func play(_ entry: OnDeckEntry)
    func pause()
    /// Back picks one of the first two by `ReadAloudBackRule`.
    /// Each reads aloud from there on, starting playback if paused.
    func restartSentence(_ entry: OnDeckEntry)
    func previousSentence(_ entry: OnDeckEntry)
    func nextSentence()
}

/// Where Read Aloud plugs into On Deck. Nil while no player is set, so the
/// bar shows no controls.
@MainActor
@Observable
final class ReadAloudSlot {
    static let shared = ReadAloudSlot()
    var player: (any ReadAloudPlaying)?
}

enum OnDeckMetrics {
    /// iPhone: as tall as the iPad bar, so the cover keeps a readable size
    /// inside its 14 pt margins (36 pt tall).
    static let phoneHeight: CGFloat = 64
    /// iPad: as tall as the floating menu (`IPadTabMenuMetrics.searchSize`),
    /// so the two sit on one line.
    static var padHeight: CGFloat { IPadTabMenuMetrics.searchSize }
    /// Above and below the cover, inside the capsule.
    static let coverMargin: CGFloat = 14
    /// Manga covers are about 2:3.
    static let coverAspect: CGFloat = 0.7
    /// Cover art keeps its own small radius (John's radius rule, 2026-12-04).
    static let coverRadius: CGFloat = 6
    static let gap: CGFloat = 10
    static let trailingInset: CGFloat = 22
    static let transportButton: CGFloat = 40
    /// Narrower than this, an EPUB's bar shows play without back and forward.
    static let skipsMinimumWidth: CGFloat = 340
    /// A swipe past this share of the bar's width puts it away.
    static let dismissShare: CGFloat = 0.35
    /// iPhone: from the screen's sides, lined up with the tab bar's ends.
    static let phoneSideInset: CGFloat = 16
    /// iPhone in landscape: no wider than this, centered like the tab bar.
    static let phoneMaximumWidth: CGFloat = 560
    /// iPhone: from the bar to the tab bar under it.
    static let phoneGapAboveTabBar: CGFloat = 8
    /// iPad: the bar takes the room left of the menu, up to this; narrower
    /// windows (iPad mini upright) shrink it and the text truncates.
    static let padMaximumWidth: CGFloat = 400
}

/// UI tests and screenshots only (`-uiTesting -demoReadAloud`): a stand-in
/// Read Aloud that just flips between playing and paused, so the bar's
/// controls can be seen without a real player.
@MainActor
@Observable
final class DemoReadAloudPlayer: ReadAloudPlaying {
    private var playing: OnDeckEntry?

    static func installIfAsked() {
        guard UITestingSeed.isUITesting, UITestingSeed.arguments.contains("-demoReadAloud"),
              ReadAloudSlot.shared.player == nil else { return }
        ReadAloudSlot.shared.player = DemoReadAloudPlayer()
    }

    func canReadAloud(_ entry: OnDeckEntry) -> Bool { true }
    func isPlaying(_ entry: OnDeckEntry) -> Bool { playing?.series == entry.series }
    func play(_ entry: OnDeckEntry) { playing = entry }
    func pause() { playing = nil }
    func restartSentence(_ entry: OnDeckEntry) { playing = entry }
    func previousSentence(_ entry: OnDeckEntry) { playing = entry }
    func nextSentence() {}
}
