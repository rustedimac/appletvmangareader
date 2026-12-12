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
    /// `profile` downloaded completely. Nil when nothing is.
    func summaryLine(of ref: SeriesRef, for profile: UUID) -> String? {
        let done = entries(of: ref, for: profile).filter { $0.state == .complete }
        guard !done.isEmpty else { return nil }
        let noun = done.count == 1 ? "chapter" : "chapters"
        return "\(done.count) \(noun) downloaded · \(DownloadSize.label(done.reduce(0) { $0 + $1.bytes }))"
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
