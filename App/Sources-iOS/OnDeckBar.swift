import SwiftUI
import MangaCore

/// On Deck (John 2026-12-05, after the Apple Music mini player): the reader,
/// closed before the end, shrunk to a glass capsule just above the tab bar
/// (iPhone) or on the floating menu's row (iPad). Cover, title, then the
/// author and where the reader stopped; nothing else. A tap opens the reader
/// there again; a sideways swipe puts it away; holding it opens the shared series
/// menu (`seriesMenu`) with Go to Series and Mark Chapter as Read first. An EPUB adds
/// Read Aloud's controls when a Read Aloud player is set (`ReadAloudSlot`).
/// See docs/ON_DECK.md.
struct OnDeckBar: View {
    let entry: OnDeckEntry
    /// The bar's height: `OnDeckMetrics.phoneHeight` or `.padHeight`.
    let height: CGFloat
    let onOpen: () -> Void
    /// The hold menu's Go to Series.
    let onOpenSeries: () -> Void
    let onDismiss: () -> Void
    /// iPhone: false, the tab bar's accessory brings iOS's own glass.
    var hasGlass = true

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    /// Swiped away: fully faded while it flies off. Never reset; the bar is
    /// removed after the swipe and a new one starts fresh.
    @State private var leaving = false
    @State private var width: CGFloat = 0
    /// Add to List > New List…'s name prompt. Hosted by `IOSMainTabs`, not
    /// here: the prompt's keyboard hides the bar, which would take the
    /// prompt with it.
    @Binding var listPrompt: ListNamePrompt?
    /// A hold-menu action that failed (Mark Chapter as Read).
    @State private var failure: OnDeckFailure?
    /// Hold-menu actions waiting on the server: a spinner shows while any is.
    @State private var busy = 0
    private var readAloud: ReadAloudSlot { .shared }

    var body: some View {
        HStack(spacing: OnDeckMetrics.gap) {
            details
            if busy > 0 {
                ProgressView()
                    .accessibilityLabel("Working")
                    .accessibilityIdentifier("onDeck.busy")
            }
            if let player = readAloud.player, player.canReadAloud(entry) {
                OnDeckTransport(entry: entry, player: player,
                                skips: width == 0 || width >= OnDeckMetrics.skipsMinimumWidth)
            }
        }
        .padding(.leading, OnDeckMetrics.coverInset(barHeight: height))
        .padding(.trailing, OnDeckMetrics.trailingInset)
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .contentShape(Capsule())
        .modifier(OnDeckGlass(isOn: hasGlass))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .modifier(OnDeckSlide(offset: offset, opacity: leaving ? 0 : 1 - min(abs(offset) / max(width, 1), 1) * 0.7,
                              movesSystemGlass: !hasGlass))
        // The card between the reader and the bar is the bar meanwhile.
        .opacity(ReaderCard.status.isUp ? 0 : 1)
        // Sideways only: a vertical drag is left to the page under it.
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onDeck")
        .alert(failure?.title ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
               presenting: failure) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            Text(failure.message)
        }
    }

    private var coverHeight: CGFloat { OnDeckMetrics.coverHeight(barHeight: height) }

    /// Cover, title and the place · author line: one button.
    private var details: some View {
        HStack(spacing: OnDeckMetrics.gap) {
            PosterImage(url: entry.coverURL, server: model.client(for: entry.series), title: "",
                        blurred: model.onDeckCoverIsBlurred(entry))
                .frame(width: coverHeight * OnDeckMetrics.coverAspect, height: coverHeight)
                .clipShape(RoundedRectangle(cornerRadius: OnDeckMetrics.coverRadius, style: .continuous))
            OnDeckText(entry: entry)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
        .overlay { button }
    }

    /// Clear, over the cover and text: a hold lifts the view that has the menu,
    /// and the glass under them can't come along, so they floated out of the
    /// bar (John, 2026-12-23).
    private var button: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { if offset == 0, !leaving { onOpen() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("On Deck: \(entry.title)")
            .accessibilityValue(entry.detailLine)
            .accessibilityHint("Opens the reader where you stopped.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: "Remove from On Deck") { onDismiss() }
            .accessibilityIdentifier("onDeck.open")
            // No height: iOS draws a box with a shadow behind even a clear preview.
            .contentShape(.contextMenuPreview, TopRect(height: 0))
            .seriesMenu(model.onDeckSummary(entry), title: [entry.title, entry.detailLine], listPrompt: $listPrompt) {
                Button(action: onOpenSeries) {
                    Label("Go to Series", panelImage: "book")
                }
                .accessibilityIdentifier("onDeck.menu.openSeries")
                Button {
                    run("Couldn't mark as read") { try await model.markOnDeckRead(entry) }
                } label: {
                    Label("Mark Chapter as Read", panelImage: "checkmark.circle")
                }
                .accessibilityIdentifier("onDeck.menu.markRead")
            }
    }

    private func run(_ title: String, _ action: @escaping () async throws -> Void) {
        Task {
            busy += 1
            defer { busy -= 1 }
            do {
                try await action()
            } catch {
                failure = OnDeckFailure(title: (error as? OnDeckError)?.title ?? title, message: (error as? LocalizedError)?.errorDescription
                                        ?? error.localizedDescription)
            }
        }
    }

    private var swipe: some Gesture {
        // Global: on iPhone the bar's own space moves with the finger.
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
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

/// The bar's title and place, also on the card a reader becomes on its way
/// into the bar (`ReaderCard`).
struct OnDeckText: View {
    let entry: OnDeckEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.title)
                .font(AppFont.ui(.subheadline, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1) // full-text: long-press menu
            // Primary, not grey: grey is faint on glass over busy
            // pages (DESIGN_GUIDE, "Glass and transparency"); the
            // smaller, lighter type keeps it under the title.
            Text(entry.detailLine)
                .font(AppFont.ui(.footnote))
                .foregroundStyle(.primary)
                .lineLimit(1) // full-text: long-press menu
        }
    }
}

private extension OnDeckEntry {
    /// "Chapter 12 · Author": where the reader stopped comes first, so a
    /// narrow bar cuts the author, never the chapter (John, 2026-12-13).
    var detailLine: String {
        [label, author].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct OnDeckGlass: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.glassChrome(in: Capsule()) } else { content }
    }
}

/// Moves and fades the bar with a sideways swipe, its glass included.
private struct OnDeckSlide: ViewModifier {
    let offset: CGFloat
    let opacity: Double
    /// iPhone: the glass is the tab bar's accessory, around this view.
    let movesSystemGlass: Bool

    func body(content: Content) -> some View {
        if movesSystemGlass {
            content.background { SystemGlassSlide(offset: offset, opacity: opacity) }
        } else {
            content.offset(x: offset).opacity(opacity)
        }
    }
}

/// Slides the tab bar's accessory itself: SwiftUI moves only what is in it,
/// which left an empty glass capsule behind the text (John, 2026-12-24).
private struct SystemGlassSlide: UIViewRepresentable {
    let offset: CGFloat
    let opacity: Double

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard let pill = context.coordinator.pill ?? Self.pill(around: view) else { return }
        context.coordinator.pill = pill
        context.animate {
            pill.transform = CGAffineTransform(translationX: offset, y: 0)
            pill.alpha = opacity
        }
    }

    /// iOS keeps the capsule for the next bar.
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.pill?.transform = .identity
        coordinator.pill?.alpha = 1
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        weak var pill: UIView?
    }

    /// The outermost view the size of the bar: the glass and all in it.
    private static func pill(around view: UIView) -> UIView? {
        let size = view.bounds.size
        guard size.width > 0 else { return nil }
        return sequence(first: view, next: \.superview).filter {
            abs($0.bounds.width - size.width) < 8 && abs($0.bounds.height - size.height) < 8
        }.last
    }
}

private struct OnDeckFailure {
    let title: String
    let message: String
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
/// in `ReadAloudSlot.shared.player` (`BookReadAloud`, docs/READ_ALOUD.md).
/// Make the conforming type `@Observable` so the play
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
    /// iPhone: iOS's own; its glass is this tall whatever is inside it.
    static let phoneHeight: CGFloat = 48
    /// iPad: as tall as the floating menu (`IPadTabMenuMetrics.searchSize`),
    /// so the two sit on one line.
    static var padHeight: CGFloat { IPadTabMenuMetrics.searchSize }
    /// The cover inside the capsule: 14 pt from the top and the bottom of a
    /// 64 pt bar, and as much less as the iPhone's bar is lower.
    static func coverHeight(barHeight: CGFloat) -> CGFloat { barHeight * 36 / 64 }
    /// Manga covers are about 2:3.
    static let coverAspect: CGFloat = 0.7
    /// Cover art keeps its own small radius (John's radius rule, 2026-12-04).
    static let coverRadius: CGFloat = Radius.cover
    static let gap: CGFloat = 10
    /// From the capsule's leading end to the cover: where the capsule's
    /// curve is at the cover's corners, plus the same margin the cover has
    /// above and below.
    static func coverInset(barHeight: CGFloat) -> CGFloat {
        let radius = barHeight / 2
        let cover = coverHeight(barHeight: barHeight)
        let curve = radius - max(0, radius * radius - cover * cover / 4).squareRoot()
        return curve + (barHeight - cover) / 2
    }
    static let trailingInset: CGFloat = 22
    static let transportButton: CGFloat = 40
    /// Narrower than this, an EPUB's bar shows play without back and forward.
    static let skipsMinimumWidth: CGFloat = 340
    /// A swipe past this share of the bar's width puts it away.
    static let dismissShare: CGFloat = 0.35
    /// iPhone: from the bar to the tab bar under it, and to the folded tabs
    /// beside it (iOS's own).
    static let phoneGapAboveTabBar: CGFloat = 8
    static var phoneGapBesideTabs: CGFloat { if #available(iOS 27, *) { 14 } else { 8 } }
    /// iPhone in landscape: iOS makes the tabs this wide while the bar shows.
    static let phoneMaximumWidth: CGFloat = 640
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

    func canReadAloud(_ entry: OnDeckEntry) -> Bool { entry.isEPUB }
    func isPlaying(_ entry: OnDeckEntry) -> Bool { playing?.series == entry.series }
    func play(_ entry: OnDeckEntry) { playing = entry }
    func pause() { playing = nil }
    func restartSentence(_ entry: OnDeckEntry) { playing = entry }
    func previousSentence(_ entry: OnDeckEntry) { playing = entry }
    func nextSentence() {}
}
