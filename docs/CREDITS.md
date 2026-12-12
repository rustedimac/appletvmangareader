# Credits register

Lives in the repo so every PR can update it (copy started in project files plan/credits.md, 2026-12-05).

Every third-party piece the app uses that needs credit, and where that credit must appear. Started 2026-12-05 (John: "credit everything that needs to be credited, not just the dictionary... keep track of them now"). Checked against `main` at 23d54a19. Not legal advice.

**Rule for every PR:** anything new that comes from someone else (code, data, dictionary, font, icon set, image, sample book, API) gets a row here in the same PR that adds it, with its licence and where the credit goes. Never add GPL/AGPL/LGPL code or anything whose licence isn't clear.

## Where credit can go

| Place | What it is | Exists? |
|---|---|---|
| **A. Acknowledgements screen** | One Settings page listing everything below, with licence texts or links | **No. To build** (see To do) |
| B. Dictionary Sources | Settings > Default Reader Settings > Japanese Look Up > Dictionary Sources (`LookupSourcesView`) | Yes |
| C. Free Library credits | Settings > Free Library > Credits (`FreeLibrarySettingsView`) | Yes |
| D. Dictionary NOTICE | `NOTICE.md` published with every dictionary release | Yes |
| E. App Store description | Kept in the private repo `rustedimac/ato-reader-marketing` (`docs/features/store-intro.md`; credit lines in `docs/features/store-credits.md`, rendered as "Credits" at the end of the App Store summary) | Yes |
| F. Marketing website | `website/index.html` footer in the private repo `rustedimac/ato-reader-marketing` (fonts, Sōseki line, dictionary credits, "not affiliated") | Yes |
| G. Repo docs | `docs/LOOKUP.md`, `docs/FOLDERS.md`, licence files next to vendored code | Yes |

## Register

| Item | Used for | Licence | What it asks | Credit at | Status |
|---|---|---|---|---|---|
| JMdict, KANJIDIC2 (EDRDG), via jmdict-simplified | Look Up dictionary (+ 8 meaning languages); test copies in `tools/learner-dict/testdata/` and `Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/` (each with its NOTICE.md) | CC BY-SA 4.0 + EDRDG licence | Separate credit screen in the app; links to licence and project pages; credit in docs **and publicity material**; monthly updates; derived data stays CC BY-SA | B, D, E, F, G; A when built | Done except A |
| KanjiVG stroke order (© Ulrich Apel) | Stroke order on the Look Up kanji page, from its own download `learner-strokes.sqlite.gz` built by `tools/learner-dict/build.py`; never built into the app. Test inputs are made-up drawings, not KanjiVG's | CC BY-SA 3.0 | Credit Ulrich Apel and KanjiVG with the licence; share-alike applies to the data (the stroke file keeps CC BY-SA 3.0), not to the app's code; no technical measures that restrict the file (it is a plain download) | Under every drawing on the kanji page, B (Dictionary Sources), D (NOTICE.md), G (`docs/LOOKUP.md`); A when built | Done except A |
| Kanjium pitch accents (Uros O.) | Pitch pattern on word cards; same test copies as the row above | CC BY-SA 4.0 | Its exact credit sentence on an About page **and in the App Store description** | B, D, E, F | Done |
| JLPT lists (Jonathan Waller; prepared by stephenmk) | JLPT levels, future level estimate; same test copies as above | CC BY / CC BY-SA 4.0 | Credit both | B, D, E, F | Done |
| libarchive 3.7.7 (Tim Kientzle and others) | CBR/RAR, CB7 | BSD 2-clause | Copyright notice and licence text shipped with the app | G (`Sources/CArchive/COPYING`); **A missing** | Missing in app |
| liblzma, XZ Utils 5.8.5 | LZMA in CB7/7z | 0BSD | Nothing required; credit is good manners | G; A nice to have | OK |
| zlib (system library) | Archives | Apple system library | Nothing | — | OK |
| Pepper&Carrot (David Revoy) | Free Library series, reader tutorial pages (`App/Resources/Tutorial`) | CC BY 4.0 | Author, title, licence, link; note changes. Author also says no AI derivation (don't feed it to the on-device model) | C, E, tutorial's last step | Done; add to A |
| Internet Archive public-domain comics (13 in `FreeLibrary/catalog.json`) | Free Library | Public domain (US) | Nothing legally; credit the Internet Archive as source | C | Done |
| AniList API | Tracker sync | AniList API terms | No implied endorsement; name the service | Trackers settings | Check terms |
| MyAnimeList API | Tracker sync | MAL API licence agreement | Check its attribution clause before release | Trackers settings | **Check terms** |
| Kavita, Komga, Suwayomi, Calibre, OPDS (names) | Server types | Trademarks of their projects | Name them only to describe compatibility; say "not affiliated" in store text | E, F | Done (store draft and site footer) |
| Apple: SF Symbols, Vision, Translation, AVSpeech voices, Foundation Models | Icons, OCR, translation, speech, meaning pick | Apple SDK terms | No credit. SF Symbols can't be used in the app icon or logos, or outside Apple-platform UI (e.g. not on the website) | — | OK; watch website and icon |
| Panel icon set (v2.1, 97 glyphs) | UI icons (iPhone, iPad, Apple TV; also allowed on the website) | Our own work: drawn by John, the app's developer, 2026-12 (audit Q-23) | Nothing | — | Picked 2026-12-05; in the app (`App/Resources/PanelIcons.xcassets`); no licence needed |
| Ato logo v6.40 (app icon 「a。」, mark, wordmark, lockup) | App icon (iPhone, iPad), Apple TV layered icon and Top Shelf images (`App/Resources/Assets.xcassets`, `App/Sources-iOS/Assets.xcassets`, checked by `tools/check_brand_assets.py`); Apple TV launch screen and splash (`TVLaunchFrame`, `LaunchSplashMark`); iPhone and iPad launch screen and splash (`App/Sources-iOS/Launch`, `LaunchMark`, `LaunchBackdrop`); website (`website/brand/`) | Our own work: designed and lettered by John, the app's developer, 2026-12 (audit Q-23). The italic "ato" and "a" are his original lettering (2026-12-06), so no typeface licence applies. READER is outlined Zen Kaku Gothic New (row below) | Nothing for our own work | — | Shipped as app icon, Top Shelf and the Apple TV, iPhone and iPad splash |
| DM Serif Display (Colophon Foundry) | Website headings, self-hosted subset in `website/fonts/`; page and section titles in the iPhone and iPad app (Latin only), `App/Fonts/DMSerifDisplay-Regular.ttf` (Google Fonts build, unmodified) | SIL OFL 1.1 | Keep the licence with the font files; don't sell the font alone. No Reserved Font Name on DM Serif (only Adobe's "Source") | F (site footer "Type" line), G (`website/fonts/OFL-DM-Serif-Display.txt`; `App/Fonts/OFL-DM-Serif-Display.txt`, copied into the app bundle with the font); A when built | Done for the site; bundled in the iOS app, A to do |
| Zen Kaku Gothic New (Yoshimichi Ohira) | Website Japanese text only (self-hosted subset, Japanese unicode-range); READER in the Ato logo (outlined), including the Apple TV, iPhone and iPad launch screens and splash; the iPhone and iPad app's UI font when the app runs in Japanese, `App/Fonts/ZenKakuGothicNew-{Regular,Medium,Bold}.ttf` (Google Fonts build, unmodified) | SIL OFL 1.1 | Same as above; the logo package ships `FONT_LICENSE_Zen_Kaku_Gothic_New_OFL.txt` with files that contain READER | F, G (`website/fonts/`, `website/brand/`; `App/Fonts/OFL-Zen-Kaku-Gothic-New.txt`, copied into the app bundle); A (Acknowledgements screen, look rollout step 7): the app shows READER in the Apple TV icon, Top Shelf and the launch splash on every platform, and bundles the font on iPhone and iPad | Done for the site; bundled in the iOS app; app credit waits on the Acknowledgements screen |
| Pretendard (Kil Hyung-jin), Pretendard Std 1.3.9 | Website body text (Latin); the iPhone and iPad app's UI font for Latin and Korean (John, 2026-12-06): the official static `Pretendard-{Regular,Medium,SemiBold,Bold}.otf` from release 1.3.9, unmodified, in `App/Fonts/` | SIL OFL 1.1, Reserved Font Name "Pretendard" | Keep the licence with the font files; don't sell the font alone. Because of the Reserved Font Name, never ship our own subset or edit under that name: the site uses the official dynamic-subset files unmodified, and the app bundles the official full files unmodified | F (site footer "Type" line), G (`website/fonts/OFL-Pretendard.txt` in `rustedimac/ato-reader-marketing`; `App/Fonts/OFL-Pretendard.txt`, copied into the app bundle); A when built | Done for the site; bundled in the iOS app, A to do |
| EPUB benchmark books: IDPF EPUB 3 Samples (W3C/IDPF; Wasteland, Accessible EPUB 3, Kusamakura, Gariban, Israel Sailing, Voyage of Life, Page Blanche, Alice) and Project Gutenberg (Moby-Dick, Ulysses) | Engine benchmark only (`tools/book-bench/fetch_books.py` downloads them to the Mac; PR #303) | CC BY-SA 3.0 / 4.0 (IDPF samples, per book); public domain (Gutenberg texts) | Credit author and licence, share alike; Gutenberg asks that its name and licence go only with unchanged copies | Credit lines in `fetch_books.py` and a SOURCES.md written next to the books | Not shipped, not in repo |
| Alice's Adventures in Wonderland text (Lewis Carroll, 1865) | Demo book (`-readerBook`, `App/Sources/Reader/Demo/DemoBook.swift`), `SampleBookFile` EPUB in tests | Public domain | Nothing; don't use the Project Gutenberg name or header with it | — | In repo |
| John Tenniel's Alice illustrations (1865), via Project Gutenberg eBook #114 | Test fixtures `book-text.epub`, `book-pictures.epub` (two GIFs, unchanged) | Public domain | Nothing; the Project Gutenberg name and header are not reused | — | In repo (tests only) |
| Little Nemo IIIF manifest (Internet Archive, `LittleNemo1905-1914ByWinsorMccay`) | Test fixture `Fixtures/FreeLibrary/ia_littlenemo_manifest.json` (metadata only, no images) | Public Domain Mark 1.0 | Nothing; Internet Archive as source | — | In repo (tests only) |
| Natsume Sōseki, 吾輩は猫である (1905), opening paragraphs, text as on Aozora Bunko | Japanese demo text for the book reader's fonts-per-language UI tests (`DemoBook.japaneseSection`, `-readerBookJapanese`; PR #267) | Public domain (author died 1916); Aozora Bunko asks that its texts be credited as the source | Nothing legally; credit Aozora Bunko as source | G (comment in `DemoBook.swift`) | Done (tests only, not shown to users) |
| Apple system fonts (Hiragino, Apple SD Gothic Neo, PingFang, AppleMyungjo, Songti, Kaiti, Klee, Nanum Gothic, Georgia, Charter, Baskerville, Avenir Next) | Book reader fonts per language (PR #267) | Apple's OS licence; used as installed or downloaded by the OS, never bundled | Nothing: the app only names them | None needed | Done |
| Nanum Myeongjo (NAVER Corp., NAVER Cultural Foundation) | Korean book reader font (`App/Resources/Fonts`) | SIL OFL 1.1, Reserved Font Names incl. Nanum, NanumMyeongjo | Ship the copyright notice and licence text (`OFL-NanumMyeongjo.txt`); don't sell the font alone; NAVER recommends a source line ("NAVER's Nanum font") when the full text is hard to show | G (licence file beside the font); A when built | Licence shipped; add to A |
| MaruBuri (NAVER Corp., NAVER Cultural Foundation) | Korean book reader font | SIL OFL 1.1 (NAVER's notice: same open licence as Nanum; Reserved Font Name MaruBuri) | As for Nanum (`OFL-MaruBuri.txt`) | G; A when built | Licence shipped; add to A |
| RIDIBatang (RIDI Corp., Sandoll) | Korean book reader font | SIL OFL 1.1 | Copyright notice and licence text (`OFL-RIDIBatang.txt`); don't sell the font alone; RIDI suggests a credit line when the full text is hard to show | G; A when built | Licence shipped; add to A |
| Gowun Batang (Ryu Yanghee and the Gowun Batang Project Authors) | Korean block quotes in the book reader | SIL OFL 1.1 | Copyright notice and licence text (`OFL-GowunBatang.txt`) | G; A when built | Licence shipped; add to A |
| GenEi Koburi Mincho v6.1 (Okoneya / o_tamon; based on Adobe Source Han Serif and Linux Libertine) | Japanese book reader font | SIL OFL 1.1, Reserved Font Names 源暎 / GenEi and Source | Copyright notices and licence text (`OFL-GenEiKoburiMincho.txt`) | G; A when built | Licence shipped; add to A |
| Shippori Mincho B1 (FONTDASU and the Shippori Mincho Project Authors) | Japanese book reader font | SIL OFL 1.1 | Copyright notice and licence text (`OFL-ShipporiMinchoB1.txt`) | G; A when built | Licence shipped; add to A |
| Zen Old Mincho (Yoshimichi Ohira and the Zen Old Mincho Project Authors) | Japanese book reader font | SIL OFL 1.1 | Copyright notice and licence text (`OFL-ZenOldMincho.txt`) | G; A when built | Licence shipped; add to A |
| Black Jack ni Yoroshiku and other samples in `samples/LICENSES.md` | Local testing only | Various | Never shipped or in repo (project rule) | — | Not shipped |

Not used and not cleared (don't add without a new check): Jitendex data, BCCWJ, Wadoku, Tatoeba, Kanji alive audio, JPDB, MaruReader/Yomitan/mokuro code (GPL).

## To do

1. **Acknowledgements screen (A)** in Settings > About (iPhone, iPad, Apple TV): one row per item above, with licence text for libarchive (BSD needs the text) and links for the rest. Dictionary Sources and Free Library credits stay where they are and are linked from it. One small PR.
2. ~~**App Store credit lines (E)**~~ Done: `docs/features/store-credits.md` in `rustedimac/ato-reader-marketing` (audit A-51), and the same lines on the website footer (A-52):
   - "Japanese dictionary data: JMdict and KANJIDIC2, property of the Electronic Dictionary Research and Development Group, used under the Group's licence (CC BY-SA 4.0)."
   - "The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database."
   - "Includes Pepper&Carrot by David Revoy (CC BY 4.0)."
   - "Not affiliated with Kavita, Suwayomi or Calibre."
3. Check the MyAnimeList and AniList API terms for attribution wording before release.
4. Website (F): same credits as the store text; no SF Symbols as page graphics.
5. A check script (later, optional): flag a new vendored folder or bundled asset that has no row here.

Adding a dictionary later: add its row first (licence, required wording, update rules), then the credit in B and D, then E if it asks for publicity credit. Fold extra dictionaries' meanings behind the best one (see marureader-differentiation.md).
