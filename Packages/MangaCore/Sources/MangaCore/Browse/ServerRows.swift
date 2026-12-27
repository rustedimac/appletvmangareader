/// The servers in the Mac's sidebar, with their libraries as rows under them
/// when there are several (docs/MAC.md, "Sidebar").
public enum ServerRows {
    /// The library a click on a server opens: the one open last, or its first.
    /// Nil stays on the server: one library has no row, and while a page is open
    /// over the covers (a slow server answers only now) the split view would
    /// close it at a new selection.
    public static func opened(_ libraries: [String], last: String?, isPageOpen: Bool) -> String? {
        guard libraries.count > 1, !isPageOpen else { return nil }
        return libraries.first { $0 == last } ?? libraries[0]
    }

    /// The row above a server's own: the last library of the server before it,
    /// or that server. Nil above the first one.
    public static func above(_ server: Int, libraries: [[String]]) -> (server: Int, library: String?)? {
        guard server > 0 else { return nil }
        let before = libraries[server - 1]
        return (server - 1, before.count > 1 ? before.last : nil)
    }
}
