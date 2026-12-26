import Foundation

/// What a chapter row shows for its download (docs/DOWNLOADS.md §1).
public enum DownloadRowState: Equatable, Sendable {
    /// Not downloaded: the row offers a download button.
    case none
    /// Waiting its turn (also while it waits for room or a network).
    case queued(waitingFor: DownloadState? = nil)
    /// Pages are coming in: a progress ring at `fraction`. Nil for a
    /// one-file download (an EPUB or text book), which has no pages to
    /// count: the ring spins instead.
    case downloading(fraction: Double?)
    case paused
    /// Gave up: the row offers Retry.
    case failed(message: String?)
    /// On the device: a check mark.
    case downloaded

    public init(_ entry: DownloadEntry?) {
        guard let entry else { self = .none; return }
        switch entry.state {
        case .queued: self = .queued()
        case .waitingForSpace, .waitingForNetwork: self = .queued(waitingFor: entry.state)
        case .downloading: self = .downloading(fraction: entry.pageCount == 1 ? nil : entry.fraction)
        case .paused: self = .paused
        case .failed: self = .failed(message: entry.lastError)
        case .complete: self = .downloaded
        }
    }

    /// Whether the row offers Delete Download (anything the device holds
    /// or is fetching) rather than Download.
    public var isOnDevice: Bool { self != .none }

    /// One mark for several chapters (a row of Collection > Updates): what
    /// needs a tap first (failed), then what is under way, and a check only
    /// once all of them are on the device.
    public static func combined(_ states: [DownloadRowState]) -> DownloadRowState {
        if let failed = states.first(where: { if case .failed = $0 { true } else { false } }) { return failed }
        let parts = states.compactMap { state -> Double? in
            if case .downloading(let fraction) = state { fraction ?? 0 } else { nil }
        }
        let done = states.filter { $0 == .downloaded }.count
        if !parts.isEmpty { return .downloading(fraction: (parts.reduce(0, +) + Double(done)) / Double(states.count)) }
        if let queued = states.first(where: { if case .queued = $0 { true } else { false } }) { return queued }
        if states.contains(.paused) { return .paused }
        return done == states.count && done > 0 ? .downloaded : .none
    }

    /// The line a failed download's row shows in place of its details:
    /// "Download failed: The server didn't answer", or just "Download
    /// failed" when there's no reason to give.
    public static func failureLine(_ message: String?) -> String {
        let reason = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return reason.isEmpty ? "Download failed" : "Download failed: \(reason)"
    }

    /// Short words for VoiceOver and UI tests.
    public var accessibilityValue: String {
        switch self {
        case .none: return "not downloaded"
        case .queued(let waiting):
            switch waiting {
            case .waitingForSpace?: return "waiting for space"
            case .waitingForNetwork?: return "waiting for network"
            default: return "queued"
            }
        case .downloading(let fraction?): return "downloading \(Int((fraction * 100).rounded())) percent"
        case .downloading(nil): return "downloading"
        case .paused: return "paused"
        case .failed: return "failed"
        case .downloaded: return "downloaded"
        }
    }
}

public extension DownloadIndex {
    /// `profile`'s downloads of one series, in reading order.
    func entries(of ref: SeriesRef, for profile: UUID) -> [DownloadEntry] {
        entries(for: profile).filter { $0.key.seriesRef == ref }
            .sorted { ($0.chapterNumber, $0.key.chapterID) < ($1.chapterNumber, $1.key.chapterID) }
    }

    /// The series page's line, "12 chapters downloaded · 840 MB", for what
    /// `profile` downloaded completely, and "3 waiting for Wi-Fi" for what
    /// `network` holds up. Nil when there's neither.
    func summaryLine(of ref: SeriesRef, for profile: UUID, network: DownloadNetwork? = nil) -> String? {
        let chapters = entries(of: ref, for: profile)
        let done = chapters.filter { $0.state == .complete }
        var parts: [String] = []
        if !done.isEmpty {
            let noun = done.count == 1 ? "chapter" : "chapters"
            parts.append("\(done.count) \(noun) downloaded · \(DownloadSize.label(done.reduce(0) { $0 + $1.bytes }))")
        }
        let waiting = chapters.filter { $0.state == .waitingForNetwork }.count
        if waiting > 0, let network, network.isOnline { parts.append("\(waiting) waiting for \(network.awaited)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Download sizes as people read them: "840 MB", "1.2 GB", "350 KB"
/// (decimal units, like the iOS storage screen).
public enum DownloadSize {
    public static func label(_ bytes: Int) -> String {
        let b = Double(max(0, bytes))
        if b >= 1_000_000_000 {
            let gb = b / 1_000_000_000
            return gb >= 10 ? "\(Int(gb.rounded())) GB" : String(format: "%.1f GB", gb)
        }
        if b >= 1_000_000 { return "\(Int((b / 1_000_000).rounded())) MB" }
        if b >= 1_000 { return "\(Int((b / 1_000).rounded())) KB" }
        return bytes > 0 ? "1 KB" : "0 KB"
    }
}

/// What the series page's round download button shows
/// (docs/DOWNLOADS.md §1). A tap always opens the choices (John,
/// 2026-12-14); the glyph says whether the next unread chapters
/// (`nextChoice`) are on the device.
public enum SeriesDownloadState: Equatable, Sendable {
    /// Some of the next unread chapters aren't on the device: a download
    /// arrow.
    case ready
    /// Chapters of the series are coming in or about to: a spinner.
    case downloading
    /// The next unread chapters are on the device: a check mark.
    case downloaded
    /// Nothing to fetch (all read, offline, or a download that needs
    /// attention in the rows below): the arrow.
    case idle

    /// The chapters the check mark stands for.
    public static let nextChoice = DownloadChoice.nextUnread(5)

    /// - Parameters:
    ///   - offline: the page shows the saved copy, so nothing can download.
    ///   - downloadable: false for chapters this server can't hand out as
    ///     files (books on some servers).
    public init(detail: SeriesDetail, offline: Bool,
                downloadable: (Chapter) -> Bool = { _ in true },
                rowState: (Chapter) -> DownloadRowState) {
        let states = detail.chapters.map(rowState)
        let nextPicks = Self.nextChoice.chapters(in: detail).filter(downloadable)
        let isActive: (DownloadRowState) -> Bool = {
            switch $0 {
            case .queued(waitingFor: nil), .downloading: return true
            default: return false
            }
        }
        if states.contains(where: isActive) {
            self = .downloading
        } else if !offline, nextPicks.contains(where: { rowState($0) == .none }) {
            self = .ready
        } else if states.contains(.downloaded), states.allSatisfy({ $0 == .downloaded || $0 == .none }),
                  // Offline the step above is skipped: the check only once
                  // the next unread are on the device too.
                  !nextPicks.contains(where: { rowState($0) == .none }) {
            self = .downloaded
        } else {
            self = .idle
        }
    }

    /// For VoiceOver and UI tests.
    public var accessibilityValue: String {
        switch self {
        case .ready: return "not downloaded"
        case .downloading: return "downloading"
        case .downloaded: return "downloaded"
        case .idle: return "nothing to download"
        }
    }
}
