/// How many covers of at least a size stand side by side, and the way back. They
/// grow to fill the row, so only another number of columns looks different.
public struct CoverColumns: Sendable {
    public let width: Double
    public let gap: Double

    public init(width: Double, gap: Double) { (self.width, self.gap) = (width, gap) }

    public func count(size: Double) -> Int { max(1, Int((width + gap) / (size + gap))) }

    /// How wide each is drawn.
    public func width(_ columns: Int) -> Double { (width - Double(columns - 1) * gap) / Double(columns) }

    /// The size for one column fewer (`by` -1: bigger covers) or more; nil past
    /// the end of `range`.
    public func size(from size: Double, by step: Int, in range: ClosedRange<Double>) -> Double? {
        let now = count(size: size), wanted = now + step
        guard wanted >= 1 else { return nil }
        // Just under the size that fills the row, or rounding loses a column.
        let new = min(max((width + gap) / Double(wanted) - gap - 0.01, range.lowerBound), range.upperBound)
        return count(size: new) == wanted ? new : nil
    }
}
