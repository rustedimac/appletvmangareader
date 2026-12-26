# Credits register

Lives in the repo so every PR can update it (copy started in project files plan/credits.md, 2026-12-05).

Every third-party piece the app uses that needs credit, and where that credit must appear. Started 2026-12-05 (John: "credit everything that needs to be credited, not just the dictionary... keep track of them now"). Checked against `main` at 23d54a19. Not legal advice.

**Rule for every PR:** anything new that comes from someone else (code, data, dictionary, font, icon set, image, sample book, API) gets a row here in the same PR that adds it, with its licence and where the credit goes. Never add GPL/AGPL/LGPL code or anything whose licence isn't clear.

## Where credit can go

| Place | What it is | Exists? |
|---|---|---|
| **A. Acknowledgements screen** | Settings > About > Acknowledgements (`AcknowledgementsView`), from the "Acknowledgements screen" section below via `tools/check_credits.py` | Yes |
| B. Dictionary Sources | Settings > Default Reader Settings > All Readers > Japanese Look Up > Dictionary Sources (`LookupSourcesView`; its Files section takes each download's licence and credit line from `tools/learner-dict/index.py`) | Yes |
| C. Free Library credits | Settings > Free Library > Credits (`FreeLibrarySettingsView`) | Yes |
| D. Dictionary NOTICE | `NOTICE.md` published with every dictionary release | Yes |
| E. App Store description | Kept in the private repo `rustedimac/ato-reader-marketing` (`docs/features/store-intro.md`; credit lines in `docs/features/store-credits.md`, rendered as "Credits" at the end of the App Store summary) | Yes |
| F. Marketing website | `website/index.html` footer in the private repo `rustedimac/ato-reader-marketing` (fonts, Sōseki line, dictionary credits, "not affiliated") | Yes |
| G. Repo docs | `docs/LOOKUP.md`, `docs/FOLDERS.md`, licence files next to vendored code | Yes |

## Register

| Item | Used for | Licence | What it asks | Credit at | On screen | Status |
|---|---|---|---|---|---|---|
| JMdict, KANJIDIC2 (EDRDG), via jmdict-simplified | Look Up dictionary (+ 8 meaning languages); test copies in `tools/learner-dict/testdata/` and `Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/` (each with its NOTICE.md) | CC BY-SA 4.0 + EDRDG licence | Separate credit screen in the app; links to licence and project pages; credit in docs **and publicity material**; monthly updates; derived data stays CC BY-SA | B, D, E, F, G; A | Yes | Done |
| KanjiVG stroke order (© Ulrich Apel) | Stroke order on the Look Up kanji page, from its own download `learner-strokes.sqlite.gz` built by `tools/learner-dict/build.py`; never built into the app. Test inputs are made-up drawings, not KanjiVG's | CC BY-SA 3.0 | Credit Ulrich Apel and KanjiVG with the licence; share-alike applies to the data (the stroke file keeps CC BY-SA 3.0), not to the app's code; no technical measures that restrict the file (it is a plain download) | Under every drawing on the kanji page, B (Dictionary Sources), D (NOTICE.md), G (`docs/LOOKUP.md`); A | Yes | Done |
| 한국어기초사전 (Basic Korean Dictionary, KRDict), National Institute of Korean Language | Korean meanings for Japanese words in Look Up (`learner-gloss-kor.sqlite.gz`), Vietnamese, Thai, Indonesian, Mongolian and Arabic meanings through its Korean words (`learner-gloss-vie/tha/ind/mon/ara`), and the Korean dictionary files `learner-ko*.sqlite.gz` that Look Up reads on Korean pages, all downloads built by `tools/learner-dict/build.py --krdict` (never built into the app); test copy `tools/learner-dict/testdata/krdict.json` (12 entries) | CC BY-SA 2.0 KR (site policy for all text; its pictures, sound and pronunciation files have their own terms and are not used) | Credit the author (National Institute of Korean Language); changed versions keep the same licence (the Korean file keeps CC BY-SA 2.0 KR) | B (Dictionary Sources), D (NOTICE.md), G (`docs/LOOKUP.md`); A | Yes | Done |
| Chinese Wiktionary (維基詞典) contributors, via Kaikki.org (wiktextract) | Chinese meanings for Japanese words in Look Up (`learner-gloss-zho.sqlite.gz`), a download built by `tools/learner-dict/build.py --zhwikt` from Wiktionary's Japanese entries (never built into the app); no test copy (the builder's self-test uses made-up rows) | CC BY-SA 4.0 (Wiktionary text is also GFDL; the file uses CC BY-SA 4.0) | Credit the Wiktionary contributors with a link and the licence; changed versions keep the same licence | B (Dictionary Sources), D (NOTICE.md), G (`docs/LOOKUP.md`); A | Yes | Done |
| Kanjium pitch accents (Uros O.) | Pitch pattern on word cards; same test copies as the row above | CC BY-SA 4.0 | Its exact credit sentence on an About page **and in the App Store description** | B, D, E, F | Yes | Done |
| JLPT lists (Jonathan Waller; prepared by stephenmk) | JLPT levels, future level estimate; same test copies as above | CC BY / CC BY-SA 4.0 | Credit both | B, D, E, F | Yes | Done |
| libarchive 3.8.1 (Tim Kientzle and others) | CBR/RAR, CB7 | BSD 2-clause | Copyright notice and licence text shipped with the app | G (`Sources/CArchive/COPYING`); A | Yes | Done |
| liblzma, XZ Utils 5.8.5 | LZMA in CB7/7z | 0BSD | Nothing required; credit is good manners | G; A | Yes | OK |
| zlib (system library) | Archives | Apple system library | Nothing | — | No | OK |
| Pepper&Carrot (David Revoy) | Free Library series, reader tutorial pages (`App/Resources/Tutorial`) | CC BY 4.0 | Author, title, licence, link; note changes. Author also says no AI derivation (don't feed it to the on-device model) | A, C, E, tutorial's last step | Yes | Done |
| Internet Archive public-domain comics (13 in `FreeLibrary/catalog.json`) | Free Library | Public domain (US) | Nothing legally; credit the Internet Archive as source | A, C | Yes | Done |
| Google Drive API | Sync through the person's own Drive (`GoogleDriveSyncStore`, `GoogleDriveAccount`; no SDK). Builds without a Google client ID don't offer it | Google APIs Terms of Service | No implied endorsement; name the service | - | No | OK |
| AniList API | Tracker sync | AniList API terms | No implied endorsement; name the service | A, Trackers settings | Yes | Check terms |
| MyAnimeList API | Tracker sync | MAL API licence agreement | Check its attribution clause before release | A, Trackers settings | Yes | **Check terms** |
| MangaUpdates API | Tracker sync | [MangaUpdates acceptable use policy](https://api.mangaupdates.com/) (checked 2026-12-22) | Name the app and a contact in the `User-Agent`; keep within its limits; credit MangaUpdates where its data shows, with a link where possible; no bulk copying, no AI training. Commercial use is discouraged, not prohibited | A, Trackers settings, under the matches in Find on MangaUpdates, and in Find on another tracker while a Korean title is typed | Yes | Done |
| Kitsu API | Tracker sync | [Kitsu API docs](https://hummingbird-me.github.io/api-docs/) (checked 2026-12-25); the terms page at kitsu.app needs a browser and wasn't read | The docs ask for nothing. No implied endorsement; name the service | A, Trackers settings | Yes | Check terms |
| Hardcover API | Tracker sync for books | [Hardcover API notes](https://docs.hardcover.app/api/getting-started/) (checked 2026-12-22) | Sign in with OAuth, never a pasted token; use a person's library only as that person allows; name the app in the `User-Agent`; stay under 60 requests a minute; no training of AI models | A, Trackers settings, under the matches in Find on Hardcover | Yes | Done |
| Kavita, Komga, Suwayomi, Calibre, OPDS (names) | Server types | Trademarks of their projects | Name them only to describe compatibility; say "not affiliated" in store text | A, E, F | Yes | Done (store draft, site footer, Acknowledgements) |
| Apple: SF Symbols, Vision, Translation, AVSpeech voices, Foundation Models | Icons, OCR, translation, speech, meaning pick | Apple SDK terms | No credit. SF Symbols can't be used in the app icon or logos, or outside Apple-platform UI (e.g. not on the website) | — | No | OK; watch website and icon |
| Panel icon set (v2.1, 98 glyphs) | UI icons (iPhone, iPad, Apple TV; also allowed on the website) | Our own work: drawn by John, the app's developer, 2026-12 (audit Q-23) | Nothing | — | No | Picked 2026-12-05; in the app (`App/Resources/PanelIcons.xcassets`); no licence needed |
| Focus click (`App/Resources/FocusClick.wav`) | Apple TV: the click of a chapter row moved while an arrow is held | Our own work: a 30 ms tone made for the app by a script, 2026-12 | Nothing | — | No | In the app; no licence needed |
| Ato logo v6.40 (app icon 「a。」, mark, wordmark, lockup) | App icon (iPhone, iPad; Icon Composer looks in `App/Sources-iOS/AppIcon.icon`), Apple TV layered icon and Top Shelf images (`App/Resources/Assets.xcassets`, `App/Sources-iOS/Assets.xcassets`, checked by `tools/check_brand_assets.py`); Apple TV launch screen and splash (`TVLaunchFrame`, `LaunchSplashMark`); iPhone and iPad launch screen and splash (`App/Sources-iOS/Launch`, `LaunchMark`, `LaunchBackdrop`); the iPhone and iPad Welcome lockup (`WelcomeLockup`); website (`website/brand/`) | Our own work: designed and lettered by John, the app's developer, 2026-12 (audit Q-23). The italic "ato" and "a" are his original lettering (2026-12-06), so no typeface licence applies. READER is outlined Zen Kaku Gothic New (row below) | Nothing for our own work | — | No | Shipped as app icon, Top Shelf and the Apple TV, iPhone and iPad splash |
| DM Serif Display (Colophon Foundry) | Website headings, self-hosted subset in `website/fonts/`; page and section titles in the app on every platform (Latin only), `App/Fonts/DMSerifDisplay-Regular.ttf` (Google Fonts build, unmodified) | SIL OFL 1.1 | Keep the licence with the font files; don't sell the font alone. No Reserved Font Name on DM Serif (only Adobe's "Source") | F (site footer "Type" line), G (`website/fonts/OFL-DM-Serif-Display.txt`; `App/Fonts/OFL-DM-Serif-Display.txt`, copied into the app bundle with the font); A | Yes | Done for the site; bundled in the iOS and tvOS apps, on A |
| Zen Kaku Gothic New (Yoshimichi Ohira) | Website Japanese text only (self-hosted subset, Japanese unicode-range); READER in the Ato logo (outlined), including the Apple TV, iPhone and iPad launch screens and splash and the iPhone and iPad Welcome lockup; the app's UI font when it runs in Japanese (iPhone, iPad, Apple TV), `App/Fonts/ZenKakuGothicNew-{Regular,Medium,Bold}.ttf` (Google Fonts build, unmodified) | SIL OFL 1.1 | Same as above; the logo package ships `FONT_LICENSE_Zen_Kaku_Gothic_New_OFL.txt` with files that contain READER | F, G (`website/fonts/`, `website/brand/`; `App/Fonts/OFL-Zen-Kaku-Gothic-New.txt`, copied into the app bundle); A (Acknowledgements screen, look rollout step 7): the app shows READER in the Apple TV icon, Top Shelf and the launch splash on every platform, and bundles the font on iPhone, iPad and Apple TV | Yes | Done for the site; bundled in the iOS and tvOS apps; on A |
| Pretendard (Kil Hyung-jin), Pretendard Std 1.3.9 | Website body text (Latin); the app's UI font for Latin and Korean on iPhone, iPad and Apple TV (John, 2026-12-06): the official static `Pretendard-{Regular,Medium,SemiBold,Bold}.otf` from release 1.3.9, unmodified, in `App/Fonts/` | SIL OFL 1.1, Reserved Font Name "Pretendard" | Keep the licence with the font files; don't sell the font alone. Because of the Reserved Font Name, never ship our own subset or edit under that name: the site uses the official dynamic-subset files unmodified, and the app bundles the official full files unmodified | F (site footer "Type" line), G (`website/fonts/OFL-Pretendard.txt` in `rustedimac/ato-reader-marketing`; `App/Fonts/OFL-Pretendard.txt`, copied into the app bundle); A | Yes | Done for the site; bundled in the iOS and tvOS apps, on A |
| EPUB benchmark books: IDPF EPUB 3 Samples (W3C/IDPF; Wasteland, Accessible EPUB 3, Kusamakura, Gariban, Israel Sailing, Voyage of Life, Page Blanche, Alice) and Project Gutenberg (Moby-Dick, Ulysses) | Engine benchmark only (`tools/book-bench/fetch_books.py` downloads them to the Mac; PR #303) | CC BY-SA 3.0 / 4.0 (IDPF samples, per book); public domain (Gutenberg texts) | Credit author and licence, share alike; Gutenberg asks that its name and licence go only with unchanged copies | Credit lines in `fetch_books.py` and a SOURCES.md written next to the books | No | Not shipped, not in repo |
| W3C EPUB 3 test books (`w3c/epub-tests`): `mol-timing-synchronization` | Its page text and SMIL timing, shortened, in `EPUBDetailsTests.testNarrationPieces`; the demo book's narrated section (`-readerBookNarration`) copies its timing pattern | W3C Software and Document License | Keep the notice and a link to the licence with copies; say what changed | Comment in the test | No | In repo (tests only) |
| Moby-Dick text (Herman Melville, 1851) | Demo book's narrated section (`-readerBookNarration`) and the narration test | Public domain | Nothing; the Project Gutenberg name and header are not reused | — | No | In repo |
| Alice's Adventures in Wonderland text (Lewis Carroll, 1865) | Demo book (`-readerBook`, `App/Sources/Reader/Demo/DemoBook.swift`), `SampleBookFile` EPUB in tests | Public domain | Nothing; don't use the Project Gutenberg name or header with it | — | No | In repo |
| John Tenniel's Alice illustrations (1865), via Project Gutenberg eBook #114 | Test fixtures `book-text.epub`, `book-pictures.epub` (two GIFs, unchanged) | Public domain | Nothing; the Project Gutenberg name and header are not reused | — | No | In repo (tests only) |
| Little Nemo IIIF manifest (Internet Archive, `LittleNemo1905-1914ByWinsorMccay`) | Test fixture `Fixtures/FreeLibrary/ia_littlenemo_manifest.json` (metadata only, no images) | Public Domain Mark 1.0 | Nothing; Internet Archive as source | — | No | In repo (tests only) |
| Natsume Sōseki, 吾輩は猫である (1905), opening paragraphs, text as on Aozora Bunko | Japanese demo text for the book reader's fonts-per-language UI tests (`DemoBook.japaneseSection`, `-readerBookJapanese`; PR #267) and vertical writing tests (`DemoBook.verticalSection`, `-readerBookVertical`: the opening paragraphs with Aozora's ruby readings and the first lines of its colophon) | Public domain (author died 1916); Aozora Bunko asks that its texts be credited as the source | Nothing legally; credit Aozora Bunko as source | G (comment in `DemoBook.swift`) | No | Done (tests only, not shown to users) |
| Apple system fonts (Hiragino, Apple SD Gothic Neo, PingFang, AppleMyungjo, Songti, Kaiti, Klee, Nanum Gothic, Georgia, Charter, Baskerville, Avenir Next) | Book reader fonts per language (PR #267) | Apple's OS licence; used as installed or downloaded by the OS, never bundled | Nothing: the app only names them | None needed | No | Done |
| Nanum Myeongjo (NAVER Corp., NAVER Cultural Foundation) | Korean book reader font (`App/Resources/Fonts`) | SIL OFL 1.1, Reserved Font Names incl. Nanum, NanumMyeongjo | Ship the copyright notice and licence text (`OFL-NanumMyeongjo.txt`); don't sell the font alone; NAVER recommends a source line ("NAVER's Nanum font") when the full text is hard to show | G (licence file beside the font); A | Yes | Licence shipped; on A |
| MaruBuri (NAVER Corp., NAVER Cultural Foundation) | Korean book reader font | SIL OFL 1.1 (NAVER's notice: same open licence as Nanum; Reserved Font Name MaruBuri) | As for Nanum (`OFL-MaruBuri.txt`) | G; A | Yes | Licence shipped; on A |
| RIDIBatang (RIDI Corp., Sandoll) | Korean book reader font | SIL OFL 1.1 | Copyright notice and licence text (`OFL-RIDIBatang.txt`); don't sell the font alone; RIDI suggests a credit line when the full text is hard to show | G; A | Yes | Licence shipped; on A |
| Gowun Batang (Ryu Yanghee and the Gowun Batang Project Authors) | Korean block quotes in the book reader | SIL OFL 1.1 | Copyright notice and licence text (`OFL-GowunBatang.txt`) | G; A | Yes | Licence shipped; on A |
| GenEi Koburi Mincho v6.1 (Okoneya / o_tamon; based on Adobe Source Han Serif and Linux Libertine) | Japanese book reader font | SIL OFL 1.1, Reserved Font Names 源暎 / GenEi and Source | Copyright notices and licence text (`OFL-GenEiKoburiMincho.txt`) | G; A | Yes | Licence shipped; on A |
| Shippori Mincho B1 (FONTDASU and the Shippori Mincho Project Authors) | Japanese book reader font | SIL OFL 1.1 | Copyright notice and licence text (`OFL-ShipporiMinchoB1.txt`) | G; A | Yes | Licence shipped; on A |
| Zen Old Mincho (Yoshimichi Ohira and the Zen Old Mincho Project Authors) | Japanese book reader font | SIL OFL 1.1 | Copyright notice and licence text (`OFL-ZenOldMincho.txt`) | G; A | Yes | Licence shipped; on A |
| Black Jack ni Yoroshiku and other samples in `samples/LICENSES.md` | Local testing only | Various | Never shipped or in repo (project rule) | — | No | Not shipped |

Not used and not cleared (don't add without a new check): Jitendex data, BCCWJ, Wadoku, Tatoeba, Kanji alive audio, JPDB, MaruReader/Yomitan/mokuro code (GPL).

## Acknowledgements screen

What Settings > About > Acknowledgements shows, in this order. `python3 tools/check_credits.py --write` turns this section into `App/Resources/Acknowledgements.json`, which the app reads. CI runs `python3 tools/check_credits.py` and fails when:

- a register row says **Yes** under *On screen* and has no entry here, or an entry names a row that isn't **Yes**;
- `Acknowledgements.json` is out of date with this section (run `--write` and commit both);
- an entry is missing a field, a link isn't `https://`, or a licence file doesn't exist.

So a new Yes row can't reach `main` without its entry, and the screen can't say anything this file doesn't. A new row that the app shows or ships is **Yes**; tests-only, website-only, Apple's own and our own work are **No**. Entry fields: `row` (the start of the register Item), `group`, `title`, `by`, `licence`, `text`, then optional `link: Label | https://…` (repeatable), `licence-file` (a repo path whose full text the screen shows), `opens` (`dictionary-sources`: also links Look Up's Dictionary Sources) and `platforms` (`ios` or `tvos`; default both). Wording: plain sentences for readers, the exact sentence where a licence asks for one.

### JMdict and KANJIDIC2
- row: JMdict, KANJIDIC2
- group: Japanese Look Up
- title: JMdict and KANJIDIC2
- by: Electronic Dictionary Research and Development Group
- licence: CC BY-SA 4.0
- text: This app uses the JMdict and KANJIDIC2 dictionary files. These files are the property of the Electronic Dictionary Research and Development Group, and are used in conformance with the Group's licence.
- link: EDRDG licence | https://www.edrdg.org/edrdg/licence.html
- link: JMdict project | https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project
- link: KANJIDIC project | https://www.edrdg.org/wiki/index.php/KANJIDIC_Project
- opens: dictionary-sources
- platforms: ios

### KanjiVG
- row: KanjiVG stroke order
- group: Japanese Look Up
- title: Stroke order
- by: Ulrich Apel (KanjiVG)
- licence: CC BY-SA 3.0
- text: Stroke order drawings come from KanjiVG, copyright Ulrich Apel. They are a separate download that keeps that licence.
- link: KanjiVG | https://kanjivg.tagaini.net
- link: CC BY-SA 3.0 | https://creativecommons.org/licenses/by-sa/3.0/
- platforms: ios

### Basic Korean Dictionary
- row: 한국어기초사전 (Basic Korean Dictionary, KRDict)
- group: Japanese Look Up
- title: Korean dictionary and Korean meanings
- by: National Institute of Korean Language (한국어기초사전)
- licence: CC BY-SA 2.0 KR
- text: The Korean dictionary used on Korean pages (definitions, examples, levels and meanings in eleven languages), Korean meanings, and the Vietnamese, Thai, Indonesian, Mongolian and Arabic meanings marked "via Korean", come from the Basic Korean Dictionary (한국어기초사전) by the National Institute of Korean Language. They are separate downloads that keep that licence.
- link: Basic Korean Dictionary | https://krdict.korean.go.kr
- link: CC BY-SA 2.0 KR | https://creativecommons.org/licenses/by-sa/2.0/kr/
- opens: dictionary-sources
- platforms: ios

### Chinese Wiktionary
- row: Chinese Wiktionary (維基詞典) contributors, via Kaikki.org (wiktextract)
- group: Japanese Look Up
- title: Chinese meanings
- by: Chinese Wiktionary (維基詞典) contributors
- licence: CC BY-SA 4.0
- text: Chinese meanings of Japanese words come from the Japanese entries of Chinese Wiktionary, by its contributors, as extracted by Kaikki.org. They are a separate download that keeps that licence.
- link: Chinese Wiktionary | https://zh.wiktionary.org
- link: Kaikki.org | https://kaikki.org
- link: CC BY-SA 4.0 | https://creativecommons.org/licenses/by-sa/4.0/
- opens: dictionary-sources
- platforms: ios

### Kanjium
- row: Kanjium pitch accents
- group: Japanese Look Up
- title: Pitch accents
- by: Uros O. (Kanjium)
- licence: CC BY-SA 4.0
- text: The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database.
- link: Kanjium | https://github.com/mvf/kanjium
- platforms: ios

### JLPT
- row: JLPT lists
- group: Japanese Look Up
- title: JLPT levels
- by: Jonathan Waller; prepared by stephenmk
- licence: CC BY and CC BY-SA 4.0
- text: JLPT levels are unofficial. They come from Jonathan Waller's JLPT Resources (CC BY), as prepared by stephenmk (CC BY-SA 4.0).
- link: JLPT Resources | https://www.tanos.co.uk/jlpt/
- link: yomitan-jlpt-vocab | https://github.com/stephenmk/yomitan-jlpt-vocab
- platforms: ios

### Pepper&Carrot
- row: Pepper&Carrot
- group: Books
- title: Pepper&Carrot
- by: David Revoy
- licence: CC BY 4.0
- text: The Pepper&Carrot series in the Free Library and the pages of the reading tutorial are by David Revoy, shown unchanged. Translations by the Pepper&Carrot community.
- link: Pepper&Carrot | https://www.peppercarrot.com
- link: CC BY 4.0 | https://creativecommons.org/licenses/by/4.0/

### Internet Archive
- row: Internet Archive
- group: Books
- title: Internet Archive
- by: Internet Archive
- licence: Public domain (US)
- text: The Free Library's classic comics are scans from the Internet Archive, published in the US in 1930 or earlier. They may still be under copyright in other countries.
- link: Internet Archive | https://archive.org

### DM Serif Display
- row: DM Serif Display
- group: Fonts
- title: DM Serif Display
- by: Colophon Foundry
- licence: SIL Open Font License 1.1
- text: Page and section titles.
- licence-file: App/Fonts/OFL-DM-Serif-Display.txt

### Pretendard
- row: Pretendard
- group: Fonts
- title: Pretendard
- by: Kil Hyung-jin
- licence: SIL Open Font License 1.1
- text: The app's text in English and Korean.
- licence-file: App/Fonts/OFL-Pretendard.txt

### Zen Kaku Gothic New
- row: Zen Kaku Gothic New
- group: Fonts
- title: Zen Kaku Gothic New
- by: Yoshimichi Ohira and the Zen Kaku Gothic Project Authors
- licence: SIL Open Font License 1.1
- text: READER in the Ato logo, and the app's text in Japanese.
- licence-file: App/Fonts/OFL-Zen-Kaku-Gothic-New.txt

### Nanum Myeongjo
- row: Nanum Myeongjo
- group: Book fonts
- title: Nanum Myeongjo
- by: NAVER Corporation
- licence: SIL Open Font License 1.1
- text: Korean books. NAVER's Nanum font.
- licence-file: App/Resources/Fonts/OFL-NanumMyeongjo.txt

### MaruBuri
- row: MaruBuri
- group: Book fonts
- title: MaruBuri
- by: NAVER Corporation
- licence: SIL Open Font License 1.1
- text: Korean books.
- licence-file: App/Resources/Fonts/OFL-MaruBuri.txt

### RIDIBatang
- row: RIDIBatang
- group: Book fonts
- title: RIDIBatang
- by: RIDI Corporation and Sandoll
- licence: SIL Open Font License 1.1
- text: Korean books.
- licence-file: App/Resources/Fonts/OFL-RIDIBatang.txt

### Gowun Batang
- row: Gowun Batang
- group: Book fonts
- title: Gowun Batang
- by: Ryu Yanghee and the Gowun Batang Project Authors
- licence: SIL Open Font License 1.1
- text: Block quotes in Korean books.
- licence-file: App/Resources/Fonts/OFL-GowunBatang.txt

### GenEi Koburi Mincho
- row: GenEi Koburi Mincho
- group: Book fonts
- title: GenEi Koburi Mincho
- by: Okoneya (o_tamon), based on Source Han Serif and Linux Libertine
- licence: SIL Open Font License 1.1
- text: Japanese books.
- licence-file: App/Resources/Fonts/OFL-GenEiKoburiMincho.txt

### Shippori Mincho B1
- row: Shippori Mincho B1
- group: Book fonts
- title: Shippori Mincho B1
- by: FONTDASU and the Shippori Mincho Project Authors
- licence: SIL Open Font License 1.1
- text: Japanese books.
- licence-file: App/Resources/Fonts/OFL-ShipporiMinchoB1.txt

### Zen Old Mincho
- row: Zen Old Mincho
- group: Book fonts
- title: Zen Old Mincho
- by: Yoshimichi Ohira and the Zen Old Mincho Project Authors
- licence: SIL Open Font License 1.1
- text: Japanese books.
- licence-file: App/Resources/Fonts/OFL-ZenOldMincho.txt

### libarchive
- row: libarchive
- group: Software
- title: libarchive
- by: Tim Kientzle and others
- licence: BSD 2-Clause
- text: Opens CBR, RAR, CB7 and 7z files.
- link: libarchive | https://www.libarchive.org
- licence-file: Packages/MangaCore/Sources/CArchive/COPYING

### XZ Utils
- row: liblzma
- group: Software
- title: liblzma (XZ Utils)
- by: Lasse Collin and the XZ Utils contributors
- licence: 0BSD
- text: Unpacks LZMA compression inside CB7 and 7z files.
- link: XZ Utils | https://tukaani.org/xz/
- licence-file: Packages/MangaCore/Sources/CLZMA/COPYING.0BSD

### AniList
- row: AniList API
- group: Services
- title: AniList
- by: AniList
- licence: AniList API terms
- text: Tracker sync uses the AniList API. AniList does not endorse this app.
- link: AniList | https://anilist.co

### MyAnimeList
- row: MyAnimeList API
- group: Services
- title: MyAnimeList
- by: MyAnimeList
- licence: MyAnimeList API licence
- text: Tracker sync uses the MyAnimeList API. MyAnimeList does not endorse this app.
- link: MyAnimeList | https://myanimelist.net

### MangaUpdates
- row: MangaUpdates API
- group: Services
- title: MangaUpdates
- by: MangaUpdates
- licence: MangaUpdates acceptable use policy
- text: Tracker sync and its series matches use the MangaUpdates API. MangaUpdates does not endorse this app.
- link: MangaUpdates | https://www.mangaupdates.com

### Kitsu
- row: Kitsu API
- group: Services
- title: Kitsu
- by: Kitsu
- licence: Kitsu API
- text: Tracker sync uses the Kitsu API. Kitsu does not endorse this app.
- link: Kitsu | https://kitsu.app

### Hardcover
- row: Hardcover API
- group: Services
- title: Hardcover
- by: Hardcover
- licence: Hardcover API terms
- text: Tracker sync for books and its matches use the Hardcover API. Hardcover does not endorse this app.
- link: Hardcover | https://hardcover.app

### Server names
- row: Kavita, Komga
- group: Services
- title: Servers
- by: Their projects
- licence: Trademarks of their owners
- text: Kavita, Komga, Suwayomi, Calibre and OPDS are named only to say which servers the app can read from. This app is independent and is not affiliated with or endorsed by any of them.

## To do

1. ~~**Acknowledgements screen (A)**~~ Built from the section above (look rollout step 7). Dictionary Sources and Free Library credits stay where they are; Look Up's is linked from it.
2. ~~**App Store credit lines (E)**~~ Done: `docs/features/store-credits.md` in `rustedimac/ato-reader-marketing` (audit A-51), and the same lines on the website footer (A-52):
   - "Japanese dictionary data: JMdict and KANJIDIC2, property of the Electronic Dictionary Research and Development Group, used under the Group's licence (CC BY-SA 4.0)."
   - "The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database."
   - "Includes Pepper&Carrot by David Revoy (CC BY 4.0)."
   - "Not affiliated with Kavita, Suwayomi or Calibre."
3. Check the MyAnimeList and AniList API terms for attribution wording before release.
4. Website (F): same credits as the store text; no SF Symbols as page graphics.
5. `tools/check_credits.py` keeps the Acknowledgements screen in step with this file. Still open: flag a new vendored folder or bundled asset that has no row here.

Adding a dictionary later: add its row first (licence, required wording, update rules), then the credit in B and D, then E if it asks for publicity credit. Fold extra dictionaries' meanings behind the best one (see marureader-differentiation.md).
