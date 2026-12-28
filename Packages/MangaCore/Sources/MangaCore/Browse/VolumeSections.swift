import Foundation

/// A series page's chapter list cut into volumes (Group by Volume, John
/// 2026-12-08): "Volume 1", "Volume 2", then the chapters not gathered
/// into a volume yet, the way the files' own volume numbers (`Chapter.volume`)
/// say.
public struct VolumeSection: Identifiable, Equatable, Sendable {
    /// Unique in one list, also when a volume comes back after another one.
    public var id: String
    /// Nil for chapters in no volume.
    public var volume: Double?
    public var chapters: [Chapter]

    /// "Volume 3", "Volume 2.5", or "Other Chapters" for chapters in no
    /// volume.
    public var title: String {
        guard let volume else { return "Other Chapters" }
        return "Volume " + String(format: "%g", volume)
    }

    public var readCount: Int { chapters.filter(\.isRead).count }

    /// The header's trailing line: "4 chapters", "2 of 4 read" once one is
    /// read, "All read" when every one is.
    public var progressLine: String {
        let n = chapters.count
        let read = readCount
        if read == 0 { return n == 1 ? "1 chapter" : "\(n.formatted()) chapters" }
        if read == n { return "All read" }
        return "\(read.formatted()) of \(n.formatted()) read"
    }
}

public enum VolumeSections {
    /// True when grouping says something: some volume holds two or more
    /// chapters. A series whose every file is a whole volume, or whose
    /// files carry no volume, stays one list.
    public static func applies(to chapters: [Chapter]) -> Bool {
        var counts: [Double: Int] = [:]
        for chapter in chapters {
            guard let v = chapter.volume else { continue }
            counts[v, default: 0] += 1
            if counts[v]! > 1 { return true }
        }
        return false
    }

    /// `chapters` (in display order, newest first or oldest first) cut
    /// where the volume changes, so the sections follow the list's own
    /// order. Nil when grouping doesn't apply (`applies(to:)`).
    public static func sections(_ chapters: [Chapter]) -> [VolumeSection]? {
        guard applies(to: chapters) else { return nil }
        var result: [VolumeSection] = []
        for chapter in chapters {
            if let last = result.last, last.volume == chapter.volume {
                result[result.count - 1].chapters.append(chapter)
            } else {
                let key = chapter.volume.map { String(format: "%g", $0) } ?? "none"
                result.append(VolumeSection(id: "volume-\(key)-\(result.count)", volume: chapter.volume,
                                            chapters: [chapter]))
            }
        }
        return result
    }
}

/// Group by Volume for one series: its own choice or the profile's
/// default, and which it is (for "Default (On)" on the series page).
public struct GroupByVolumeChoice: Equatable, Sendable {
    public var isOn: Bool
    public var isOverride: Bool
    public var profileDefault: Bool

    /// The series menu's second line: "On", "Off" or "Default (On)".
    public var detail: String {
        let word = { (on: Bool) in on ? "On" : "Off" }
        return isOverride ? word(isOn) : "Default (\(word(profileDefault)))"
    }
}

public extension BrowsePreferences {
    /// `series`' own Group by Volume, else the default.
    func groupsByVolume(for series: SeriesRef) -> GroupByVolumeChoice {
        if let own = seriesGroupsByVolume[series.storageKey] {
            return GroupByVolumeChoice(isOn: own, isOverride: true, profileDefault: groupsByVolume)
        }
        return GroupByVolumeChoice(isOn: groupsByVolume, isOverride: false, profileDefault: groupsByVolume)
    }

    /// Nil resets the series to the default. A series' own choice stays
    /// its own when the default changes, until it's reset.
    mutating func setGroupsByVolume(_ value: Bool?, for series: SeriesRef) {
        let key = series.storageKey
        seriesGroupsByVolume[key] = value
        while seriesGroupsByVolume.count > Self.seriesSectionLimit,
              let drop = seriesGroupsByVolume.keys.filter({ $0 != key }).min() {
            seriesGroupsByVolume[drop] = nil
        }
    }
}
