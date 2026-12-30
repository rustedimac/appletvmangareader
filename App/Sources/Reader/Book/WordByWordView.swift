import SwiftUI
import MangaCore

/// Word by Word over the book page (docs/WORD_BY_WORD.md): one word at a
/// time in large type on the page's own ground, pinned on its focus letter,
/// with the controls in a glass bar at the bottom like the reader's. On
/// Apple TV the remote does it all (`BookReaderContent`), and the bar says how.
struct WordByWordView: View {
    let player: BookWordByWord
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var settings: BookSettings { player.session.settings }

    var body: some View {
        ZStack {
            Color(uiColor: settings.theme.backgroundColor).ignoresSafeArea()
            #if os(iOS)
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { player.togglePlay() }
                .accessibilityHidden(true)
            #endif
            stage
                .allowsHitTesting(false)
            VStack(spacing: Space.s) {
                Spacer(minLength: 0)
                progress
                controls
            }
            #if os(iOS)
            .padding(.bottom, ReaderBarMetrics.homeIndicatorClearance)
            .ignoresSafeArea(.container, edges: .bottom)
            #else
            .padding(.bottom, 44)
            #endif
        }
        .environment(\.colorScheme, settings.theme.isDark ? .dark : .light)
        #if os(tvOS)
        .ignoresSafeArea()
        #endif
        .onDisappear { player.close() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { player.close() }
        .accessibilityIdentifier("wordByWord")
    }

    // MARK: The word

    @ViewBuilder
    private var stage: some View {
        switch player.item {
        case .word(let card, _):
            GeometryReader { geo in
                // 44 pt on iPhone, 64 pt on iPad and 120 pt on Apple TV.
                FocusWord(card: card, session: player.session, width: geo.size.width - 2 * Space.l,
                          size: platformValue(tv: 120, touch: sizeClass == .regular ? 64 : 44))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, Space.l)
        case .picture:
            VStack(spacing: Space.m) {
                if let picture = player.picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .opacity(settings.pictureBrightness)
                } else {
                    ProgressView()
                }
                Text("Picture · Play to go on")
                    .font(AppFont.ui(.subheadline))
                    .foregroundStyle(Color(uiColor: settings.pageTextColor).opacity(0.7))
            }
            .padding(.horizontal, Space.l)
            .padding(.top, Space.xl)
            .padding(.bottom, platformValue(tv: 200, touch: 120))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("wordByWord.picture")
        case nil:
            ProgressView()
        }
    }

    // MARK: Controls

    private var progress: some View {
        HStack(spacing: Space.s) {
            #if os(tvOS)
            // The system bar's track can't be seen on a dark page.
            TitleProgressBar(fraction: player.progress)
            #else
            ProgressView(value: player.progress)
                .tint(Color(uiColor: settings.pageTextColor).opacity(0.6))
            #endif
            Text(verbatim: "\(Int((player.progress * 100).rounded()))%")
                .font(AppFont.numbers(.footnote))
                .foregroundStyle(Color(uiColor: settings.pageTextColor).opacity(0.7))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int((player.progress * 100).rounded())) percent of the chapter")
        .accessibilityIdentifier("wordByWord.progress")
        #if os(iOS)
        .modifier(ReaderBarSideInset())
        .padding(.horizontal, Space.l)
        #else
        .frame(width: 900)
        #endif
    }

    #if os(tvOS)
    /// What the remote does.
    private var controls: some View {
        HStack(spacing: Space.l) {
            Label("Sentence", panelImage: "arrow.left.arrow.right")
            Label("\(player.speed.formatted()) wpm", panelImage: "arrow.up.arrow.down")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Speed")
                .accessibilityValue("\(player.speed) words a minute")
                .accessibilityIdentifier("wordByWord.speed")
            Label(player.playing ? "Pause" : "Play", panelImage: player.playing ? "pause.fill" : "play.fill")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                .accessibilityIdentifier("wordByWord.play")
        }
        .bookRemoteHint()
    }
    #else
    private var controls: some View {
        let speed = player.speed
        let series = settings.seriesWordsPerMinute(for: player.session.series.ref)
        return HStack(spacing: 0) {
            button("xmark", label: "Close Word by Word", id: "wordByWord.close") { player.close() }
            Spacer(minLength: 0)
            // − and + only where the bar has room for them beside the
            // centred pair (iPad).
            if sizeClass == .regular {
                button("minus", label: "Slower", id: "wordByWord.slower") { player.step(-1) }
            }
            Menu {
                // A toggle, for the menu's checkmark.
                Toggle("Default: \(settings.wordsPerMinute.formatted()) wpm", isOn: Binding(get: { series == nil }, set: { _ in player.setSpeed(nil) }))
                Picker("Speed", selection: Binding(get: { series ?? -1 }, set: { player.setSpeed($0) })) {
                    // Steps of 50 keep the menu short; the speed in use is always listed.
                    ForEach(Set(stride(from: 100, through: 1000, by: 50)).union([speed]).sorted(), id: \.self) { Text("\($0.formatted()) wpm").tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Text(verbatim: "\(speed.formatted()) wpm")
                    .font(AppFont.numbers(.subheadline, weight: .semibold))
                    // iPhone: the text ends the bar, as the page bar's
                    // percent does (`textTrailing`).
                    .frame(minWidth: 76, minHeight: Size.minTarget,
                           alignment: sizeClass == .regular ? .center : .trailing)
            }
            .accessibilityLabel("Speed")
            .accessibilityValue("\(speed) words a minute")
            .accessibilityIdentifier("wordByWord.speed")
            if sizeClass == .regular {
                button("plus", label: "Faster", id: "wordByWord.faster") { player.step(1) }
            }
        }
        .font(AppFont.ui(.body, weight: .semibold))
        .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
        .readerBarSurface(leading: ReaderBarMetrics.inset,
                          trailing: sizeClass == .regular ? ReaderBarMetrics.inset : ReaderBarMetrics.textTrailing)
        // Back and Play sit on the bar's centre line: on the capsule, not
        // its content, whose sides differ on iPhone.
        .overlay {
            HStack(spacing: 0) {
                button("gobackward", label: "Back a Sentence", id: "wordByWord.back") { player.back() }
                button(player.playing ? "pause.fill" : "play.fill", label: player.playing ? "Pause" : "Play",
                       id: "wordByWord.play") { player.togglePlay() }
            }
            .font(AppFont.ui(.body, weight: .semibold))
            .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
        }
    }

    private func button(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(panelName: symbol)
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
    #endif
}

/// The word split around its focus letter: the focus sits on the middle of
/// `width`, marked by a tick above and below it.
struct FocusWord: View {
    let card: WordCard
    let session: BookReaderSession
    let width: CGFloat
    /// The type size, smaller for a word too long for its half of the width.
    let size: CGFloat
    /// The ticks' length and their distance from the word, in line heights.
    var tick: CGFloat = 0.35
    var gap: CGFloat = 0.15
    /// The smallest a long word gets, even when it's still too long.
    var least: CGFloat = 18

    var body: some View {
        let chars = Array(card.text)
        let focus = min(card.focus, max(0, chars.count - 1))
        let before = String(chars[..<focus]), letter = chars.isEmpty ? "" : String(chars[focus])
        let after = chars.isEmpty ? "" : String(chars[(focus + 1)...])
        let font = fittingFont(before: before, letter: letter, after: after, half: width / 2)
        let ink = Color(uiColor: session.settings.pageTextColor)
        let mark = Rectangle().fill(ink.opacity(0.35)).frame(width: 2, height: font.lineHeight * tick)
        VStack(spacing: font.lineHeight * gap) {
            mark
            HStack(spacing: 0) {
                Text(before).frame(maxWidth: .infinity, alignment: .trailing)
                // `Color.accentColor` is white on Apple TV.
                Text(letter).foregroundStyle(Color("AccentColor"))
                Text(after).frame(maxWidth: .infinity, alignment: .leading)
            }
            // Both sides get the same room, so the focus letter sits on
            // the middle.
            .font(Font(font))
            .foregroundStyle(ink)
            .lineLimit(1) // full-text: one word, sized to fit
            .fixedSize(horizontal: false, vertical: true)
            mark
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.text)
        .accessibilityIdentifier("wordByWord.word")
    }

    /// The reader's font for the book's language.
    private func fittingFont(before: String, letter: String, after: String, half: CGFloat) -> UIFont {
        let font = BookFontLibrary.shared.font(for: session.script, settings: session.settings, size: size)
        func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        let side = max(width(before), width(after)) + width(letter) / 2
        guard side > half, side > 0 else { return font }
        return font.withSize(max(min(least, size), size * half / side))
    }
}
