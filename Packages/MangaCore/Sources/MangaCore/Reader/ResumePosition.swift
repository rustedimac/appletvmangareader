import Foundation

/// Where the reader opens a chapter when no page was asked for.
///
/// Sources, most trusted first:
/// 1. Where this reading session last was in the chapter (it may have been
///    visited earlier, e.g. read forward, then back into it).
/// 2. This profile's saved progress, written on every page change, when it
///    points at this chapter and is at least as new as the server's
///    (`serverReadAt`; nil when the server doesn't say when it was read).
/// 3. The chapter as the server reported it.
///
/// A chapter left finished on its last page opens at the start, so "Read
/// Again" reads it again; one left partway opens on that exact page.
public enum ResumePosition {
    public static func startPage(for chapter: Chapter,
                                 sessionPage: Int? = nil,
                                 local: SeriesProgress?,
                                 serverReadAt: Date? = nil) -> Int {
        if let sessionPage { return max(0, sessionPage) }
        if let local, local.chapterID == chapter.id, serverReadAt.map({ local.lastAtPlace >= $0 }) ?? true {
            let finished = local.readChapterIDs.contains(chapter.id) || chapter.isRead
            if finished, chapter.pageCount > 0, local.page >= chapter.pageCount - 1 { return 0 }
            return max(0, local.page)
        }
        // Marked unread on this Apple TV: the server's page is stale.
        if let local, local.ignoresServerProgress || local.unreadChapterIDs.contains(chapter.id) { return 0 }
        if chapter.isRead { return 0 }
        return max(0, chapter.lastPageRead)
    }

    /// Going on to a chapter from inside the reader (Next Chapter, the end
    /// card): one left partway opens where it was left, an unread or a
    /// finished one on its first page, also when it was finished earlier in
    /// this session (`chapter` can be older than that).
    public static func pageGoingOn(to chapter: Chapter,
                                   sessionPage: Int?,
                                   local: SeriesProgress?,
                                   serverReadAt: Date?) -> Int {
        if chapter.isRead || local?.readChapterIDs.contains(chapter.id) == true { return 0 }
        let page = startPage(for: chapter, sessionPage: sessionPage, local: local, serverReadAt: serverReadAt)
        // Read to its end in this session, in a series that isn't tracked.
        return sessionPage != nil && chapter.pageCount > 0 && page >= chapter.pageCount - 1 ? 0 : page
    }
}
