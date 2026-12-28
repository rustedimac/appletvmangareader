import Foundation

/// How long a line of a book reads well: about 70 letters. Past 75 the eye
/// loses its place on the way to the next line.
public enum BookLineLength {
    public static let letters = 70.0
    /// Japanese, Chinese and Korean letters are as wide as they are tall.
    public static let fullWidthLetters = 40.0

    /// Letters as often as English has them, to measure an average one.
    public static let sample = "It was the best of times, it was the worst of times, it was the age of wisdom, it was the age of foolishness"

    /// The Margins setting still counts in a wide window.
    public static func share(_ margins: BookMargins) -> Double {
        switch margins {
        case .narrow: 80 / letters
        case .normal: 1
        case .wide: 60 / letters
        }
    }

    /// Under about 45 letters a justified line has holes between its words.
    public static func isJustified(column: Double, line: Double) -> Bool { column >= line * 45 / letters }
}
