/// The servers in the Mac's sidebar, with their libraries as rows under them
/// when there are several (docs/MAC.md, "Sidebar").
public enum ServerRows {
    /// The row above a server's own: the last library of the server before it,
    /// or that server. Nil above the first one.
    public static func above(_ server: Int, libraries: [[String]]) -> (server: Int, library: String?)? {
        guard server > 0 else { return nil }
        let before = libraries[server - 1]
        return (server - 1, before.count > 1 ? before.last : nil)
    }
}
