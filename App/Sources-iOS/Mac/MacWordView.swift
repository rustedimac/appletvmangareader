#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Keeps Word by Word and the window's space together: One Word and One
/// Sentence put it up, any other space takes it down, and when it ends by
/// itself (the chapter's end, Escape) the window goes back to its page.
struct MacWordSpaces: View {
    let session: BookReaderSession?
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?

    var body: some View {
        if let window {
            Color.clear
                .accessibilityHidden(true)
                .onAppear { window.content = .book }
                .onChange(of: Wanted(space: window.space, isLoaded: session?.loadState == .loaded), initial: true) { _, new in
                    guard new.isLoaded, let session else { return }
                    guard new.space.isWords else {
                        session.wordByWord?.close()
                        return
                    }
                    // Paused: the window may have only just come up.
                    session.panel = nil
                    let player = session.wordByWord ?? BookWordByWord.open(over: session, playing: false)
                    player.bySentence = new.space == .oneSentence
                }
                .onChange(of: failed, initial: true) { _, failed in
                    // The message and Try Again need a page's room.
                    if failed, window.space.isWords { window.backToPage() }
                }
                .onChange(of: session?.wordByWord == nil) { _, ended in
                    if ended, window.space.isWords { window.backToPage() }
                }
        }
    }

    private var failed: Bool {
        if case .failed = session?.loadState { true } else { false }
    }

    private struct Wanted: Equatable {
        let space: ReadingSpace
        let isLoaded: Bool
    }
}

/// One Word and One Sentence (docs/MAC.md, "Reading spaces"): the text and
/// nothing else, with its controls only while the pointer is over the window.
/// The word grows with the window and never moves.
struct MacWordView: View {
    let player: BookWordByWord
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var isPointed = false

    /// The controls' row, empty while they're away.
    private static let row: CGFloat = 40
    private static let edge: CGFloat = 24

    private var settings: BookSettings { player.session.settings }
    private var ink: Color { Color(uiColor: settings.pageTextColor) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color(uiColor: settings.theme.backgroundColor)
                    .contentShape(Rectangle())
                    .onTapGesture { player.bySentence ? player.goOn() : player.togglePlay() }
                    .gesture(DragGesture(minimumDistance: 3).onChanged { _ in window?.drag() })
                    .accessibilityHidden(true)
                stage(geo.size)
                    // A word only has to stay clear of the icons, which start lower.
                    .modifier(AboveControls(row: isWord ? Self.row - 12 : Self.row))
                    .allowsHitTesting(false)
                if isPointed || voiceOver {
                    controls(width: geo.size.width)
                        .frame(height: Self.row)
                }
                Rectangle()
                    .fill(settings.theme.isDark ? AppColor.progress : AppColor.progressOnPage)
                    .frame(width: geo.size.width * player.progress, height: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
        .onHover { isPointed = $0 }
        .environment(\.colorScheme, settings.theme.isDark ? .dark : .light)
        .onDisappear { player.close() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wordByWord")
    }

    private var isWord: Bool { if case .word? = player.item { !player.bySentence } else { false } }

    @ViewBuilder
    private func stage(_ size: CGSize) -> some View {
        switch player.item {
        case .word(let card, _):
            if player.bySentence {
                sentence(size)
            } else {
                // The room allows for a book font's wider letters at small sizes.
                FocusWord(card: card, session: player.session, width: size.width * 0.88,
                          size: Self.wordSize(size), tick: 0.12, gap: 0, least: 8)
                    // A box of the window's, not of the word: a long word is set
                    // smaller, and would stand lower.
                    .frame(width: size.width, height: max(0, min(size.height - Self.row, Self.wordSize(size) * 1.5)))
            }
        case .picture:
            if let picture = player.picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .opacity(settings.pictureBrightness)
                    .padding(.top, Space.s)
                    .frame(maxHeight: max(0, size.height - Self.row)) // over the controls
                    .accessibilityLabel("Picture")
            } else {
                ProgressView()
            }
        case nil:
            ProgressView()
        }
    }

    /// The height it has, or what puts an ordinary word in half the width.
    private static func wordSize(_ size: CGSize) -> CGFloat {
        max(18, min((size.height - row - 6) * 0.72, (size.width / 2 - 16) / 3.2, 170))
    }

    private func sentence(_ size: CGSize) -> some View {
        let room = CGSize(width: size.width - 2 * Self.edge, height: size.height - Self.row - Space.m)
        let text = player.sentence
        let font = sentenceFont(for: text, in: room)
        return Text(text)
            .font(Font(font))
            .lineSpacing(font.pointSize * Self.lineGap)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.edge)
            .accessibilityIdentifier("wordByWord.sentence")
    }

    private static let lineGap: CGFloat = 0.2

    /// 120 letters fill the window; a shorter sentence keeps that size, a
    /// longer one shrinks until all of it shows.
    private func sentenceFont(for text: String, in room: CGSize) -> UIFont {
        var points = min(34, (room.width * room.height / 80).squareRoot().rounded(.down))
        while true {
            let font = BookFontLibrary.shared.font(for: player.session.script, settings: settings, size: max(6, points))
            let lines = NSMutableParagraphStyle()
            lines.lineSpacing = points * Self.lineGap
            let height = (text as NSString).boundingRect(
                with: CGSize(width: room.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
                attributes: [.font: font, .paragraphStyle: lines], context: nil).height
            if height <= room.height || points <= 6 { return font }
            points -= 1
        }
    }

    // MARK: Controls

    private func controls(width: CGFloat) -> some View {
        let isNarrow = width < 300
        return HStack(spacing: 0) {
            if !isNarrow { button("gobackward", "Back a Sentence", id: "back") { player.back() } }
            if player.bySentence {
                button("goforward", "Next Sentence", id: "next") { player.goOn() }
                if let left = player.session.timeLeftLabel {
                    Text(left)
                        .lineLimit(1) // full-text: fixed label
                        .padding(.horizontal, Space.s)
                }
            } else {
                button(player.playing ? "pause.fill" : "play.fill", player.playing ? "Pause" : "Play", id: "play") {
                    player.togglePlay()
                }
                button("minus", "Slower", id: "slower") { player.step(-1) }
                Text(verbatim: isNarrow ? player.speed.formatted() : "\(player.speed.formatted()) wpm")
                    .lineLimit(1) // full-text: fixed label
                    .frame(minWidth: isNarrow ? 30 : 62)
                    .accessibilityLabel("Speed")
                    .accessibilityValue("\(player.speed) words a minute")
                    .accessibilityIdentifier("wordByWord.speed")
                button("plus", "Faster", id: "faster") { player.step(1) }
            }
            if let window {
                button(window.isOnTop ? "pin.fill" : "pin", "Keep on Top", id: "onTop") { window.setOnTop(!window.isOnTop) }
                    .foregroundStyle(window.isOnTop ? AnyShapeStyle(.tint) : AnyShapeStyle(ink))
                    .accessibilityAddTraits(window.isOnTop ? .isSelected : [])
                button("rectangle.portrait", "Back to the Page", id: "page") { window.backToPage() }
            }
        }
        .font(AppFont.numbers(.footnote))
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity)
    }

    private func button(_ symbol: String, _ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(panelName: symbol)
                .font(AppFont.ui(.callout, weight: .semibold))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
                .hoverFill(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier("wordByWord.\(id)")
    }
}

/// In the middle of the window, or as near it as keeps clear of the controls'
/// row: the text stays where it is when they come.
private struct AboveControls: ViewModifier {
    let row: CGFloat
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                // Taller than its room, it shows its beginning.
                .position(x: geo.size.width / 2, y: max(height / 2, min(geo.size.height / 2, geo.size.height - row - height / 2)))
        }
    }
}

extension View {
    /// Lays the view out at `size`, whatever room there is, without taking
    /// more room itself; nil leaves it.
    func fixedPageSize(_ size: CGSize?) -> some View {
        frame(width: size?.width, height: size?.height)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}
#endif
