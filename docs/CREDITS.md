# Credits register

Lives in the repo so every PR can update it (copy started in project files plan/credits.md, 2026-12-05).

Every third-party piece the app uses that needs credit, and where that credit must appear. Started 2026-12-05 (John: "credit everything that needs to be credited, not just the dictionary... keep track of them now"). Checked against `main` at 23d54a19. Not legal advice.

**Rule for every PR:** anything new that comes from someone else (code, data, dictionary, font, icon set, image, sample book, API) gets a row here in the same PR that adds it, with its licence and where the credit goes. Never add GPL/AGPL/LGPL code or anything whose licence isn't clear.

## Where credit can go

| Place | What it is | Exists? |
|---|---|---|
| **A. Acknowledgements screen** | Settings > About > Acknowledgements (`AcknowledgementsView`), built from the "Acknowledgements screen" section below by `tools/check_credits.py` | **Being built** (look rollout step 7) |
| B. Dictionary Sources | Settings > Default Reader Settings > Japanese Look Up > Dictionary Sources (`LookupSourcesView`) | Yes |
| C. Free Library credits | Settings > Free Library > Credits (`FreeLibrarySettingsView`) | Yes |
| D. Dictionary NOTICE | `NOTICE.md` published with every dictionary release | Yes |
| E. App Store description | Fed by `docs/features/store-intro.md`; credit lines in `docs/features/store-credits.md` (rendered as "Credits" at the end of the App Store summary in `docs/FEATURES.md`) | Yes |
| F. Marketing website | `website/index.html` footer (fonts, Sōseki line, dictionary credits, "not affiliated") | Yes |
| G. Repo docs | `docs/LOOKUP.md`, `docs/FOLDERS.md`, licence files next to vendored code | Yes |

## Register

| Item | Used for | Licence | What it asks | Credit at | On screen | Status |
|---|---|---|---|---|---|---|
| JMdict, KANJIDIC2 (EDRDG), via jmdict-simplified | Look Up dictionary (+ 8 meaning languages); test copies in `tools/learner-dict/testdata/` and `Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/` (each with its NOTICE.md) | CC BY-SA 4.0 + EDRDG licence | Separate credit screen in the app; links to licence and project pages; credit in docs **and publicity material**; monthly updates; derived data stays CC BY-SA | B, D, E, F, G; A when built | Yes | Done except A |
| Kanjium pitch accents (Uros O.) | Pitch pattern on word cards; same test copies as the row above | CC BY-SA 4.0 | Its exact credit sentence on an About page **and in the App Store description** | B, D, E, F | Yes | Done |
| JLPT lists (Jonathan Waller; prepared by stephenmk) | JLPT levels, future level estimate; same test copies as above | CC BY / CC BY-SA 4.0 | Credit both | B, D, E, F | Yes | Done |
| libarchive 3.7.7 (Tim Kientzle and others) | CBR/RAR, CB7 | BSD 2-clause | Copyright notice and licence text shipped with the app | G (`Sources/CArchive/COPYING`); **A missing** | Yes | Missing in app |
| liblzma, XZ Utils 5.8.5 | LZMA in CB7/7z | 0BSD | Nothing required; credit is good manners | G; A nice to have | Yes | OK |
| zlib (system library) | Archives | Apple system library | Nothing | — | No | OK |
| Pepper&Carrot (David Revoy) | Free Library series, reader tutorial pages (`App/Resources/Tutorial`) | CC BY 4.0 | Author, title, licence, link; note changes. Author also says no AI derivation (don't feed it to the on-device model) | C, E, tutorial's last step | Yes | Done; add to A |
| Internet Archive public-domain comics (13 in `FreeLibrary/catalog.json`) | Free Library | Public domain (US) | Nothing legally; credit the Internet Archive as source | C | Yes | Done |
| AniList API | Tracker sync | AniList API terms | No implied endorsement; name the service | Trackers settings | Yes | Check terms |
| MyAnimeList API | Tracker sync | MAL API licence agreement | Check its attribution clause before release | Trackers settings | Yes | **Check terms** |
| Kavita, Komga, Suwayomi, Calibre, OPDS (names) | Server types | Trademarks of their projects | Name them only to describe compatibility; say "not affiliated" in store text | E, F | Yes | Done (store draft and site footer) |
| Apple: SF Symbols, Vision, Translation, AVSpeech voices, Foundation Models | Icons, OCR, translation, speech, meaning pick | Apple SDK terms | No credit. SF Symbols can't be used in the app icon or logos, or outside Apple-platform UI (e.g. not on the website) | — | No | OK; watch website and icon |
| Panel icon set (v2.1, 88 glyphs) | UI icons (iPhone, iPad, Apple TV; also allowed on the website) | Our own work: drawn by John, the app's developer, 2026-12 (audit Q-23) | Nothing | — | No | Picked 2026-12-05; no licence needed |
| Ato logo v6.20 (mark, wordmark, lockup) | Website (`website/brand/`); app icon, Top Shelf and splash later (look rollout steps 5, 6) | Our own work: designed by John, the app's developer, 2026-12 (audit Q-23). READER is outlined Zen Kaku Gothic New (row below) | Nothing for our own work. Open: where the italic "ato"/"a" lettering came from, which blocks shipping it as the app icon | F; A when the app shows the logo | Later | Lettering source open |
| Current app icon and Top Shelf images | `App/Resources/Assets.xcassets` (Apple TV brand assets, iOS icon), drawn by `tools/make_brand_assets.py` and `tools/make_ios_icon.py` | Our own work: script-drawn placeholders, 2026-11 | Nothing | — | No | Placeholder; replaced by the logo in look rollout step 5 (audit A-54) |
| DM Serif Display (Colophon Foundry) | Website headings, self-hosted subset in `website/fonts/` | SIL OFL 1.1 | Keep the licence with the font files; don't sell the font alone. No Reserved Font Name on DM Serif (only Adobe's "Source") | F (site footer "Type" line), G (`website/fonts/OFL-DM-Serif-Display.txt`) | No | Done |
| Zen Kaku Gothic New (Yoshimichi Ohira) | Website text, self-hosted subset; READER in the Ato logo (outlined) | SIL OFL 1.1 | Same as above; the logo package ships `FONT_LICENSE_Zen_Kaku_Gothic_New_OFL.txt` with files that contain READER | F, G (`website/fonts/`, `website/brand/`); A when the app shows the logo with READER | Later | Done for the site |
| EPUB benchmark books: IDPF EPUB 3 Samples (W3C/IDPF; Wasteland, Accessible EPUB 3, Kusamakura, Gariban, Israel Sailing, Voyage of Life, Page Blanche, Alice) and Project Gutenberg (Moby-Dick, Ulysses) | Engine benchmark only (`tools/book-bench/fetch_books.py` downloads them to the Mac; PR #303) | CC BY-SA 3.0 / 4.0 (IDPF samples, per book); public domain (Gutenberg texts) | Credit author and licence, share alike; Gutenberg asks that its name and licence go only with unchanged copies | Credit lines in `fetch_books.py` and a SOURCES.md written next to the books | No | Not shipped, not in repo |
| Black Jack ni Yoroshiku and other samples in `samples/LICENSES.md` | Local testing only | Various | Never shipped or in repo (project rule) | — | No | Not shipped |

Not used and not cleared (don't add without a new check): Jitendex data, BCCWJ, Wadoku, Tatoeba, Kanji alive audio, JPDB, MaruReader/Yomitan/mokuro code (GPL).

## Acknowledgements screen

What Settings > About > Acknowledgements shows, in this order. `python3 tools/check_credits.py --write` turns this section into `App/Resources/Acknowledgements.json`, which the app reads; CI runs `python3 tools/check_credits.py` and fails when:

- a register row says **Yes** under *On screen* and has no entry here, or an entry names a row that isn't **Yes**;
- `Acknowledgements.json` is out of date with this section (run `--write` and commit both);
- an entry is missing a field, a link isn't `https://`, or a licence file doesn't exist.

So a new Yes row can't reach `main` without its entry, and the screen can't say something this file doesn't. *Later* rows join when the app starts using them (the logo with READER at the splash step). Entry fields: `row` (the start of the register Item), `group`, `title`, `by`, `licence`, `text`, then optional `link: Label | https://…` (repeatable), `licence-file` (a repo path whose text the screen shows in full), `opens` (`dictionary-sources`: also links the Look Up Dictionary Sources page) and `platforms` (`ios` or `tvos`; default both). Wording: plain sentences for readers, the exact sentence where a licence asks for one.

### JMdict and KANJIDIC2
- row: JMdict, KANJIDIC2
- group: Japanese Look Up
- title: JMdict and KANJIDIC2
- by: Electronic Dictionary Research and Development Group
- licence: CC BY-SA 4.0
- text: This app uses the JMdict and KANJIDIC2 dictionary files. These files are the property of the Electronic Dictionary Research and Development Group, and are used in conformance with the Group's licence.
- link: EDRDG licence | https://www.edrdg.org/edrdg/licence.html
- link: JMdict project | https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project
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
- licence-file: Packages/MangaCore/Sources/CLZMA/COPYING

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

### Server names
- row: Kavita, Komga
- group: Services
- title: Servers
- by: Their projects
- licence: Trademarks of their owners
- text: Kavita, Komga, Suwayomi, Calibre and OPDS are named only to say which servers the app can read from. This app is independent and is not affiliated with or endorsed by any of them.

## To do

1. **Acknowledgements screen (A)**: being built from the section above (look rollout step 7). Dictionary Sources and Free Library credits stay where they are.
2. ~~**App Store credit lines (E)**~~ Done: `docs/features/store-credits.md` (audit A-51), and the same lines on the website footer (A-52):
   - "Japanese dictionary data: JMdict and KANJIDIC2, property of the Electronic Dictionary Research and Development Group, used under the Group's licence (CC BY-SA 4.0)."
   - "The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database."
   - "Includes Pepper&Carrot by David Revoy (CC BY 4.0)."
   - "Not affiliated with Kavita, Suwayomi or Calibre."
3. Check the MyAnimeList and AniList API terms for attribution wording before release.
4. Website (F): same credits as the store text; no SF Symbols as page graphics.
5. `tools/check_credits.py` keeps the screen and this file in step (above). Still open: flag a new vendored folder or bundled asset that has no row here.

Adding a dictionary later: add its row first (licence, required wording, update rules), then the credit in B and D, then E if it asks for publicity credit. Fold extra dictionaries' meanings behind the best one (see marureader-differentiation.md).
