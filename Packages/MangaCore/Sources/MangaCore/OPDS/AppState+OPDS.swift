import Foundation

extension AppState {
    /// The section and series ids `profile` has something saved under on an OPDS server, the ones a listing takes
    /// first (`OPDSClient.savedIDs`): the series read last, and the section with the strictest level.
    public func savedIDs(server: UUID, profile: UUID) -> [String] { [] }

    /// The chapter ids saved under one series, the one being read first.
    public func savedChapterIDs(_ series: SeriesRef, profile: UUID) -> [String] { [] }
}
