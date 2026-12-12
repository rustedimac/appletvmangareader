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

    /// Jumps end after `ChapterHold.jumpModeIdle` seconds without a press.
    func armIdle() {
        idle?.cancel()
        guard isJumping else { return }
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ChapterHold.jumpModeIdle))
            guard !Task.isCancelled else { return }
            self?.log("idle end")
            self?.isJumping = false
            self?.target = nil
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

/// The remote side of the chapter list's fast navigation: holds on up and
/// down, and while jumping, every press of up or down (taken before the
/// focus engine moves one row).
struct ChapterHoldCatchers: View {
    let state: ChapterHoldState
    let chapters: [Chapter]
    var focus: FocusState<String?>.Binding

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                RemoteHoldCatcher(arrows: [.up, .down],
                                  holdDelay: { _ in ChapterHold.holdDelay },
                                  isEnabled: { (focus.wrappedValue != nil || state.target != nil) && !state.isJumping },
                                  onStep: { arrow, _ in holdStep(down: arrow == .down, proxy: proxy) },
                                  onEnd: {
                                      state.log("hold end r\(state.rows) j\(state.jumps)")
                                      state.rows = 0
                                      state.jumps = 0
                                      state.armIdle()
                                  })
                if state.isJumping {
                    // A press of up or down is a jump from the moment it
                    // goes down; held, it keeps jumping.
                    RemoteHoldCatcher(arrows: [.up, .down],
                                      holdDelay: { _ in 0 },
                                      isEnabled: { focus.wrappedValue != nil || state.target != nil },
                                      onStep: { arrow, _ in
                                          state.log("jump press")
                                          state.startJumping()
                                          return move(by: ChapterHold.jumpSize, down: arrow == .down, proxy: proxy)
                                              ? ChapterHold.jumpInterval : nil
                                      },
                                      onEnd: {
                                          state.log("jump press end")
                                          state.armIdle()
                                      })
                }
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: focus.wrappedValue) { _, id in
                guard let id else {
                    // Focus left the rows (the "…" button, the header). A
                    // move scrolls the focused row out of the lazy list,
                    // and focus is nil for a moment until the new row
                    // takes it: only a nil that lasts ends the jumps.
                    // While a move is on its way (`target`) the nil is that
                    // moment; the idle timer still ends the jumps.
                    state.log("focus nil")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        guard focus.wrappedValue == nil, state.target == nil else { return }
                        state.stopJumping()
                    }
                    return
                }
                state.log("f\(chapters.firstIndex(where: { $0.id == id }).map(String.init) ?? "?")")
                if id == state.target || state.target == nil { state.target = nil }
                if let chapter = chapters.first(where: { $0.id == id }) { state.title = chapter.title }
            }
        }
    }

    /// One step of a hold: a row, or (after 30 rows and a stop) a jump.
    /// Returns the seconds to the next step.
    private func holdStep(down: Bool, proxy: ScrollViewProxy) -> Double? {
        let (step, _) = ChapterHold.next(rows: state.rows, jumps: state.jumps)
        let moved: Bool
        switch step {
        case .rows(let n):
            moved = move(by: n, down: down, proxy: proxy)
            state.rows += n
        case .jump(let n):
            moved = move(by: n, down: down, proxy: proxy)
            state.jumps += 1
        }
        guard moved else { return nil }
        let (next, wait) = ChapterHold.next(rows: state.rows, jumps: state.jumps)
        // The stop before the first jump: the badge says what comes next.
        if case .jump = next { state.startJumping() }
        return wait
    }

    /// Moves focus `delta` rows down (or up) the list. False at its end.
    private func move(by delta: Int, down: Bool, proxy: ScrollViewProxy) -> Bool {
        guard let from = state.target ?? focus.wrappedValue,
              let index = chapters.firstIndex(where: { $0.id == from }) else {
            state.log("no start")
            return false
        }
        let to = ChapterHold.target(from: index, by: delta, down: down, count: chapters.count)
        guard to != index else {
            state.log("at end")
            return false
        }
        state.log("\(index)>\(to)")
        let id = chapters[to].id
        state.target = id
        state.title = chapters[to].title
        // No animation: the row must exist before focus can move to it.
        proxy.scrollTo(id, anchor: .center)
        // The list is lazy: a row far away appears after the scroll, and
        // focus set in the pass a view appears is dropped on tvOS.
        for delay in [0.02, 0.15, 0.4, 0.8, 1.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard state.target == id, focus.wrappedValue != id else { return }
                state.log("w\(to)@\(delay)")
                focus.wrappedValue = id
            }
        }
        return true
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
