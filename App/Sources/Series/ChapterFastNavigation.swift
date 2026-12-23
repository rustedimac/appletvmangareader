import SwiftUI
import MangaCore
import AudioToolbox

#if os(tvOS)
/// Apple TV chapter list, fast navigation (John, 2026-12-08; rules in
/// MangaCore `ChapterHold`): holding up or down moves row by row, faster
/// and faster; after 30 rows it stops for a second and then moves in jumps
/// of exactly 10 chapters. Let go, each up or down still jumps 10
/// until nothing is pressed for 5 seconds or focus leaves the rows. The
/// badge at the bottom says so and names the chapter.
@Observable
@MainActor
final class ChapterHoldState {
    /// Rows moved in the hold that is going on.
    @ObservationIgnored var rows = 0
    /// Rows a walk moves focus at once (`ChapterHoldCatchers.walk`).
    @ObservationIgnored var hop = 3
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

    /// The click for a move made in code: tvOS clicks only for the focus
    /// engine's own moves. Our own sound, as tvOS doesn't offer its click;
    /// a "UI sound", so the system's sound setting applies to it.
    private static let clickSound: SystemSoundID = {
        var id: SystemSoundID = 0
        if let url = Bundle.main.url(forResource: "FocusClick", withExtension: "wav") {
            AudioServicesCreateSystemSoundID(url as CFURL, &id)
        }
        return id
    }()

    func click() {
        AudioServicesPlaySystemSound(Self.clickSound)
    }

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
        walk = nil
    }
}

/// The remote side of the chapter list's fast navigation. A press is the
/// focus engine's: tvOS clicks only for its own moves, so rows moved in code
/// were silent (John, 2026-12-22). Held for `ChapterHold.holdDelay`, the
/// press is taken over and this moves focus itself, with `click()`: the
/// engine's own repeat turns into a fast scroll after about ten rows, with
/// no row focused, and runs to the end of the list. While jumping, the
/// engine moves a press's first row (with its click) and this walks focus on
/// to the tenth.
struct ChapterHoldCatchers: View {
    let state: ChapterHoldState
    let chapters: [Chapter]
    var focus: FocusState<String?>.Binding

    private func index(_ id: String?) -> Int? {
        id.flatMap { id in chapters.firstIndex { $0.id == id } }
    }

    var body: some View {
        RemoteHoldCatcher(arrows: [.up, .down],
                          holdDelay: { _ in ChapterHold.holdDelay },
                          isEnabled: { focus.wrappedValue != nil || state.target != nil },
                          onPress: { arrow in
                              state.rows = 0
                              state.hop = 3
                              // After the engine's own row.
                              if state.isJumping {
                                  move(by: ChapterHold.jumpSize, down: arrow == .down, after: 0.12)
                              } else {
                                  // The engine's alone: nothing pulls it back.
                                  state.target = nil
                              }
                          },
                          onStep: { arrow, _ in step(down: arrow == .down) },
                          onEnd: {
                              state.log("end r\(state.rows)")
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
        if let to = index(state.target), let before = index(state.focused), abs(to - now) > abs(to - before) + 1 {
            // A swipe took focus the other way: the move on its way is off.
            state.target = nil
        }
        state.focused = id
        if state.target == nil { state.title = chapters[now].title }
    }

    /// One step of a hold. Returns the seconds to the next, or nil to stop
    /// (the end of the list).
    private func step(down: Bool) -> Double? {
        // Wait for focus to catch up: it walks to a far row a few rows at a
        // time, and racing ahead would leave it trailing long after the
        // arrow comes up.
        if let to = index(state.target), let from = index(state.focused), abs(to - from) > 3 { return 0.1 }
        if state.isJumping { return move(by: ChapterHold.jumpSize, down: down) ? ChapterHold.jumpInterval : nil }
        guard move(by: 1, down: down) else { return nil }
        state.rows += 1
        guard state.rows >= ChapterHold.rowsBeforeJumps else { return ChapterHold.rowInterval(afterRows: state.rows) }
        // The stop before the first jump: the badge says what comes next.
        state.startJumping()
        return ChapterHold.pauseBeforeJumps
    }

    /// Moves `delta` chapters from where focus is, or is going. False on
    /// reaching the first or last chapter, where the jumps end: the next
    /// press is the focus engine's alone, so focus can leave the list.
    @discardableResult
    private func move(by delta: Int, down: Bool, after delay: Double = 0) -> Bool {
        guard let from = index(state.target ?? state.focused) else { return false }
        let to = ChapterHold.target(from: from, by: delta, down: down, count: chapters.count)
        state.log("\(from)>\(to)")
        let isEnd = to == 0 || to == chapters.count - 1
        if isEnd { state.stopJumping() } else if state.isJumping { state.startJumping() }
        guard to != from else { return false }
        // A press's first row had the engine's own click.
        if delay == 0 { state.click() }
        state.target = chapters[to].id
        state.title = chapters[to].title
        if state.walk == nil { walk(after: delay) }
        return !isEnd
    }

    /// Moves focus to `target`, a few rows at a time: the lazy list has only
    /// the rows near the focused one, and a write to a row it hasn't made
    /// yet is dropped (a volume's header puts one more line between two
    /// rows). So a hop that doesn't land is tried again shorter, down to the
    /// next row, and the hops after it stay at two until the next press. (A
    /// programmatic scroll doesn't help: the focus engine scrolls back to the
    /// focused row.)
    private func walk(after delay: Double) {
        state.walk = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            var misses = 0
            var missed = false
            while !Task.isCancelled, misses < 6, let to = index(state.target), let from = index(state.focused) {
                if from == to {
                    guard missed else { break }
                    // A hop given up on may only have been late: it and the
                    // shorter one after it both land, the shorter one last.
                    missed = false
                    try? await Task.sleep(for: .milliseconds(150))
                    continue
                }
                let hop = min(max(1, state.hop - misses), abs(to - from))
                focus.wrappedValue = chapters[to > from ? from + hop : from - hop].id
                for _ in 0..<16 where index(state.focused) == from && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(20))
                }
                if index(state.focused) == from {
                    misses += 1
                    missed = true
                    state.log("miss\(from)")
                } else {
                    if misses > 0 { state.hop = 2 }
                    misses = 0
                }
            }
            guard !Task.isCancelled else { return }
            state.walk = nil
            // There, or never got there: the move ends where focus is, and
            // the idle time counts from here.
            state.target = nil
            state.armIdle()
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
