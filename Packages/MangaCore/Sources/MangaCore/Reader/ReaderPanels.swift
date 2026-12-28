/// The Mac's panels beside the page in a reading window.
public enum ReaderPanel: String, CaseIterable, Sendable {
    case contents, options

    /// The usual width, and how far it can be dragged.
    public var width: Double { self == .contents ? 220 : 280 }
    var range: ClosedRange<Double> { self == .contents ? 200...360 : 260...400 }

    /// What the page keeps, at least. With less, a panel opens as a popover.
    static let pageMinimum = 480.0

    /// The ones of `open` (the one opened last at the end) with room beside the
    /// page of a window this wide. The newer one goes first.
    public static func beside(_ open: [ReaderPanel], width: Double) -> [ReaderPanel] {
        var room = width - pageMinimum
        return open.reversed().filter { panel in
            guard panel.width <= room else { return false }
            room -= panel.width
            return true
        }.reversed()
    }

    /// How wide `panels` stand beside the page. The newer one gets the room first,
    /// the older one keeps its usual width.
    public static func widths(_ panels: [ReaderPanel], window: Double, wanted: (ReaderPanel) -> Double) -> [ReaderPanel: Double] {
        var shown: [ReaderPanel: Double] = [:]
        for panel in panels.reversed() {
            let others = panels.filter { $0 != panel }.reduce(0) { $0 + (shown[$1] ?? min(wanted($1), $1.width)) }
            shown[panel] = panel.width(wanted: wanted(panel), others: others, window: window)
        }
        return shown
    }

    /// One panel's while it's dragged, the `others` as wide as they stand.
    public func width(wanted: Double, others: Double, window: Double) -> Double {
        max(range.lowerBound, min(wanted, range.upperBound, window - Self.pageMinimum - others))
    }
}
