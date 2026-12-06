import XCTest
@testable import MangaCore

/// A series keeps only the reader settings changed for it; the rest follow
/// Default Reader Settings live (overlap audit O-01/O-02, John 2026-12-06).
final class ReaderSettingsOverrideTests: XCTestCase {
    private func state() -> (AppState, UUID) {
        let s = AppState.initial()
        return (s, s.profiles[0].id)
    }

    private let ref = SeriesRef(serverID: UUID(uuidString: "5A1D2C3B-AAAA-4E5F-8A9B-00000000000A")!, seriesID: "12")

    func testDefaultChangesReachASeriesThatChangedSomethingElse() {
        var (s, p) = state()
        let old = s.readerSettings(for: ref, profile: p)
        s.recordReaderSettingsChange(from: old, to: old.with(\.background, .white),
                                     base: old, for: ref, profile: p)
        var defaults = s.profileData[p.uuidString]!.defaultReaderSettings
        defaults.tapZones = .kindle
        defaults.picture.tint = .sepia
        s.setDefaultReaderSettings(defaults, profile: p)

        let series = s.readerSettings(for: ref, profile: p)
        XCTAssertEqual(series.background, .white, "the series' own change stays")
        XCTAssertEqual(series.tapZones, .kindle, "a later default change reaches the series")
        XCTAssertEqual(series.picture.tint, .sepia)
        XCTAssertEqual(s.profileData[p.uuidString]?.readerOverrides[ref.storageKey]?.fields.keys.sorted(), ["background"])
    }

    func testOnlyTheChangedPictureSettingIsSaved() {
        var (s, p) = state()
        let old = s.readerSettings(for: ref, profile: p)
        var new = old
        new.picture.tone = .restoreFaded
        s.recordReaderSettingsChange(from: old, to: new, base: old, for: ref, profile: p)
        let override = s.profileData[p.uuidString]?.readerOverrides[ref.storageKey]
        XCTAssertEqual(override?.fields, ["picture": .object(["tone": .string("restoreFaded")])])

        var defaults = s.profileData[p.uuidString]!.defaultReaderSettings
        defaults.picture.color = .grayscale
        s.setDefaultReaderSettings(defaults, profile: p)
        let series = s.readerSettings(for: ref, profile: p)
        XCTAssertEqual(series.picture.tone, .restoreFaded)
        XCTAssertEqual(series.picture.color, .grayscale, "other picture settings follow the default")
    }

    /// Settings the reader got from the library or the PDF rule, or picked
    /// only for this session, aren't saved unless the user changed them.
    func testOnlyWhatTheEditChangedIsRecorded() {
        var (s, p) = state()
        var base = s.readerSettings(for: ref, profile: p)
        base.direction = .leftToRight          // the library's reading direction
        var session = base
        session.lookUpLanguage = "de"          // a pick that stays in the session
        s.recordReaderSettingsChange(from: session, to: session.with(\.cropBorders, true),
                                     base: base, for: ref, profile: p)
        XCTAssertEqual(s.profileData[p.uuidString]?.readerOverrides[ref.storageKey]?.fields, ["cropBorders": .bool(true)])
    }

    func testChangingASettingBackToTheDefaultFollowsTheDefaultAgain() {
        var (s, p) = state()
        let base = s.readerSettings(for: ref, profile: p)
        let cropped = base.with(\.cropBorders, true)
        s.recordReaderSettingsChange(from: base, to: cropped, base: base, for: ref, profile: p)
        s.recordReaderSettingsChange(from: cropped, to: base, base: base, for: ref, profile: p)
        XCTAssertNil(s.profileData[p.uuidString]?.readerOverrides[ref.storageKey], "nothing left of its own")
    }

    func testResetRemovesTheOverride() {
        var (s, p) = state()
        let base = s.readerSettings(for: ref, profile: p)
        s.recordReaderSettingsChange(from: base, to: base.with(\.mode, .webtoon), base: base, for: ref, profile: p)
        XCTAssertTrue(s.hasReaderOverride(for: ref, profile: p))
        s.removeReaderSettings(for: ref, profile: p)
        XCTAssertFalse(s.hasReaderOverride(for: ref, profile: p))
        var defaults = s.profileData[p.uuidString]!.defaultReaderSettings
        defaults.background = .gray
        s.setDefaultReaderSettings(defaults, profile: p)
        XCTAssertEqual(s.readerSettings(for: ref, profile: p), defaults.normalizedPairing)
    }

    func testSeriesSummaryResolverAppliesTheOverrideOnTopOfTheLibraryDefault() {
        var (s, p) = state()
        let series = SeriesSummary(ref: ref, title: "Lantern Harbor", coverURL: nil, format: .pdf)
        let base = s.readerSettings(for: series, profile: p)
        XCTAssertEqual(base.direction, .leftToRight, "PDFs read left to right")
        s.recordReaderSettingsChange(from: base, to: base.with(\.background, .white), for: series, profile: p)
        XCTAssertEqual(s.profileData[p.uuidString]?.readerOverrides[ref.storageKey]?.fields, ["background": .string("white")])
        let after = s.readerSettings(for: series, profile: p)
        XCTAssertEqual(after.direction, .leftToRight)
        XCTAssertEqual(after.background, .white)
    }

    // MARK: Saved copies from earlier builds

    func testFullCopyIsTrimmedToItsDifferences() throws {
        var (s, p) = state()
        var copy = s.profileData[p.uuidString]!.defaultReaderSettings
        copy.background = .gray
        let full = try JSONDecoder().decode(ReaderSettingsOverride.self, from: JSONEncoder().encode(copy))
        XCTAssertTrue(full.isLegacyFullCopy)
        s.profileData[p.uuidString]?.readerOverrides[ref.storageKey] = full
        let before = s.readerSettings(for: ref, profile: p)

        XCTAssertTrue(s.adoptSparseReaderOverrides())
        let trimmed = try XCTUnwrap(s.profileData[p.uuidString]?.readerOverrides[ref.storageKey])
        XCTAssertEqual(trimmed.fields.keys.sorted(), ["background", "direction", "mode"],
                       "mode and direction are kept: they may have come from the library or the PDF rule")
        XCTAssertFalse(trimmed.isLegacyFullCopy)
        XCTAssertEqual(s.readerSettings(for: ref, profile: p), before, "the series reads as it did")
        XCTAssertFalse(s.adoptSparseReaderOverrides(), "runs once")

        var defaults = s.profileData[p.uuidString]!.defaultReaderSettings
        defaults.tapZones = .edge
        s.setDefaultReaderSettings(defaults, profile: p)
        XCTAssertEqual(s.readerSettings(for: ref, profile: p).tapZones, .edge, "default changes reach it now")
    }

    /// Every saved shape: trimming never changes how a series reads.
    func testTrimmingSavedStateKeepsEverySeriesAsItWas() throws {
        for name in SavedFormats.appStateFixtures {
            var (s, _) = try AppStateUpgrade.decode(SavedJSON.load(name))
            var before: [String: ReaderSettings] = [:]
            for (profile, data) in s.profileData {
                for key in data.readerOverrides.keys {
                    before[profile + "/" + key] = s.readerSettings(for: Self.ref(key), profile: UUID(uuidString: profile)!)
                }
            }
            s.adoptSparseReaderOverrides()
            XCTAssertFalse(s.adoptSparseReaderOverrides(), "\(name): nothing left to trim")
            for (id, settings) in before {
                let parts = id.split(separator: "/", maxSplits: 1).map(String.init)
                let profile = UUID(uuidString: parts[0])!
                XCTAssertEqual(s.readerSettings(for: Self.ref(parts[1]), profile: profile), settings, "\(name): \(id)")
            }
        }
    }

    private static func ref(_ storageKey: String) -> SeriesRef {
        let parts = storageKey.split(separator: "|", maxSplits: 1).map(String.init)
        return SeriesRef(serverID: UUID(uuidString: parts[0])!, seriesID: parts[1])
    }

    func testAnUnknownValueCostsOnlyThatSetting() throws {
        let json = #"{"background":"white","future":[1,{"x":null}],"picture":{"tint":"sepia"}}"#
        let override = try JSONDecoder().decode(ReaderSettingsOverride.self, from: Data(json.utf8))
        XCTAssertEqual(override.fields["background"], .string("white"))
        let applied = override.applied(to: .default)
        XCTAssertEqual(applied.background, .white)
        XCTAssertEqual(applied.picture.tint, .sepia)

        let bad = #"{"background":"plaid","cropBorders":true}"#
        let partial = try JSONDecoder().decode(ReaderSettingsOverride.self, from: Data(bad.utf8)).applied(to: .default)
        XCTAssertEqual(partial.background, ReaderSettings.default.background)
        XCTAssertTrue(partial.cropBorders)
    }

    func testNumbersAndBooleansRoundTrip() throws {
        let settings = ReaderSettings(firstPageAlone: false, webtoonWidth: 1, zoomScale: 3)
        let override = ReaderSettingsOverride(differences: settings, from: .default)
        let data = try JSONEncoder().encode(override)
        let back = try JSONDecoder().decode(ReaderSettingsOverride.self, from: data)
        XCTAssertEqual(back, override)
        let applied = back.applied(to: .default)
        XCTAssertFalse(applied.firstPageAlone)
        XCTAssertEqual(applied.webtoonWidth, 1)
        XCTAssertEqual(applied.zoomScale, 3)
    }
}
