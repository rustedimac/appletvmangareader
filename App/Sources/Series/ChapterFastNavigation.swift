import SwiftUI
import MangaCore

#if os(tvOS)
/// Apple TV chapter list, fast navigation (John, 2026-12-08; rules in
/// MangaCore `ChapterHold`): holding up or down moves row by row, faster
/// and faster; after 30 rows it stops for a second and then moves in
/// jumps of exactly 10 chapters. Let go, each up or down still jumps 10
/// until nothing is pressed for 5 seconds or focus leaves the rows. The
/// badge at the bottom says so and names the chapter.
@Observable
@MainActor
final class ChapterHoldState {
    /// Rows and jumps moved in the hold that is going on.
    var rows = 0
    var jumps = 0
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
        rows = 0
        jumps = 0
    }
}

/// The remote side of the chapter list's fast navigation. On a chapter
/// row it takes every press of up and down from the focus engine (whose
/// own accelerating repeat would race the steps and fling focus to the
/// end of a long list) and moves focus itself: a press moves one row at
/// once like the engine does, holding it repeats after
/// `ChapterHold.holdDelay`, and while jumping every press jumps 10. Up on
/// the first chapter and down on the last stay the engine's, so focus can
/// still leave the list (Continue sits above it).
struct ChapterHoldCatchers: View {
    let state: ChapterHoldState
    let chapters: [Chapter]
    var focus: FocusState<String?>.Binding

    private var currentIndex: Int? {
        guard let id = state.target ?? focus.wrappedValue else { return nil }
        return chapters.firstIndex { $0.id == id }
    }

    var body: some View {
        RemoteHoldCatcher(arrows: [.up, .down],
                          holdDelay: { _ in 0 },
                          isEnabled: { currentIndex != nil },
                          onStep: { arrow, held in step(down: arrow == .down, held: held) },
                          onEnd: {
                              state.log("end r\(state.rows) j\(state.jumps)")
                              state.rows = 0
                              state.jumps = 0
                              state.armIdle()
                          },
                          blocksFocusEngine: true,
                          accepts: { arrow in
                              guard let i = currentIndex else { return false }
                              return arrow == .down ? i < chapters.count - 1 : i > 0
                          })
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: focus.wrappedValue) { _, id in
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
                let index = chapters.firstIndex { $0.id == id }
                state.log("f\(index.map(String.init) ?? "?")")
                if let index { state.title = chapters[index].title }
                if id == state.target {
                    state.target = nil
                    // Landed: the idle time counts from here.
                    state.armIdle()
                }
                // On the way to a far row: the next hop, now that this row
                // has focus and the list has made the rows past it.
                if state.target != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { advance() }
                }
            }
    }

    /// One step of a press. Returns the seconds to the next, or nil to
    /// stop (the end of the list).
    private func step(down: Bool, held: Double) -> Double? {
        // Held, the next step waits for focus to catch up: it walks to a
        // far row a few rows at a time, and racing ahead would leave it
        // trailing long after the arrow comes up. A press itself (not a
        // repeat) always counts.
        if held > 0.1, lag > 3 { return 0.1 }
        if state.isJumping {
            state.startJumping()
            state.jumps += 1
            return move(by: ChapterHold.jumpSize, down: down) ? ChapterHold.jumpInterval : nil
        }
        if state.rows == 0 && state.jumps == 0 && held < ChapterHold.holdDelay {
            // The press itself: one row now, the repeat after the delay.
            guard move(by: 1, down: down) else { return nil }
            return ChapterHold.holdDelay
        }
        let (next, _) = ChapterHold.next(rows: state.rows, jumps: state.jumps)
        let moved: Bool
        switch next {
        case .rows(let n):
            moved = move(by: n, down: down)
            state.rows += n
        case .jump(let n):
            moved = move(by: n, down: down)
            state.jumps += 1
        }
        guard moved else { return nil }
        let (after, wait) = ChapterHold.next(rows: state.rows, jumps: state.jumps)
        // The stop before the first jump: the badge says what comes next.
        if case .jump = after { state.startJumping() }
        return wait
    }

    /// Rows between focus and where it is going.
    private var lag: Int {
        guard let target = state.target, let f = focus.wrappedValue,
              let t = chapters.firstIndex(where: { $0.id == target }),
              let i = chapters.firstIndex(where: { $0.id == f }) else { return 0 }
        return abs(t - i)
    }

    /// Moves focus `delta` rows down (or up) the list. False at its end.
    private func move(by delta: Int, down: Bool) -> Bool {
        guard let index = currentIndex else {
            state.log("no start")
            return false
        }
        let to = ChapterHold.target(from: index, by: delta, down: down, count: chapters.count)
        guard to != index else {
            state.log("at end")
            state.stopJumping()
            return false
        }
        state.log("\(index)>\(to)")
        // On the first or last chapter the next press must reach the focus
        // engine: jumps end there.
        if to == 0 || to == chapters.count - 1 { state.stopJumping() }
        state.target = chapters[to].id
        state.title = chapters[to].title
        advance()
        // A write in the pass a row appears can be dropped: try again.
        let id = chapters[to].id
        for delay in [0.3, 0.7, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard state.target == id else { return }
                state.log("retry\(to)")
                advance()
            }
        }
        return true
    }

    /// Focus one hop nearer the target. The lazy list only has the rows
    /// near the focused one, so a far row is reached 3 rows at a time;
    /// each landing (`onChange`) takes the next hop. A programmatic scroll
    /// doesn't help: the focus engine scrolls back to the focused row.
    private func advance() {
        guard let target = state.target,
              let to = chapters.firstIndex(where: { $0.id == target }) else { return }
        let from = focus.wrappedValue.flatMap { f in chapters.firstIndex { $0.id == f } } ?? to
        // The list makes only a few rows past the focused one: a write to
        // a row further off is dropped.
        let size = 3
        let hop = from == to ? to : (to > from ? min(to, from + size) : max(to, from - size))
        focus.wrappedValue = chapters[hop].id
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
