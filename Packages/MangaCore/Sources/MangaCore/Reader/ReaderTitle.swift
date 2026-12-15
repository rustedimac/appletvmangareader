import Foundation

/// The reader's top bar on iPhone and iPad: the series on the first line,
/// the chapter on the second (John, 2026-12-14: "the title of the series
/// should be the top row, and chapter number-chapter title in the second
/// row"), the time left after the chapter.
public enum ReaderTitle {
    /// The second line: the chapter's number and its title.
    ///
    /// - A title that already carries the number stays as it is
    ///   ("Chapter 45", "Ch. 12 - The Pier", "第41話", "Vol. 2 Ch. 14").
    /// - A title without it gets the number in front, the way the app names
    ///   a Kavita chapter with a title: "Chapter 12: The Pier".
    /// - No title: "Chapter 12".
    /// - No number from the server: the title as it is.
    public static func chapterLine(_ chapter: Chapter) -> String {
        let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = chapter.chapterNumber, number.isFinite, number >= 0, number < 1_000_000 else { return title }
        let n = OnDeckLabel.format(number)
        if title.isEmpty { return "Chapter \(n)" }
        if contains(number: n, in: title) { return title }
        return "Chapter \(n): \(title)"
    }

    /// Whether `title` has the number `n` ("12", "10.5") as a number of its
    /// own: "Chapter 12", "Ch.12", "#012" and "第１２話" do; "Chapter 120",
    /// "Chapter 112" and "Chapter 3.12" don't.
    static func contains(number n: String, in title: String) -> Bool {
        let pattern = "(?<![0-9])(?<![0-9]\\.)0*" + NSRegularExpression.escapedPattern(for: n) + "(?![0-9]|\\.[0-9])"
        return asciiDigits(title).range(of: pattern, options: .regularExpression) != nil
    }

    /// Full-width digits (０–９, common in Japanese titles) as ASCII ones.
    private static func asciiDigits(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0xFF10...0xFF19).contains(scalar.value), let ascii = Unicode.Scalar(scalar.value - 0xFF10 + 0x30) {
                scalars.append(ascii)
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }
}
