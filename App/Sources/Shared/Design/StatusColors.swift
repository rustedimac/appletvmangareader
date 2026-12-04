import SwiftUI
import UIKit

/// Colors for status words and status symbols: "Not signed in", "Can't
/// connect", an error under a form, a failed download, a test that passed.
///
/// The system's orange, red and green are made for a dark ground: on a
/// light page orange text is about 2:1 and green about 2:1, unreadable
/// (seen on Apple TV and iPhone in Light, 2026-12-04). So each has a
/// darker value in Light, at least 4.5:1 on white, on the grouped grey
/// (#F2F2F7) and on Apple TV's light page (0.90 white). Dark keeps the
/// system colors, as before.
///
/// Light values follow the app color tokens in progress
/// (design/colors/tokens.json, not final): warnings are a yellow-brown,
/// not orange. Use these for status text and symbols only; a filled
/// shape with white text on it (a swipe action, a badge) keeps the system
/// color.
enum StatusColor {
    /// Something to fix: "Not signed in", "Can't connect", a failed
    /// download, a field at its character limit. 5.9 / 5.3 / 4.8:1.
    static let warning = Color(light: UIColor(red: 0x8A / 255, green: 0x5A / 255, blue: 0x00 / 255, alpha: 1),
                               dark: .systemOrange)
    /// Something went wrong: a wrong PIN, a save that failed. 6.4 / 5.7 / 5.1:1.
    static let error = Color(light: UIColor(red: 0xC2 / 255, green: 0x00 / 255, blue: 0x12 / 255, alpha: 1),
                             dark: .systemRed)
    /// Something worked: a connection test, a chapter that's read. 6.2 / 5.5 / 5.0:1.
    static let success = Color(light: UIColor(red: 0x17 / 255, green: 0x70 / 255, blue: 0x2F / 255, alpha: 1),
                               dark: .systemGreen)
}
