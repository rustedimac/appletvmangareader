import Foundation

/// The Top Shelf's own content rule: no adult or NSFW series, whatever the
/// household's content levels say (John, 2026-12-04: "regardless of the
/// settings, no nsfw stuff should show up"). The Top Shelf is on the TV's
/// Home Screen before anyone picks a profile or types a PIN, so it applies
/// this on top of the profile's own filter and can only be stricter.
///
/// - Genres and tags in `adultTerms` are hidden, as are everything the
///   household Hides or Blurs.
/// - Age ratings above Teen are hidden (Kavita, Komga; Suwayomi rates
///   series from NSFW sources X18+).
/// - It always needs a server answer (`MangaServer.seriesGate(for:)`): a
///   server that can't answer (offline, or no genre data such as plain
///   OPDS) puts nothing on the Top Shelf. Fails closed.
public enum TopShelfSafety {
    /// Genre and tag names treated as adult, matched like any filter name
    /// (case, accents and width ignored).
    public static let adultTerms: Set<String> = [
        "Adult", "Adults Only", "18+", "R18", "R-18", "R18+", "X18+", "NSFW",
        "Hentai", "Ecchi", "Smut", "Erotica", "Erotic", "Eroge", "Porn", "Pornographic",
        "Mature", "Sexual Content", "Sexual Violence", "Nudity", "Lolicon", "Shotacon",
    ]

    /// The highest age rating the Top Shelf shows.
    public static let maxAgeRating: AgeRating = .teen

    /// `base` (the profile's filter for one server) made Top Shelf safe.
    /// `adultCategoryIDs`: the server's libraries or categories marked
    /// Adult (`ContentRules.adultCategories`), hidden here even for a
    /// profile with no limits, so untagged adult books never show.
    public static func filter(_ base: ContentFilter, adultCategoryIDs: Set<String> = []) -> ContentFilter {
        var f = base
        f.hiddenGenres = base.hiddenGenres.union(base.blurredGenres).union(adultTerms)
        f.hiddenTags = base.hiddenTags.union(base.blurredTags).union(adultTerms)
        f.blurredGenres = []
        f.blurredTags = []
        f.maxAgeRating = min(base.maxAgeRating ?? maxAgeRating, maxAgeRating)
        f.ageLimitLevel = .hidden
        f.hiddenCategoryIDs = base.hiddenCategoryIDs.union(base.blurredCategoryIDs).union(adultCategoryIDs)
        f.blurredCategoryIDs = []
        return f
    }
}
