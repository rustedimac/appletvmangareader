import XCTest
@testable import MangaCore

final class BookSettingsTests: XCTestCase {
    func testFontSizeSteps() {
        var s = BookSettings(fontSize: BookSettings.fontSizes[0])
        XCTAssertFalse(s.canShrink)
        s = s.larger()
        XCTAssertEqual(s.fontSize, BookSettings.fontSizes[1])
        s = BookSettings(fontSize: 1000)
        XCTAssertFalse(s.canGrow)
        XCTAssertEqual(s.larger().fontSize, BookSettings.fontSizes.last)
        XCTAssertEqual(s.smaller().fontSize, BookSettings.fontSizes[BookSettings.fontSizes.count - 2])
    }

    func testDecodingFillsMissingAndUnknownValues() throws {
        let data = Data(#"{"fontSize":44,"theme":"neon"}"#.utf8)
        let s = try JSONDecoder().decode(BookSettings.self, from: data)
        XCTAssertEqual(s.fontSize, 44)
        XCTAssertEqual(s.theme, .dark)
        XCTAssertEqual(s.columns, BookSettings.default.columns)
    }

    /// Character and Word Spacing: settings saved before they existed, or
    /// with a value a later version removed, read as Normal; set ones
    /// round-trip. Normal adds nothing, and each step adds more.
    func testTextSpacingDecodesAndRoundTrips() throws {
        let old = try JSONDecoder().decode(BookSettings.self, from: Data(#"{"fontSize":44,"justified":false}"#.utf8))
        XCTAssertEqual(old.characterSpacing, .normal)
        XCTAssertEqual(old.wordSpacing, .normal)
        XCTAssertFalse(old.justified)
        let unknown = try JSONDecoder().decode(
            BookSettings.self, from: Data(#"{"characterSpacing":"huge","wordSpacing":"wider"}"#.utf8))
        XCTAssertEqual(unknown.characterSpacing, .normal)
        XCTAssertEqual(unknown.wordSpacing, .wider)

        let set = BookSettings(characterSpacing: .wide, wordSpacing: .wider)
        let back = try JSONDecoder().decode(BookSettings.self, from: JSONEncoder().encode(set))
        XCTAssertEqual(back, set)
        XCTAssertEqual(BookSettings.default.characterSpacing, .normal)
        XCTAssertEqual(BookSettings.default.wordSpacing, .normal)

        XCTAssertEqual(BookTextSpacing.normal.letterEm, 0)
        XCTAssertEqual(BookTextSpacing.normal.wordEm, 0)
        XCTAssertLessThan(BookTextSpacing.wide.letterEm, BookTextSpacing.wider.letterEm)
        XCTAssertLessThan(BookTextSpacing.wide.wordEm, BookTextSpacing.wider.wordEm)
        XCTAssertEqual(BookTextSpacing.allCases.map(\.title), ["Normal", "Wide", "Wider"])
    }

    func testSettingsArePerProfileAndOldStateStillDecodes() throws {
        var state = AppState.initial()
        let profile = try XCTUnwrap(state.activeProfileID)
        XCTAssertEqual(state.bookSettings(profile: profile), .default)
        state.setBookSettings(BookSettings(theme: .sepia, columns: 1), profile: profile)
        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(AppState.self, from: encoded)
        XCTAssertEqual(decoded.bookSettings(profile: profile).theme, .sepia)
        XCTAssertEqual(decoded.bookSettings(profile: UUID()), .default)

        // ProfileData saved before book settings existed.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ProfileData())) as! [String: Any]
        json.removeValue(forKey: "bookSettings")
        XCTAssertNil(try JSONDecoder().decode(ProfileData.self, from: JSONSerialization.data(withJSONObject: json)).bookSettings)
    }

    func testContentFormat() {
        XCTAssertEqual(ContentFormat(kavitaFormat: 1), .images)
        XCTAssertEqual(ContentFormat(kavitaFormat: 3), .epub)
        XCTAssertEqual(ContentFormat(kavitaFormat: 4), .pdf)
        XCTAssertNil(ContentFormat(kavitaFormat: 2))
        XCTAssertNil(ContentFormat(kavitaFormat: nil))
        XCTAssertEqual(ContentFormat(fileExtensionOrMIME: "application/epub+zip"), .epub)
        XCTAssertEqual(ContentFormat(fileExtensionOrMIME: "CBZ"), .images)
        XCTAssertEqual(ContentFormat(fileExtensionOrMIME: "txt"), .text)
        XCTAssertNil(ContentFormat.images.badge)
        XCTAssertEqual(ContentFormat.pdf.badge, "PDF")
        XCTAssertTrue(ContentFormat.epub.isText)
        XCTAssertFalse(ContentFormat.pdf.isText)
    }

    func testChapterWithoutFormatStillDecodes() throws {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        var chapter = Chapter(id: "1", seriesRef: ref, title: "One", number: 1, pageCount: 3)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(chapter)) as! [String: Any]
        json.removeValue(forKey: "format")
        let decoded = try JSONDecoder().decode(Chapter.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.format)
        chapter.format = .epub
        XCTAssertEqual(try JSONDecoder().decode(Chapter.self, from: JSONEncoder().encode(chapter)).format, .epub)
    }
}

final class ChapterReadLabelTests: XCTestCase {
    func testBooksCountParts() {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        var chapter = Chapter(id: "1", seriesRef: ref, title: "Book", number: 1, pageCount: 14, lastPageRead: 4)
        XCTAssertEqual(chapter.readLabel, "Page 5 of 14")
        chapter.format = .epub
        XCTAssertEqual(chapter.readLabel, "Part 5 of 14")
        chapter.isRead = true
        XCTAssertEqual(chapter.readLabel, "Read")
    }
}

// MARK: Fonts per language, text color, language per series

final class BookTypographyTests: XCTestCase {
    func testLanguageTags() {
        XCTAssertEqual(BookScript(languageTag: "ja"), .japanese)
        XCTAssertEqual(BookScript(languageTag: "ko-KR"), .korean)
        XCTAssertEqual(BookScript(languageTag: "zh-TW"), .chineseTraditional)
        XCTAssertEqual(BookScript(languageTag: "zh_Hant_HK"), .chineseTraditional)
        XCTAssertEqual(BookScript(languageTag: "zh-CN"), .chineseSimplified)
        XCTAssertEqual(BookScript(languageTag: "zh"), .chineseSimplified)
        XCTAssertEqual(BookScript(languageTag: "en-US"), .latin)
        XCTAssertNil(BookScript(languageTag: " "))
        XCTAssertNil(BookScript(languageTag: "und"))
    }

    /// Word Spacing only shows for scripts that put spaces between words.
    func testWhichScriptsSpaceWords() {
        XCTAssertTrue(BookScript.latin.spacesWords)
        XCTAssertTrue(BookScript.korean.spacesWords)
        XCTAssertFalse(BookScript.japanese.spacesWords)
        XCTAssertFalse(BookScript.chineseSimplified.spacesWords)
        XCTAssertFalse(BookScript.chineseTraditional.spacesWords)
    }

    func testDetectsScriptFromText() {
        XCTAssertEqual(BookScript.detect(in: "吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。"), .japanese)
        XCTAssertEqual(BookScript.detect(in: "나는 고양이로소이다. 이름은 아직 없다. 어디서 태어났는지 도무지 짐작이 가지 않는다."), .korean)
        XCTAssertEqual(BookScript.detect(in: "我们这个时代的人说话的时候，总是会对过去的事情还有很多想法。他们认为学习很重要。"), .chineseSimplified)
        XCTAssertEqual(BookScript.detect(in: "我們這個時代的人說話的時候，總是會對過去的事情還有很多想法。他們認為學習很重要。"), .chineseTraditional)
        XCTAssertEqual(BookScript.detect(in: "Alice was beginning to get very tired of sitting by her sister on the bank."), .latin)
        // An English page quoting one Japanese name stays Latin.
        XCTAssertEqual(BookScript.detect(in: "The letter was signed 山田 in a careful hand, and nobody in the village could read it."), .latin)
        XCTAssertNil(BookScript.detect(in: "Chapter 1"))
    }

    /// Every font the app ships is in App/Resources/Fonts, and every family
    /// there carries its OFL licence text beside it (docs/CREDITS.md).
    func testBundledFontsShipWithTheirLicences() throws {
        let fonts = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/Resources/Fonts")
        let files = BookTypeface.allBundledFiles
        XCTAssertEqual(files.count, 12)
        for file in files {
            XCTAssertTrue(FileManager.default.fileExists(atPath: fonts.appendingPathComponent(file).path), file)
        }
        let present = try FileManager.default.contentsOfDirectory(atPath: fonts.path)
        let licences = present.filter { $0.hasPrefix("OFL-") && $0.hasSuffix(".txt") }
        XCTAssertEqual(licences.count, 7, "One OFL text per shipped family")
        // Nothing in the folder that the app doesn't use.
        let fontFiles = present.filter { $0.hasSuffix(".ttf") || $0.hasSuffix(".otf") }
        XCTAssertEqual(Set(fontFiles), Set(files))
        // Korean quotes have their own face; other scripts use the body font.
        XCTAssertEqual(BookTypeface.quoteTypeface(for: .korean)?.familyName, "Gowun Batang")
        XCTAssertNil(BookTypeface.quoteTypeface(for: .japanese))
        // A pick saved before the fonts shipped still resolves.
        XCTAssertNotNil(BookTypeface.choice(id: "ko.nanumMyeongjo", for: .korean))
        XCTAssertNotNil(BookTypeface.choice(id: "ja.mincho", for: .japanese))
        // The app's UI fonts are offered too, by family (iPhone and iPad
        // have them; Apple TV doesn't, so its menu leaves them out).
        XCTAssertEqual(BookTypeface.choice(id: "ja.zenKaku", for: .japanese)?.familyName, "Zen Kaku Gothic New")
        XCTAssertEqual(BookTypeface.choice(id: "ko.pretendard", for: .korean)?.familyName, "Pretendard")
    }

    func testEveryScriptHasChoicesAndLatinKeepsOldFont() {
        for script in BookScript.allCases {
            XCTAssertFalse(BookTypeface.choices(for: script).isEmpty, script.rawValue)
            XCTAssertEqual(Set(BookTypeface.choices(for: script).map(\.id)).count, BookTypeface.choices(for: script).count)
        }
        // Saved before fonts per language: Sans Serif still reads Sans Serif.
        let old = BookSettings(font: .sans)
        XCTAssertEqual(old.typefaceID(for: .latin), "sans")
        XCTAssertNil(old.typefaceID(for: .japanese))
        let picked = old.withTypeface("ja.gothic", for: .japanese).withTypeface("serif", for: .latin)
        XCTAssertEqual(picked.typefaceID(for: .japanese), "ja.gothic")
        XCTAssertEqual(picked.font, .serif)
        // A font id from another script is ignored.
        XCTAssertNil(BookSettings(fonts: ["japanese": "serif"]).typefaceID(for: .japanese))
    }

    func testTextColorsArePerThemeAndReadable() {
        for theme in BookTheme.allCases {
            let choices = BookTextColor.choices(for: theme)
            XCTAssertGreaterThanOrEqual(choices.count, 4, theme.rawValue)
            for color in choices {
                XCTAssertGreaterThanOrEqual(BookTextColor.contrast(color.rgb, theme.backgroundRGB), 7, "\(color.id) on \(theme)")
            }
            XCTAssertGreaterThanOrEqual(BookTextColor.contrast(theme.textRGB, theme.backgroundRGB), 7, theme.rawValue)
        }
        var s = BookSettings(theme: .sepia).withTextColor("brown", for: .sepia)
        XCTAssertEqual(s.textColor(for: .sepia)?.id, "brown")
        XCTAssertEqual(s.resolvedTextRGB.0, 0.33, accuracy: 0.001)
        // Dark keeps its own until one is picked for it; brown isn't offered there.
        s.theme = .dark
        XCTAssertNil(s.textColor(for: .dark))
        XCTAssertEqual(s.withTextColor("brown", for: .dark).textColors["dark"], nil)
        // Theme resets.
        XCTAssertNil(s.withTextColor(BookTextColor.themeID, for: .sepia).textColor(for: .sepia))
    }

    func testLanguageIsPerSeriesAndRoundTrips() throws {
        let a = SeriesRef(serverID: UUID(), seriesID: "1")
        let b = SeriesRef(serverID: UUID(), seriesID: "1")
        let s = BookSettings().withLanguage(.korean, for: a).withTextColor("cream", for: .dark).withTypeface("ja.maru", for: .japanese)
        XCTAssertEqual(s.language(for: a), .korean)
        XCTAssertNil(s.language(for: b))
        XCTAssertNil(s.withLanguage(nil, for: a).language(for: a))
        let decoded = try JSONDecoder().decode(BookSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(decoded, s)
    }

    func testDirectionDefaultSeriesAndAutomatic() throws {
        let a = SeriesRef(serverID: UUID(), seriesID: "1")
        let b = SeriesRef(serverID: UUID(), seriesID: "2")
        var s = BookSettings()
        XCTAssertEqual(s.direction(for: a), .leftToRight)
        s.direction = .automatic
        s = s.withDirection(.rightToLeft, for: a)
        XCTAssertEqual(s.direction(for: a), .rightToLeft)
        XCTAssertEqual(s.direction(for: b), .automatic)
        XCTAssertEqual(s.withDirection(nil, for: a).direction(for: a), .automatic)
        XCTAssertEqual(try JSONDecoder().decode(BookSettings.self, from: JSONEncoder().encode(s)), s)

        // Automatic follows the book only when it reads as Japanese.
        XCTAssertEqual(BookDirection.automatic.resolved(progression: .rightToLeft, script: .japanese), .rightToLeft)
        XCTAssertEqual(BookDirection.automatic.resolved(progression: .rightToLeft, script: .latin), .leftToRight)
        XCTAssertEqual(BookDirection.automatic.resolved(progression: .rightToLeft, script: .latin, fixedLayout: true), .rightToLeft)
        XCTAssertEqual(BookDirection.automatic.resolved(progression: nil, script: .japanese), .leftToRight)
        XCTAssertEqual(BookDirection.leftToRight.resolved(progression: .rightToLeft, script: .japanese), .leftToRight)
        XCTAssertEqual(BookDirection.rightToLeft.resolved(progression: nil, script: .latin), .rightToLeft)
    }

    func testWritingDefaultSeriesAndAutomatic() throws {
        let a = SeriesRef(serverID: UUID(), seriesID: "1")
        let b = SeriesRef(serverID: UUID(), seriesID: "2")
        var s = BookSettings()
        XCTAssertEqual(s.writing(for: a), .automatic)
        s.writing = .horizontal
        s = s.withWriting(.vertical, for: a)
        XCTAssertEqual(s.writing(for: a), .vertical)
        XCTAssertEqual(s.writing(for: b), .horizontal)
        XCTAssertEqual(s.withWriting(nil, for: a).writing(for: a), .horizontal)
        XCTAssertEqual(try JSONDecoder().decode(BookSettings.self, from: JSONEncoder().encode(s)), s)

        // Automatic sets vertical only a Japanese section that says so.
        XCTAssertTrue(BookWriting.automatic.isVertical(declared: true, script: .japanese))
        XCTAssertFalse(BookWriting.automatic.isVertical(declared: true, script: .chineseTraditional))
        XCTAssertFalse(BookWriting.automatic.isVertical(declared: false, script: .japanese))
        XCTAssertFalse(BookWriting.horizontal.isVertical(declared: true, script: .japanese))
        XCTAssertTrue(BookWriting.vertical.isVertical(declared: false, script: .latin))
    }

    func testColumnsAutomaticFollowsTheScreenShape() throws {
        let auto = BookSettings()
        XCTAssertEqual(auto.columnsChoice, BookSettings.automaticColumns)
        XCTAssertEqual(auto.columns(width: 1366, height: 1024), 2)
        XCTAssertEqual(auto.columns(width: 1024, height: 1366), 1)
        var s = auto
        s.columns = 2
        XCTAssertEqual(s.columns(width: 1024, height: 1366), 2)
        s.columns = 5
        XCTAssertEqual(s.columnsChoice, 2)
        s.columns = 1
        XCTAssertEqual(s.columns(width: 1366, height: 1024), 1)
        // A saved Two stays Two.
        let saved = try JSONDecoder().decode(BookSettings.self, from: Data(#"{"columns": 2}"#.utf8))
        XCTAssertEqual(saved.columnsChoice, 2)
    }

    /// Automatic (the default) draws the light theme pick while the app is
    /// light and Dark while it's dark; picking a theme fixes it; settings
    /// saved before Automatic keep their theme.
    func testThemeAutomaticFollowsTheAppLook() throws {
        let fresh = BookSettings.default
        XCTAssertTrue(fresh.automaticTheme)
        XCTAssertEqual(fresh.theme(appIsDark: true), .dark)
        XCTAssertEqual(fresh.theme(appIsDark: false), .light)
        XCTAssertEqual(fresh.resolvingTheme(appIsDark: false).theme, .light)

        var sepia = fresh
        sepia.lightTheme = .sepia
        XCTAssertEqual(sepia.resolvingTheme(appIsDark: false).theme, .sepia)
        XCTAssertEqual(sepia.resolvingTheme(appIsDark: true).theme, .dark)
        // Dark isn't a light theme: it's ignored.
        XCTAssertEqual(fresh.withLightTheme(.dark, appIsDark: false).lightTheme, .light)

        var fixed = fresh
        fixed.themeChoice = .sepia
        XCTAssertFalse(fixed.automaticTheme)
        XCTAssertEqual(fixed.theme(appIsDark: true), .sepia)
        XCTAssertEqual(fixed.withAutomaticTheme(appIsDark: true).theme, .dark)

        let saved = try JSONDecoder().decode(BookSettings.self, from: Data(#"{"theme":"light"}"#.utf8))
        XCTAssertFalse(saved.automaticTheme)
        XCTAssertEqual(saved.theme(appIsDark: true), .light)
        let unknown = try JSONDecoder().decode(BookSettings.self,
                                               from: Data(#"{"automaticTheme":true,"lightTheme":"dark"}"#.utf8))
        XCTAssertEqual(unknown.lightTheme, .light)
        let round = try JSONDecoder().decode(BookSettings.self, from: JSONEncoder().encode(sepia))
        XCTAssertEqual(round, sepia)
    }

    /// A series keeps only what it changed; the rest follows the profile's
    /// defaults, and its theme never becomes the profile's.
    func testSeriesStyleIsSparseOverTheDefaults() throws {
        let a = SeriesRef(serverID: UUID(), seriesID: "1")
        let b = SeriesRef(serverID: UUID(), seriesID: "2")
        var s = BookSettings().withSeriesStyle(\.theme, .gray, for: a).withSeriesStyle(\.margins, .wide, for: a)
        XCTAssertEqual(s.resolved(for: a, appIsDark: false).theme, .gray)
        XCTAssertEqual(s.resolved(for: b, appIsDark: false).theme, .light)
        XCTAssertTrue(s.automaticTheme)
        // A later default reaches the series where it has no value of its own.
        s.boldText = true
        s.margins = .narrow
        XCTAssertTrue(s.resolved(for: a, appIsDark: true).boldText)
        XCTAssertEqual(s.resolved(for: a, appIsDark: true).margins, .wide)
        XCTAssertEqual(s.resolved(for: b, appIsDark: true).margins, .narrow)
        // Automatic for one series while the default is a fixed theme.
        s.themeChoice = .sepia
        s.darkTheme = .black
        s = s.withSeriesStyle(\.theme, .automatic, for: a)
        XCTAssertEqual(s.resolved(for: a, appIsDark: true).theme, .black)
        XCTAssertEqual(s.resolved(for: b, appIsDark: true).theme, .sepia)
        XCTAssertEqual(try JSONDecoder().decode(BookSettings.self, from: JSONEncoder().encode(s)), s)
        // Back to the defaults, nothing is left behind.
        s = s.withSeriesStyle(\.theme, nil, for: a).withSeriesStyle(\.margins, nil, for: a)
        XCTAssertTrue(s.seriesStyles.isEmpty)
        // All of them at once, and only that series'.
        let own = s.withSeriesStyle(\.boldText, true, for: a).withDirection(.rightToLeft, for: a).withWriting(.vertical, for: a)
            .withSeriesStyle(\.margins, .wide, for: b)
        XCTAssertEqual(own.withoutSeriesStyle(for: a), s.withSeriesStyle(\.margins, .wide, for: b))
    }

    func testPicturesDimOnlyOnDark() throws {
        var s = BookSettings()
        XCTAssertEqual(s.pictureBrightness, 1)
        s.dimsPictures = true
        XCTAssertEqual(s.pictureBrightness, 0.8)
        s.theme = .black
        XCTAssertEqual(s.pictureBrightness, 0.8)
        s.theme = .sepia
        XCTAssertEqual(s.pictureBrightness, 1)
        s.theme = .dark
        s.dimsPictures = false
        XCTAssertEqual(s.pictureBrightness, 1)
        XCTAssertFalse(try JSONDecoder().decode(BookSettings.self, from: Data("{}".utf8)).dimsPictures)
        // The old default-on value is left behind; a pick under the new key stays.
        XCTAssertFalse(try JSONDecoder().decode(BookSettings.self, from: Data(#"{"dimsPictures":true}"#.utf8)).dimsPictures)
        XCTAssertTrue(try JSONDecoder().decode(BookSettings.self, from: Data(#"{"dimsPicturesOnDark":true}"#.utf8)).dimsPictures)
    }

    func testBookTimeLeftCountsUnlaidSectionsAsTheAverage() {
        // On screen 2 of 10 in section 0 of 4; section 1 has 6, 2 and 3 unknown (avg 8).
        XCTAssertEqual(TimeLeft.bookScreensLeft(section: 0, page: 1, pageCounts: [0: 10, 1: 6], sectionCount: 4), 8 + 6 + 8 + 8)
        XCTAssertEqual(TimeLeft.bookScreensLeft(section: 1, page: 5, pageCounts: [0: 10, 1: 6], sectionCount: 2), 0)
        XCTAssertNil(TimeLeft.bookScreensLeft(section: 0, page: 0, pageCounts: [:], sectionCount: 3))
        var pace = ReadingPaceBook()
        for _ in 0..<5 { pace.add(seconds: 20, pages: 1, series: "book|s", bucket: ReadingPaceBook.bookBucket, now: 0) }
        XCTAssertEqual(pace.secondsPerPage(series: "book|s", bucket: ReadingPaceBook.bookBucket), 20)
        XCTAssertNil(pace.secondsPerPage(series: "other", mode: .paged), "Books don't teach the manga pace")
    }

    func testEPUBDeclaredLanguage() {
        let opf = Data("""
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/">
          <metadata><dc:title>猫</dc:title><dc:language> ja </dc:language><dc:language>en</dc:language></metadata>
          <manifest/><spine/>
        </package>
        """.utf8)
        XCTAssertEqual(OPFDocument(opf).language, "ja")
        XCTAssertEqual(OPFDocument(opf).title, "猫")
    }
}
