import Foundation

/// Apple TV paged reader, the page timer's border (John, 2026-12-08): in
/// the last seconds before the page timer turns the page, a border around
/// the screen fades in, from clear to 90% opacity, in the colour picked
/// here. Seen out of the corner of the eye, it says how much time is left
/// without looking at the ring; Play/Pause stops the timer and the border
/// goes with it.
public enum PageTimerBorder: String, Codable, CaseIterable, Sendable, Identifiable {
    case off
    case red
    case orange
    case yellow
    case green
    case blue
    case purple
    case white

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .white: return "White"
        }
    }

    /// Seconds before the page turns that the border starts to show.
    public static let leadTime: Double = 5
    /// How opaque the border is at the moment the page turns.
    public static let maxOpacity: Double = 0.9

    /// The border's opacity with `remaining` seconds to the page turn:
    /// clear until `leadTime`, then rising evenly to `maxOpacity`. Clear
    /// while the timer is paused (infinite time left).
    public static func opacity(remaining: Double) -> Double {
        guard remaining.isFinite, remaining < leadTime else { return 0 }
        let t = (leadTime - max(0, remaining)) / leadTime
        return min(maxOpacity, max(0, t * maxOpacity))
    }
}
