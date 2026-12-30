import SwiftUI
import MangaCore
#if canImport(UIKit)
import UIKit
#endif

/// One short notice with an Undo button, for an action that can be put back
/// exactly (Mark Series as Read or Unread, Reset to Defaults). On iPhone
/// and iPad `UndoBar` shows it at the bottom of the screen, above the tab
/// bar, for a few seconds; it never blocks a tap elsewhere and a new one
/// replaces the old. Apple TV asks first instead (a focusable notice would
/// pull focus off what the person was doing), so nothing posts here there.
/// John, 2026-12-04: "a brief undo popup that shows up in the bottom of the
/// screen".
@MainActor
@Observable
final class UndoCenter {
    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let systemImage: String
        static func == (a: Notice, b: Notice) -> Bool { a.id == b.id }
    }

    private(set) var notice: Notice?
    /// The notice's height as `UndoBar` draws it, for what makes room.
    var barHeight: CGFloat = 0
    @ObservationIgnored private var undoAction: (@MainActor () -> Void)?

    /// Long enough to read and reach (6 s); UI tests get longer, since
    /// finding the button can take a few seconds on a CI simulator.
    static let duration: Duration = ProcessInfo.processInfo.arguments.contains("-uiTesting")
        ? .seconds(20) : .seconds(6)

    #if targetEnvironment(macCatalyst)
    /// What Edit > Undo takes back: the last change, for as long as nothing
    /// newer touched what it would write (`isStill`). Where that can't be
    /// told, only as long as the notice on the other devices.
    private struct Offer {
        let id: UUID
        let name: String
        let isStill: (@MainActor () -> Bool)?
        let undo: @MainActor () -> Void
        /// Makes the change again, where that asks no server.
        var redo: (@MainActor () -> Void)?
        /// Given what Undo left: whether that's still there.
        var settled: (@MainActor () -> @MainActor () -> Bool)?
    }
    @ObservationIgnored private var offer: Offer? {
        didSet { if (offer == nil) != (oldValue == nil) { UIMenuSystem.main.setNeedsRebuild() } } // `SyncAppDelegate`
    }
    /// What Undo just took back, while nothing newer touched it.
    @ObservationIgnored private var undone: (offer: Offer, isStill: @MainActor () -> Bool)? {
        didSet { if (undone == nil) != (oldValue == nil) { UIMenuSystem.main.setNeedsRebuild() } }
    }
    var hasRedo: Bool { undone != nil }
    /// "Mark as Read", while it can be made again.
    var redoName: String? {
        guard let undone else { return nil }
        guard undone.isStill() else { self.undone = nil; return nil }
        return undone.offer.name
    }

    func redo() {
        guard redoName != nil, let again = undone?.offer else { return }
        dismiss()
        again.redo?()
        if offer == nil { offer = again } // else the change offered its own Undo
    }
    /// How far a change to many series is, for the pages' bottom line. Its Stop
    /// takes this away, and the change ends after the one it's at.
    var work: String?
    /// The same for taking one back, which has no Stop.
    var undoing: String?

    /// The page's bottom line says it for about four seconds.
    private static let said: Duration = .seconds(4)

    var hasOffer: Bool { offer != nil }

    /// "Mark as Read", while it can be taken back.
    var name: String? {
        guard let offer else { return nil }
        guard offer.isStill?() != false else { self.offer = nil; return nil }
        return offer.name
    }

    /// The Undos of the changes made in `asOne`.
    @ObservationIgnored private var collected: [Offer]?

    /// Several changes that each offer Undo, with one for all of them.
    func asOne(_ text: String, as name: String, _ changes: () -> Void) {
        collected = []
        changes()
        let all = collected ?? []
        collected = nil
        guard !all.isEmpty else { return }
        let checks = all.compactMap(\.isStill)
        let isStill: @MainActor () -> Bool = { checks.allSatisfy { $0() } }
        post(text, as: name, isStill: checks.count == all.count ? isStill : nil) { for one in all.reversed() { one.undo() } }
    }

    /// Only said, with nothing to take back.
    func say(_ text: String) { show(Notice(text: text, systemImage: "")) }

    /// The notice is about the change Undo takes back, not an older one.
    var offersNotice: Bool { notice != nil && notice?.id == offer?.id }

    private func show(_ notice: Notice) {
        self.notice = notice
        UIAccessibility.post(notification: .announcement, argument: notice.text)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.said)
            if self?.notice?.id == notice.id { self?.notice = nil }
        }
    }
    #endif

    /// `name`: after "Undo" in the Mac's Edit menu. `isStill`: nothing newer
    /// touched what `undo` writes (the Mac, where it has no time limit).
    /// `redo` with `settled`: the Mac's Edit > Redo.
    func post(_ text: String, as name: String, isStill: (@MainActor () -> Bool)? = nil, systemImage: String = "arrow.uturn.backward",
              redo: (@MainActor () -> Void)? = nil, settled: (@MainActor () -> @MainActor () -> Bool)? = nil,
              undo: @escaping @MainActor () -> Void) {
        let notice = Notice(text: text, systemImage: systemImage)
        #if targetEnvironment(macCatalyst)
        let offer = Offer(id: notice.id, name: name, isStill: isStill, undo: undo, redo: redo, settled: settled)
        guard collected == nil else { collected?.append(offer); return }
        self.offer = offer
        undone = nil
        show(notice)
        guard isStill == nil else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.duration)
            if self?.offer?.id == notice.id { self?.offer = nil }
        }
        #else
        self.notice = notice
        undoAction = undo
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: "\(text). Undo available.")
        #endif
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.duration)
            if self?.notice?.id == notice.id { self?.dismiss() }
        }
        #endif
    }

    func undo() {
        #if targetEnvironment(macCatalyst)
        let taken = name == nil ? nil : offer
        dismiss()
        taken?.undo()
        if let taken, taken.redo != nil, let settled = taken.settled { undone = (taken, settled()) }
        #else
        let action = undoAction
        dismiss()
        action?()
        #endif
    }

    func dismiss() {
        notice = nil
        undoAction = nil
        #if targetEnvironment(macCatalyst)
        offer = nil
        undone = nil
        #endif
    }
}

extension AppModel {
    /// Offers Undo for a change on iPhone, iPad and Mac. Apple TV shows no
    /// notice (see `UndoCenter`), so there this does nothing.
    /// `value`: what the change left and Undo writes over. Changed again by
    /// anything since, the Mac's Undo is gone. Nil: it can't be told.
    /// `redo`: makes the change again, given that value; without asking a server.
    func offerUndo<Value: Equatable>(_ text: String, as name: String, while value: (@MainActor () -> Value)?,
                                     redo: (@MainActor (Value) -> Void)? = nil,
                                     undo: @escaping @MainActor () -> Void) {
        #if os(iOS)
        guard let value else { return undoCenter.post(text, as: name, undo: undo) }
        let left = value()
        undoCenter.post(text, as: name, isStill: { value() == left }, redo: redo.map { redo in { redo(left) } }, settled: {
            let back = value()
            return { value() == back }
        }, undo: undo)
        #endif
    }

    /// Read marks of one series, kept to take them back.
    struct ReadMark {
        let ref: SeriesRef
        let profile: UUID
        let progress: SeriesProgress?
        let libraryID: String?
        let undo: ReadMarkUndo
    }

    /// Before the marks are made. `ids`: what they mark, when that's more than
    /// the `chapters` they change.
    func readMark(_ kind: ReadMarkUndo.Kind, _ chapters: [Chapter], ids: Set<String>? = nil, of ref: SeriesRef, libraryID: String?) -> ReadMark {
        let profile = activeProfile.id
        return ReadMark(ref: ref, profile: profile, progress: state.progress(ref, profile: profile), libraryID: libraryID,
                        undo: ReadMarkUndo(kind, chapters: chapters, ids: ids, of: ref, in: state, profile: profile))
    }

    private func isStill(_ mark: ReadMark) -> Bool {
        activeProfile.id == mark.profile && mark.undo.isStill(in: state, of: mark.ref, profile: mark.profile)
    }

    /// One Undo for the marks of one or more series. `first` runs at once,
    /// `then` when they're back.
    func offerUndo(_ text: String, of marks: [ReadMark], first: @escaping @MainActor () -> Void = {},
                   then: @escaping @MainActor () async -> Void = {}) {
        guard !Platform.isTV, let kind = marks.first?.undo.kind else { return }
        // A series read on since loses only its own part.
        undoCenter.post(text, as: kind == .read ? "Mark as Read" : "Mark as Unread",
                        isStill: { [weak self] in marks.contains { self?.isStill($0) == true } }) { [weak self] in
            first()
            Task {
                #if targetEnvironment(macCatalyst)
                await self?.takeBack(marks, then: then)
                #else
                for mark in marks { await self?.restoreReadState(mark) }
                #endif
                await then()
            }
        }
    }

    #if targetEnvironment(macCatalyst)
    /// Asks the server first: he may have read on there with another app. What
    /// changed there or here since stays; what a server doesn't answer for can
    /// be tried again.
    private func takeBack(_ marks: [ReadMark], then: @escaping @MainActor () async -> Void) async {
        var waiting: [ReadMark] = [], isBack = false
        defer { undoCenter.undoing = nil }
        for (at, mark) in zip(1..., marks) where isStill(mark) {
            if marks.count > 1 { undoCenter.undoing = "Undoing \(at.formatted()) of \(marks.count.formatted())" }
            if syncsProgress(to: mark.ref.serverID), let client = client(for: mark.ref) {
                guard let detail = try? await client.seriesDetail(mark.ref.seriesID) else { waiting.append(mark); continue }
                guard mark.undo.isStill(on: detail.chapters), isStill(mark) else { continue }
            }
            await restoreReadState(mark)
            isBack = true
        }
        // Locked meanwhile, or someone else reads: it says nothing to them.
        guard !isPickingProfile, activeProfile.id == marks.first?.profile else { return }
        if let first = waiting.first {
            let text = "Not undone: \(state.server(first.ref.serverID)?.name ?? "the server") didn\u{2019}t answer"
            // Another change meanwhile has the Undo.
            if undoCenter.hasOffer { undoCenter.say(text) } else { offerUndo(text, of: waiting, then: then) }
        } else if !isBack {
            undoCenter.say("Not undone: read further since")
        }
    }
    #endif

    /// Undo for a read-state change: local progress (read chapters,
    /// the resume chapter and page) goes back exactly, and on a server this
    /// profile syncs to, each changed chapter gets its earlier read mark
    /// again.
    private func restoreReadState(_ mark: ReadMark) async {
        let chapters = mark.undo.chapters
        update { $0.restoreProgress(mark.ref, mark.progress, profile: mark.profile) }
        if syncsProgress(to: mark.ref.serverID), let client = client(for: mark.ref) {
            let read = chapters.filter(\.isRead)
            let unread = chapters.filter { !$0.isRead }
            if !read.isEmpty { try? await client.markRead(chapters: read, libraryID: mark.libraryID) }
            if !unread.isEmpty { try? await client.markUnread(chapters: unread) }
            // A half-read chapter gets its page back too.
            for chapter in unread where chapter.lastPageRead > 0 {
                try? await client.saveProgress(chapter: chapter, libraryID: mark.libraryID,
                                               page: chapter.lastPageRead, completed: false)
            }
        }
        await refreshUnreadCount(mark.ref)
    }
}
