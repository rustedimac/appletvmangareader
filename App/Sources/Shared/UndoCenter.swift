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

    private(set) var notice: Notice? {
        didSet {
            #if targetEnvironment(macCatalyst)
            UIMenuSystem.main.setNeedsRebuild() // Edit > Undo (`SyncAppDelegate`)
            #endif
        }
    }
    /// The notice's height as `UndoBar` draws it, for what makes room.
    var barHeight: CGFloat = 0
    @ObservationIgnored private var undoAction: (@MainActor () -> Void)?

    /// Long enough to read and reach (6 s); UI tests get longer, since
    /// finding the button can take a few seconds on a CI simulator.
    static let duration: Duration = ProcessInfo.processInfo.arguments.contains("-uiTesting")
        ? .seconds(20) : .seconds(6)

    #if targetEnvironment(macCatalyst)
    /// The Undos of the changes made in `asOne`.
    @ObservationIgnored private var collected: [@MainActor () -> Void]?

    /// Several changes that each offer Undo, with one for all of them.
    func asOne(_ text: String, _ changes: () -> Void) {
        collected = []
        changes()
        let all = collected ?? []
        collected = nil
        if !all.isEmpty { post(text) { all.reversed().forEach { $0() } } }
    }
    #endif

    func post(_ text: String, systemImage: String = "arrow.uturn.backward",
              undo: @escaping @MainActor () -> Void) {
        #if targetEnvironment(macCatalyst)
        guard collected == nil else { collected?.append(undo); return }
        #endif
        let notice = Notice(text: text, systemImage: systemImage)
        self.notice = notice
        undoAction = undo
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: "\(text). Undo available.")
        #endif
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.duration)
            if self?.notice?.id == notice.id { self?.dismiss() }
        }
    }

    func undo() {
        let action = undoAction
        dismiss()
        action?()
    }

    func dismiss() {
        notice = nil
        undoAction = nil
    }
}

extension AppModel {
    /// Offers Undo for a change on iPhone and iPad. Apple TV shows no
    /// notice (see `UndoCenter`), so there this does nothing.
    func offerUndo(_ text: String, undo: @escaping @MainActor () -> Void) {
        #if os(iOS)
        undoCenter.post(text, undo: undo)
        #endif
    }

    /// A series' local progress for this profile, kept to put it back.
    struct ProgressSnapshot {
        let ref: SeriesRef
        let profile: UUID
        let progress: SeriesProgress?
    }

    func progressSnapshot(_ ref: SeriesRef) -> ProgressSnapshot {
        ProgressSnapshot(ref: ref, profile: activeProfile.id, progress: state.progress(ref, profile: activeProfile.id))
    }

    /// Undo for a bulk read-state change: local progress (read chapters,
    /// the resume chapter and page) goes back exactly, and on a server this
    /// profile syncs to, each changed chapter gets its earlier read mark
    /// again. `chapters` are the changed chapters as they were before.
    func restoreReadState(_ snapshot: ProgressSnapshot, chapters: [Chapter], libraryID: String?) async {
        update { $0.restoreProgress(snapshot.ref, snapshot.progress, profile: snapshot.profile) }
        if syncsProgress(to: snapshot.ref.serverID), let client = client(for: snapshot.ref) {
            let read = chapters.filter(\.isRead)
            let unread = chapters.filter { !$0.isRead }
            if !read.isEmpty { try? await client.markRead(chapters: read, libraryID: libraryID) }
            if !unread.isEmpty { try? await client.markUnread(chapters: unread) }
            // A half-read chapter gets its page back too.
            for chapter in unread where chapter.lastPageRead > 0 {
                try? await client.saveProgress(chapter: chapter, libraryID: libraryID,
                                               page: chapter.lastPageRead, completed: false)
            }
        }
        await refreshUnreadCount(snapshot.ref)
    }
}
