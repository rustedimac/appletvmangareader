import SwiftUI
import MangaCore

#if os(tvOS)
/// Apple TV chapter list, fast navigation (John, 2026-12-08; rules in
/// MangaCore `ChapterHold`): holding up or down moves row by row, faster
/// and faster (the focus engine's own repeat, so every row clicks); after
/// 30 rows it stops for a second and then moves in jumps of exactly 10
/// chapters. Let go, each up or down still jumps 10
/// until nothing is pressed for 5 seconds or focus leaves the rows. The
/// badge at the bottom says so and names the chapter.
@Observable
@MainActor
final class ChapterHoldState {
    /// Up or down is pressed, and the rows it has moved so far.
    @ObservationIgnored var isPressed = false
    @ObservationIgnored var rows = 0
    /// The row that has focus, or had it last.
    @ObservationIgnored var focused: String?
    /// Up and down jump 10 chapters (`ChapterJumpBadge` shows).
    var isJumping = false
    /// The chapter focus is on its way to (a far row is scrolled in
    /// first), so the next step starts from there.
    var target: String?
    /// The chapter the badge names.
    var title = ""
    /// UI tests: the last steps, shown in `series.chapterHoldTrace`.
    private(set) var trace: [String] = []
    private var idle: Task<Void, Never>?
    /// Moves focus to `target` (`ChapterHoldCatchers.walk`).
    @ObservationIgnored var walk: Task<Void, Never>?

    func log(_ event: String) {
        guard UITestingSeed.isUITesting else { return }
        trace = Array((trace + [event]).suffix(60))
    }

    func startJumping() {
        idle?.cancel()
        if !isJumping { log("jumps on") }
        isJumping = true
    }

    /// Jumps end after `ChapterHold.jumpModeIdle` seconds without a press,
    /// counted from when focus lands: while focus is still walking to a far
    /// row the timer starts over once, so a long held run keeps its jump
    /// mode (and a walk that never lands still ends).
    func armIdle(mayWait: Bool = true) {
        idle?.cancel()
        guard isJumping else { return }
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ChapterHold.jumpModeIdle))
            guard !Task.isCancelled, let self else { return }
            if mayWait, self.target != nil {
                self.armIdle(mayWait: false)
                return
            }
            self.log("idle end")
            self.isJumping = false
            self.target = nil
        }
    }

    func stopJumping() {
        idle?.cancel()
        if isJumping { log("jumps off") }
        isJumping = false
        target = nil
        walk?.cancel()
    }
}

/// The remote side of the chapter list's fast navigation. Up and down are
/// the focus engine's, held too: tvOS clicks only for its own moves, so
/// rows moved in code were silent (John, 2026-12-22). This counts the rows
/// a press moves; at `ChapterHold.rowsBeforeJumps` it takes the press over
/// for the pause and the jumps. While jumping, the engine moves a press's
/// first row (with its click) and this walks focus on to the tenth.
struct ChapterHoldCatchers: View {
    let state: ChapterHoldState
    let chapters: [Chapter]
    var focus: FocusState<String?>.Binding

    private func index(_ id: String?) -> Int? {
        id.flatMap { id in chapters.firstIndex { $0.id == id } }
    }

    var body: some View {
        RemoteHoldCatcher(arrows: [.up, .down],
                          isEnabled: { focus.wrappedValue != nil || state.target != nil },
                          onPress: { arrow in
                              state.isPressed = true
                              state.rows = 0
                              if state.isJumping { jump(down: arrow == .down) }
                          },
                          takesOver: { _, held in
                              state.isJumping ? held >= ChapterHold.holdDelay : state.rows >= ChapterHold.rowsBeforeJumps
                          },
                          onStep: { arrow, _ in
                              guard state.isJumping else {
                                  // The stop before the first jump: the
                                  // badge says what comes next.
                                  state.startJumping()
                                  return ChapterHold.pauseBeforeJumps
                              }
                              // Focus lands before the next jump starts.
                              if state.target != nil { return 0.1 }
                              return jump(down: arrow == .down) ? ChapterHold.jumpInterval : nil
                          },
                          onEnd: {
                              state.log("end r\(state.rows)")
                              state.isPressed = false
                              state.armIdle()
                          })
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .background(FocusReader(focus) { Color.clear.onChange(of: $0) { _, id in focusMoved(to: id) } })
    }

    private func focusMoved(to id: String?) {
        guard let id else {
            // Focus left the rows (the "…" button, the header), or
            // is between two rows for a moment: only a nil that
            // lasts, with no move on its way, ends the jumps.
            state.log("focus nil")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard focus.wrappedValue == nil, state.target == nil else { return }
                state.stopJumping()
            }
            return
        }
        guard let now = index(id) else { return }
        state.log("f\(now)")
        if state.isPressed, !state.isJumping, let before = index(state.focused) { state.rows += abs(now - before) }
        state.focused = id
        if id == state.target {
            state.target = nil
            // Landed: the idle time counts from here.
            state.armIdle()
        }
        if state.target == nil { state.title = chapters[now].title }
    }

    /// Jumps `ChapterHold.jumpSize` chapters from where focus is, or is
    /// going. False on reaching the first or last chapter, where the jumps
    /// end: the next press is the focus engine's alone, so focus can leave
    /// the list.
    @discardableResult
    private func jump(down: Bool) -> Bool {
        guard let from = index(state.target ?? state.focused) else { return false }
        let to = ChapterHold.target(from: from, by: ChapterHold.jumpSize, down: down, count: chapters.count)
        state.log("\(from)>\(to)")
        let isEnd = to == 0 || to == chapters.count - 1
        if isEnd { state.stopJumping() } else { state.startJumping() }
        guard to != from else { return false }
        state.target = chapters[to].id
        state.title = chapters[to].title
        walk()
        return !isEnd
    }

    /// Moves focus to `target`, a few rows at a time: the lazy list has only
    /// the rows near the focused one, and a write to a row it hasn't made
    /// yet is dropped (a volume's header puts one more line between two
    /// rows). So a hop that doesn't land is tried again shorter, down to the
    /// next row. (A programmatic scroll doesn't help: the focus engine
    /// scrolls back to the focused row.)
    private func walk() {
        state.walk?.cancel()
        state.walk = Task {
            // The engine moves the press's own row first.
            try? await Task.sleep(for: .milliseconds(120))
            var hop = 3
            var misses = 0
            while !Task.isCancelled, misses < 6, let to = index(state.target), let from = index(state.focused), from != to {
                focus.wrappedValue = chapters[to > from ? min(to, from + hop) : max(to, from - hop)].id
                for _ in 0..<8 where index(state.focused) == from && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(40))
                }
                if index(state.focused) == from {
                    misses += 1
                    hop = max(1, hop - 1)
                    state.log("miss\(from)")
                } else {
                    misses = 0
                    hop = 3
                }
            }
            guard !Task.isCancelled else { return }
            // Never got there: the jump ends where focus is.
            state.target = nil
            if let now = index(state.focused) { state.title = chapters[now].title }
        }
    }
}

/// "Jump 10 chapters · Chapter 152" at the bottom while up and down jump.
struct ChapterJumpBadge: View {
    let state: ChapterHoldState

    var body: some View {
        ZStack {
            if state.isJumping {
                HStack(spacing: Space.m) {
                    Text("Up or down: 10 chapters")
                    if !state.title.isEmpty {
                        Text(state.title)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: the focused chapter row above shows the whole title
                    }
                }
                .textStyle(.caption)
                .padding(.horizontal, 24) // margin-ok: inside the badge
                .padding(.vertical, 10)
                .infoPlate(in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("series.chapterJump")
                .padding(.bottom, 40)
                .transition(.opacity)
            }
        }
        .overlay {
            if UITestingSeed.isUITesting {
                Text(state.trace.joined(separator: " "))
                    .textStyle(.caption)
                    .lineLimit(1) // full-text: test-only trace, read through accessibility
                    .opacity(0.01)
                    .accessibilityHidden(false)
                    .accessibilityIdentifier("series.chapterHoldTrace")
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.isJumping)
        .allowsHitTesting(false)
    }
}

/// `.focused(binding, equals: value)` when there is a binding.
struct OptionalFocus: ViewModifier {
    let binding: FocusState<String?>.Binding?
    let value: String

    func body(content: Content) -> some View {
        if let binding {
            content.focused(binding, equals: value)
        } else {
            content
        }
    }
}
#endif
