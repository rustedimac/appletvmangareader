import SwiftUI
import UIKit
import MangaCore

/// A chapter row's download state, drawn on one ring so every state lines
/// up the same (docs/DOWNLOADS.md §1): a download arrow, a dashed ring
/// while queued, the progress ring with a stop square (a spinning arc for
/// a one-file book, the still dashed ring under Reduce Motion), a check
/// when it's on the device, a red retry arrow when it failed.
struct DownloadStatusGlyph: View {
    enum Style {
        /// Series page: tapping a running download stops (deletes) it.
        case chapter
        /// Downloads screen queue: tapping pauses, and resumes a paused one.
        case queue
    }

    let state: DownloadRowState
    var style: Style = .chapter
    /// The ring's diameter: the size of the leading read mark's glyph, so
    /// both ends of the row weigh the same.
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var line: CGFloat = 1.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ring
            Image(panelName: symbol)
                .font(.system(size: diameter * 0.45, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var ring: some View {
        switch state {
        case .downloading(let fraction?):
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: line)
            Circle()
                .trim(from: 0, to: max(0.02, fraction))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: fraction)
        case .downloading(nil) where reduceMotion:
            // One file, Reduce Motion: the still queued ring.
            Circle().stroke(Color.secondary, style: StrokeStyle(lineWidth: line, dash: [2.5, 2.5]))
        case .downloading(nil):
            // One file (a book) has no pages to count: a quarter arc goes
            // round the same track, once a second.
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: line)
            TimelineView(.animation) { context in
                let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                Circle()
                    .trim(from: 0, to: 0.25)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(turn * 360 - 90))
            }
        case .queued:
            Circle().stroke(Color.secondary, style: StrokeStyle(lineWidth: line, dash: [2.5, 2.5]))
        default:
            Circle().stroke(color, lineWidth: line)
        }
    }

    private var symbol: String {
        switch state {
        case .none: return "arrow.down"
        case .queued, .downloading: return style == .queue ? "pause.fill" : "stop.fill"
        case .paused: return style == .queue ? "play.fill" : "pause.fill"
        case .failed: return "arrow.clockwise"
        case .downloaded: return "checkmark"
        }
    }

    private var color: Color {
        switch state {
        case .downloading(nil) where reduceMotion: return .secondary
        case .none, .downloading: return .accentColor
        case .failed: return AppColor.errorText
        case .queued, .paused, .downloaded: return .secondary
        }
    }
}

/// The download control at a row's trailing edge: a chapter, or a series'
/// new chapters in Collection > Updates. Tapping it
/// downloads, stops a queued or running download, or retries a failed
/// one. A downloaded chapter shows the check as plain art: it does
/// nothing, so it isn't a button (Delete Download is in the row's menus).
struct ChapterDownloadButton: View {
    /// What it downloads, for VoiceOver.
    let title: String
    let identifier: String
    let state: DownloadRowState
    let download: () -> Void
    let delete: () -> Void
    let retry: () -> Void
    /// The touch target's width, from the row's trailing end inward
    /// (`RowCardMetrics.trailingTarget`), the row's full height; the glyph
    /// sits `RowCardMetrics.inset` in from the target's trailing edge. The
    /// Mac: only the circle.
    var target: CGFloat

    var body: some View {
        Group {
            if state == .downloaded, Platform.isMac {
                // No circle: it isn't a button.
                Image(panelName: "checkmark").imageScale(.small).foregroundStyle(.secondary)
                    .frame(width: Size.icon, height: Size.icon)
                    .padding(.trailing, RowCardMetrics.inset)
                    .frame(width: target, alignment: .trailing)
                    .contentShape(Rectangle())
                    .help("Downloaded")
                    .accessibilityElement()
                    .accessibilityLabel("Downloaded")
            } else if state == .downloaded {
                glyph
                    .accessibilityElement()
                    .accessibilityLabel("Downloaded")
            } else {
                Button(action: act) { glyph.hoverFill(Circle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
            }
        }
        .accessibilityValue(state.accessibilityValue)
        .accessibilityIdentifier(identifier)
    }

    private var glyph: some View {
        DownloadStatusGlyph(state: state)
            // The largest size that still fits the icon's frame: past it,
            // the ring runs into the edge of the screen.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: Size.icon, height: Size.icon)
            .padding(.trailing, RowCardMetrics.inset)
            .frame(width: target, alignment: .trailing)
            .frame(maxHeight: Platform.isMac ? nil : .infinity)
            // A plain button takes taps only on its pixels otherwise.
            .contentShape(Platform.isMac ? AnyShape(Circle()) : AnyShape(Rectangle()))
    }

    private func act() {
        switch state {
        case .none: download()
        case .failed, .paused: retry()
        case .queued, .downloading: delete()
        case .downloaded: break
        }
    }

    private var label: String {
        switch state {
        case .none: return "Download \(title)"
        case .queued, .downloading: return "Stop Downloading \(title)"
        case .failed: return "Retry Download of \(title)"
        case .paused: return "Resume Download of \(title)"
        case .downloaded: return "Downloaded"
        }
    }
}

/// The series page's round download button beside Continue, like Apple
/// Music's: a circle as tall as the button, with a download arrow, a
/// spinner while chapters come in, or a check once they're on the device
/// (John, 2026-12-04).
struct SeriesDownloadGlyph: View {
    let state: SeriesDownloadState

    var body: some View {
        ZStack {
            Circle().fill(.tint.opacity(0.16))
            switch state {
            case .downloading:
                ProgressView()
            case .downloaded:
                Image(panelName: "checkmark")
            case .ready, .idle:
                Image(panelName: "arrow.down")
            }
        }
        .font(AppFont.ui(.body, weight: .semibold))
        .foregroundStyle(.tint)
        .frame(width: Size.minTarget, height: Size.minTarget)
        .hoverFill(Circle())
        .contentShape(Circle())
        .accessibilityHidden(true)
    }
}

/// The line under the Chapters header: "12 chapters downloaded · 840 MB",
/// and "Offline" while the page shows the saved copy.
struct SeriesDownloadsLine: View {
    let summary: String?
    let isOffline: Bool

    var body: some View {
        if summary != nil || isOffline {
            HStack(spacing: Space.xs) {
                if isOffline {
                    Image(panelName: "wifi.slash").imageScale(.small)
                    Text(summary.map { "Offline · \($0)" } ?? "Offline")
                } else if let summary {
                    Text(summary)
                }
            }
            .font(AppFont.ui(.footnote))
            .foregroundStyle(.secondary)
            .lineLimit(2) // full-text: long-press menu
            .padding(.horizontal, RowCardMetrics.inset)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("series.downloads")
            .fullTextMenu(isOffline ? (summary.map { "Offline · \($0)" } ?? "Offline") : summary)
        }
    }
}

/// What a chapter row on the series page needs for its download control
/// and menu items; nil where downloads don't exist.
struct ChapterDownloadContext {
    var state: DownloadRowState
    /// A guest, a text book, or the page is the offline copy: no Download.
    var canDownload: Bool
    /// False for a chapter that isn't downloaded while the page shows the
    /// saved copy: it can't open.
    var isAvailable: Bool
    var download: () -> Void
    var delete: () -> Void
    var retry: () -> Void
    /// Share Book… for an EPUB or PDF the server hands out whole; nil
    /// where there's no book file to share.
    var shareBook: (() -> Void)? = nil
    /// Delete Book for a book in Books (`BooksLibrary`), which asks first;
    /// nil everywhere else.
    var deleteBook: (() -> Void)? = nil
}

private struct ChapterDownloadKey: EnvironmentKey {
    static let defaultValue: ChapterDownloadContext? = nil
}

extension EnvironmentValues {
    var chapterDownload: ChapterDownloadContext? {
        get { self[ChapterDownloadKey.self] }
        set { self[ChapterDownloadKey.self] = newValue }
    }
}
