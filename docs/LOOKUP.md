# Japanese Look Up (iPhone and iPad)

Look Up is for reading manga in Japanese to learn the language. With it on,
a tap on a speech bubble shows that bubble's sentence with furigana, its
words, and a dictionary card for the word under the finger: the dictionary
form, how the printed form is built from it, the hiragana reading with its
pitch pattern, the meanings, an unofficial JLPT level and the kanji. The
page is never repainted or translated in place, and no text leaves the
device: recognition, word splitting and lookups all run on the iPhone or
iPad. The only network use is downloading the dictionary.

Apple TV has no Look Up (no touch, and the TV is read from across the room).
The shared code in MangaCore (`Learner/`) still builds for tvOS.

Tests: docs/TESTING_GUIDE.md section 3.13.

## Using it

- **Turn it on** in the reader options (**Look Up**, last row) for the open
  series, or for every series in Settings > Default Reader Settings >
  Japanese Look Up. It is a per-series reader setting like the others
  (`ReaderSettings.lookUp`, off by default).
- **Just once:** long-press a page and pick **Look Up**. The pages on screen
  take taps on text until the reader moves to another page
  (`LookupSession.arm`).
- **Tap a bubble.** Taps on the artwork still turn pages or show the
  controls (the tap zones). In the vertical reader a tap on text opens the
  panel too.
- **The panel:**
  - iPhone upright and narrow windows: a sheet at 45 % of the height that
    can be pulled up to full height. The page stays live above it (tap
    another bubble or turn the page).
  - iPad upright: the same panel drawn along the bottom of the screen; on a
    wide iPad the words keep to a 700 pt column at the screen margin.
  - Any window on its side at least 700 pt wide (iPad, and iPhone turned
    sideways): a 380 pt side panel on the right, with a close button.
  - When the sheet or bottom panel would cover the tapped bubble, the page
    moves up just enough to clear it (never past the top of the screen).
- In the panel: tap a word chip to see its card; **Could also be** offers
  the other dictionary entries the printed form can be (分かって: 分かる or
  分かつ). **Speak** reads the sentence or the word with the system's
  Japanese voice. **Translate Sentence** shows when the system can
  translate Japanese on this device (not in the simulator): Apple's on-device
  translation, the high-fidelity model on iOS 26.4 devices with Apple
  Intelligence. Long-press the sentence to copy it.
- Readings are hiragana only, never romaji. Sound effects (ゴゴゴ) and names
  the dictionary doesn't know show as plain text, not chips.

## Which iOS

| | iOS 18 | iOS 26 and later |
| --- | --- | --- |
| Horizontal text | Read | Read |
| Vertical text (most manga bubbles) | Not read: in the iOS 18.5 simulator the system's text recognition returns nothing for vertical columns (CI, 2026-11-30). Not yet checked on a real iOS 18 device. | Read (iOS 26.2 simulators, macOS 26) |
| Translate Sentence | iOS 18 route (system download sheet) | iOS 26.4: high-fidelity model where Apple Intelligence is on |

`LookupUITests.testVerticalBubbleShowsTheDictionaryForm` runs on iOS 26
and later only and says why when skipped; the other Look Up UI tests use
the horizontal bubble so they run on every supported iOS.

## How it works

| Step | Where | Notes |
| --- | --- | --- |
| Read the page | `PageTextRecognizer` (iOS) | Vision's `RecognizeTextRequest` (iOS 18), accurate level, Japanese. On iOS 26 it reads vertical columns, which the older `VNRecognizeTextRequest` can't (see Which iOS). A page is scanned once it is on screen and Look Up is on for it. |
| Long strips | `PageTextTiling` (MangaCore) | A page taller than 1.5 screens is read in tiles 1.5 screens tall with 20 % overlap; a line two tiles both read is kept once. The vertical reader keeps pages as column-width tiles (`WebtoonPageImage`); `WebtoonLookup.render` draws one scan tile at a time from them, never one huge bitmap. |
| Group into bubbles | `PageTextGrouping` | Vertical columns read right to left, horizontal lines top to bottom; lines without Japanese are dropped. iOS 27 can read a tight vertical bubble across its columns, as a stack of short rows ("を明", "集日", …); a stack of 3 or more equally short rows that is taller than wide is rebuilt into columns from its characters' boxes (`columnsFromRows`). |
| Cache | `PageTextCache` | In memory and in Caches/LookUpPageText under a hashed page key, trimmed by size; `PageText.currentVersion` redoes older entries. A guest keeps nothing on disk. |
| Tap → character | `LookupPageOverlay`, `PageTextBubble.characterIndex` | An invisible target over each bubble (6 pt slop). The page reader's double-tap zoom layer cuts these targets out (`LookupBubbleFramesKey`), so a bubble in a Menu cell answers at once. The vertical reader is UIKit: its tap goes through the reader's tap handler to `WebtoonStripController.lookUp(at:)`, and `WebtoonLookupLayer` (hosted in each strip page) draws the highlight. |
| Split into words | `WordFinder` | Longest dictionary match at each position, with a few rules so particles don't swallow the next word, counters and context readings follow the tokenizer's hint, and kana-only words get no furigana. |
| Conjugations | `Deinflector` | Rule tables written from grammar references for this app (no GPL/AGPL code copied): godan, ichidan, する / 来る, polite forms, て-form auxiliaries, colloquial contractions (てる, とく, ちゃう), い-adjectives. The card says how the form is built: "集めてる = 集める + て-form + progressive (てる)". |
| Card | `LookupCard`, `LookupPanel` | Readable part-of-speech names (never tag codes), Tokyo pitch pattern drawn over the reading, JLPT level marked unofficial, up to four meanings per kanji. |

## The dictionary

The app downloads one SQLite file (about 20 MB, 65 MB installed) the first
time Look Up needs it, and checks for a newer one once a month while Look Up
is in use. Settings > Default Reader Settings > Japanese Look Up >
Dictionary shows it, deletes it, and links to **Dictionary Sources**, the
credits screen the licences ask for.

**Sources and licence.** The database is built from:

- **JMdict** (words) and **KANJIDIC2** (kanji), property of the Electronic
  Dictionary Research and Development Group, used under the Group's licence
  (CC BY-SA 4.0, https://www.edrdg.org/edrdg/licence.html), via the
  jmdict-simplified JSON files.
- **Kanjium** pitch accents by Uros O. (CC BY-SA 4.0).
- **JLPT levels**, unofficial (no official lists since 2010): Jonathan
  Waller's JLPT Resources (CC BY), as prepared by stephenmk
  (yomitan-jlpt-vocab, CC BY-SA 4.0).

The database file is therefore **CC BY-SA 4.0**, separate from the app's
source code: it is never compiled into the app, and `NOTICE.md` travels
with every release of it. The test fixture
(`Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary`) is a
small extract under the same licence.

**Building and publishing.** `.github/workflows/learner-dict.yml` runs on
the 3rd of each month (and by hand): `tools/learner-dict/fetch_sources.sh`
downloads the sources, `tools/learner-dict/build.py` builds
`learner-dict.sqlite.gz`, `learner-dict.json` (the manifest) and
`NOTICE.md`, a check opens the result, and the files go to a dated release
`learner-dict-YYYYMMDD` and to the fixed release `learner-dict-latest` the
app reads. The database is uploaded before the manifest, so the manifest
never names a file that isn't there yet.

To build one locally (about 10 s):

```bash
tools/learner-dict/fetch_sources.sh sources
python3 tools/learner-dict/build.py --jmdict sources/jmdict-eng.json --kanjidic sources/kanjidic2-en.json --pitch sources/accents.txt --jlpt sources/jlpt --out out
```

**Installing** (`LookupDictionaryFiles`, `LookupModel`). The manifest must
carry this build's schema version (`LookupDictionarySchema.version`;
otherwise "The dictionary needs a newer version of the app.") and name a
plain file in the same release, never a path or address. The download is
unpacked as a stream, its SHA-256 checked, and it must open as a
dictionary before it replaces the installed one; a bad download leaves the
working dictionary alone. Until the first release is published the app
says "Dictionary isn't available yet. Try again later."

## Testing in the simulator

Debug builds take launch arguments (the simulator reads the Mac's files):

| Argument | Does |
| --- | --- |
| `-lookupDictionaryFixture <fixture.json>` | Builds a dictionary from the test fixture (UI tests) |
| `-lookupDictionary <file.sqlite>` | Uses a dictionary file, e.g. one built with `build.py` |
| `-lookupDictionaryRelease unpublished` | Answers as if no dictionary has been released, without the network |
| `-readerDemo -readerDemoJapanese 1` | Demo reader whose first two pages carry Japanese drawn in code (vertical and horizontal bubbles, a sound effect) |
| `-readerLookUp 1` | Turns the Look Up setting on in the demo reader |
| `-readerDemoPageFiles "<path>,<path>"` | Demo chapter 1 shows these image files (only freely licensed pages, e.g. Pepper&Carrot in Japanese; never commercial manga) |

UI tests: `LookupUITests` (iOS). Unit tests: `DeinflectorTests`,
`WordFinderTests`, `PageTextTests`, `LookupDictionaryTests`,
`LookupDictionaryReleaseTests`, `LookupDictionaryBuilderTests`.
Translation can only be checked on a real device: the simulator reports
Japanese as unsupported, so the Translate button doesn't show there.
