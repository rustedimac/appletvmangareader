import Foundation

/// Whether a collapsible section of a page (the series page's Bookmarks)
/// shows its content or only its header.
public enum SectionDisclosure: String, Codable, CaseIterable, Sendable, Identifiable {
    case expanded
    case collapsed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .expanded: return "Expanded"
        case .collapsed: return "Collapsed"
        }
    }

    public var isCollapsed: Bool { self == .collapsed }

    public var toggled: SectionDisclosure { isCollapsed ? .expanded : .collapsed }
}
