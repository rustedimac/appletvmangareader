# Japanese Look Up (iPhone and iPad)

Look Up is for reading manga in Japanese to learn the language. With it on,
holding a finger on a speech bubble shows that bubble's sentence with furigana, its
words, and a dictionary card for the word under the finger: the dictionary
form, how the printed form is built from it, the hiragana reading with its
pitch pattern, the meanings, a JLPT level (its ⓘ says where levels come from) and the kanji. The
page is never repainted or translated in place, and no text leaves the
device: recognition, word splitting and lookups all run on the iPhone or
iPad. The only network use is downloading the dictionary.
Korean pages work the same way, with a Korean dictionary ("Korean pages",
below).

Apple TV has no Look Up (no touch, and the TV is read from across the room).
The shared code in MangaCore (`Learner/`) still builds for tvOS.

Tests: docs/TESTING_GUIDE.md section 3.13.

## Using it

- **Always there, no mode** (John, 2026-12-01). A hold on Japanese text
  opens Look Up at any time; there is nothing to turn on, no button on the
  page and no marks on the bubbles. **Hold Text to Look Up** (last row of
  the reader options, and Settings > Default Reader Settings > All Readers > Japanese
  Look Up for every series) is on by default (`ReaderSettings.lookUp`,
  saved as `holdLookUp`; the old off-by-default `lookUp` switch from
  2026-11-30 builds is not read).
- **Nothing is read ahead** (John, 2026-12-02: "tap and hold should
  analyze the area tapped and show results … just like how text select
  works on apple photos app"). Pages are not scanned as they come on
  screen. A hold reads only the part of the page around the finger (half
  the page's width across, 0.6 of it down); if the bubble under the finger
  runs past that area's edge, the area grows around the bubble and is read
  again (up to 4 reads). What a hold read is kept for the reader session, so a second
  hold there opens at once. With VoiceOver running, pages are read whole
  as they come on screen, so each bubble can be an element that looks up
  its words.
- **Off means off.** With it off, no page is read and a hold does
  nothing (John, 2026-11-30; holds never bookmark since 2026-12-02).
- **Hold a bubble.** Taps always do what the tap zones say (turn the
  page, show the bars), on text too. A finger held still on a bubble for
  0.5 s (Settings > Default Reader Settings > All Readers > Japanese Look Up > Hold
  Time: 0.4 to 1.0 s, `LookupHold`; 0.8 s before 2026-12-05, saved 1.2
  and 1.6 s become 1.0 s) fills the bubble in once its text is read, and
  the panel opens at the word under the finger as soon as both the hold
  and the read are done (John, 2026-12-05: the hold took too long). No
  ring or other mark shows at the finger (John, 2026-12-06: the bubble
  box alone is enough). A hold never bookmarks (John, 2026-12-02). The same in
  the vertical reader and on a zoomed page (`ReaderPageMenu`,
  `LookupSession.spot(atScreen:)`,
  `WebtoonStripController.lookupSpot(atWindowPoint:)`).
- **Hold then drag** (John, 2026-12-04: "hold then drag should also work
  for text lookup", like text selection in Photos). Once the hold on text
  has lasted the page hold (0.4 s, `ReaderTouch.holdDuration`) and the
  bubble is filling in, the finger's moves belong to Look Up
  (`LookupSession.holdsTouch`): a move opens the panel at once, and the
  selection runs from the held word to the character under the finger
  (`LookupDrag.range`), tinted on the page while the finger is down. The
  card shows that whole run when the dictionary knows it as one entry
  (a compound the word splitter cut in two: ご機嫌 + 様 = ご機嫌様; it leads
  the word chips, selected), otherwise the word under the finger, so a
  drag also moves the card along the sentence (`LookupDrag.target`). Past
  the bubble's edge the nearest character counts; the drag stays in the
  held bubble. A light tick each time the card changes. Meanwhile the
  page doesn't swipe, the strip doesn't scroll and the reader doesn't
  close (`PagedReaderView.touchDrag`, `WebtoonStripController`'s pan
  delegate). Nothing moves under the finger: the page moves clear of the
  sheet when the finger lifts, and a side panel opened by the hold floats
  over the page's trailing edge until then, taking its place beside the
  page on lift (`LookupSession.openedUnderFinger`). A
  move before the page hold passes is a swipe or scroll, as before.
- **The panel:**
  - iPhone upright and narrow windows: a sheet at 45 % of the height that
    can be pulled up to full height. The page stays live above it (hold
    another bubble or swipe the page; a tap on it closes the panel).
  - iPad upright: the same panel drawn along the bottom of the screen; on a
    wide iPad the words keep to a 700 pt column centred in the panel, the X on its trailing edge.
  - Any window on its side at least 700 pt wide (iPad, and iPhone turned
    sideways): a 380 pt side panel on the right, with a close button.
  - When the sheet or bottom panel would cover the held bubble, the page
    moves up just enough to clear it (never past the top of the screen);
    the reader's bars stay where they are.
    While the panel is up, the reader's page background fills the screen
    behind the page, so the screen behind the reader never shows below a
    raised page (John, 2026-12-14).
- In the panel: tap a word chip to see its card; **Could also be** offers
  the other dictionary entries the printed form can be (分かって: 分かる or
  分かつ). **Speak** reads the sentence or the word with the chosen
  Japanese voice (Voices, below); while it plays, that button's speaker is
  filled, and a second tap stops it (John, 2026-12-03). Speak reads the
  readings shown over the kanji, not the bare kanji: a voice left to guess
  read 三次元 as a name (みよしもと) (`WordFinder.spokenText`). **Translate Sentence** shows when the
  system can translate Japanese into the target language on this device
  (not in the simulator): Apple's on-device translation, the high-fidelity
  model on iOS 26.4 devices with Apple Intelligence. The **language button**
  beside it (same height) picks the target language (below). Long-press the
  sentence to copy it.
- Readings are hiragana only, never romaji. Sound effects (ゴゴゴ) and names
  the dictionary doesn't know show as plain text, not chips.

## Saving words and phrases

**Save Word** under the word card's details and **Save Phrase** beside Speak
and Translate Sentence put the word, or the whole bubble, in Collection >
Word List with the page it came from (docs/WORD_LIST.md). The button shows the
Word List's book, filled once saved; its label says Saved, or Add This Page
when the word was saved from another page.

## Share Panel and Share Text

- **Share Panel**, the button beside Save Phrase in the Look Up panel, opens a crop screen on the page around the held bubble
  (`SharePanelEditor`). Text of a book or a PDF has no page picture, so the button isn't there. A frame sits around the bubble with room to spare
  (half the bubble's shorter side on every side, at least 0.08 of the page
  width, and at least 0.4 of the page wide and tall), kept on the page.
  Drag a corner to resize it (never below 0.12 of the page width) or drag
  inside it to move it (`SharePanelCrop` in MangaCore). The crop is taken
  from the page picture itself at full resolution, not from the screen, so
  zoom and split pages don't matter.
- **Panel borders.** When the crop screen opens, Vision's rectangle
  detection (on the device) looks for drawn panel borders in the picture
  (`SharePanelBorders`). If one holds the bubble (at least 0.8 of it, since
  bubbles often break the border), is at least 4 times the area of the
  bubble's text (so not the drawn balloon around it) and less than 0.9 of
  what the screen shows, the smallest such panel becomes the frame (the
  outer edge where Vision finds both edges of a thick line), 0.01 of the
  width outside its border so the drawn line stays in, unless the frame was
  already moved. A dragged corner within
  0.03 of the width of any found border lands on it. With no border found
  the padded box stays.
- **Vertical reader.** The held page is joined to the chapter's pages above
  and below it that are still kept, each at the widest one's width
  (`SharePanelStack`), so a crop can run across the seams between a strip's
  images. When the picture (joined or not) is taller than two widths, the
  crop screen shows a window 1.5 widths tall around the bubble.
- **Sentence** and **Word** under the picture choose what the card carries
  besides the crop: the bubble's sentence (on by default) and the selected
  word with its reading and first meanings (off by default).
- **Share** makes the card (`ShareCard`): the crop framed by the logo's
  corner brackets, the chosen text, "Series · Chapter · p. N", and the
  ato。 mark, on the brand's midnight ground with ivory text whatever the
  app's appearance. It is a 1080 px wide PNG with no link, no address and no
  other data, handed to the system share sheet. Sharing closes the crop
  screen; Cancel goes back to the panel.
- **Share Text**, in the sentence's long-press menu beside Copy Sentence,
  shares the bubble's sentence as plain text.

Any page the reader can open can be shared this way; nothing else is
checked. Apple TV has no Look Up and no Share. Share Panel asks the feature
gate (`FeatureAccess`, `.sharePanel`), which every build answers
"unlocked"; UI tests pass `-featureGate locked` to see the locked state: the
button is gone and the sentence's menu says so in one line. UI tests pass
`-sharePanelCardPreview` to show the finished card on screen in place of the
share sheet, which runs outside the app and doesn't show in screenshots.

## Camera Look Up

Look Up on a printed page: **Look Up a Photo**, the floating camera button
at the bottom trailing corner of Collection > Word List, opens a full screen where the person takes a
photo of a page (**Take Photo**, on devices with a camera) or picks one
(**Choose Photo**, the system photo picker, which needs no permission). A
tap on Japanese text in the photo opens the same Look Up panel as in the
reader, on the bubble under the finger: words, readings, meanings, Speak,
Translate Sentence, the language button, Save Word and Save Phrase (saved
without a page to open) and Share Panel (no "Series · Chapter" line).
`CameraLookupView` uses its own `LookupSession` and the reader's panel
(`View.lookupPanel`) and page marks (`LookupPageOverlay`).

- **Private and offline.** The photo is kept in memory while the screen is
  open, never saved to the library or the app, and never sent anywhere;
  the text is read on the device as on a page. With the dictionary on the
  device it works in Airplane Mode. The camera prompt says so
  (`NSCameraUsageDescription`).
- **The photo** is drawn upright and at most 2,400 px on its long side
  (`CameraPhoto`), so a 48 MP photo reads like a manga page. It fits the
  screen between the close and New Photo buttons.
- **A tap, not a hold.** Taps don't turn pages here, so a tap reads the
  area under it (`LookupSession.read(at:)`, as a hold does in the reader)
  with a spinner meanwhile. A tap off text closes an open panel, or else
  the line under the photo says no Japanese text was found there.
- **Errors:** camera refused (a line and Open Settings), a photo that can't
  be opened, the dictionary not downloaded yet (the panel's usual prompt).
- **New Photo** (top right) takes or picks another photo; the panel closes.
- The language picked in the panel becomes the default, as in the Word List.
- Gated: `GatedFeature.cameraLookUp`, unlocked in every build. With
  `-featureGate locked` the button isn't shown. UI tests pass
  `-cameraLookUpSample` to open on the demo's code-drawn Japanese page, since
  the simulator has no camera.
- Not on Apple TV (no camera).

## PDF text

On iPhone and iPad a PDF page with real text (not a scan) has its words
picked from the PDF itself (`App/Sources-iOS/PDFTextSelection.swift`,
PDFKit), with Look Up on or off. The page on screen stays the drawn
picture; a hold maps the finger's point on it to the PDF page (crop box,
rotation) and asks PDFKit for the word there.

- A hold on a word picks it after 0.45 s (as on book text), with a tap of haptics.
  Dragging on stretches the pick word by word (hold then drag: the page
  doesn't turn, scroll or close meanwhile).
- On lift, the menu above the lines offers Copy, Highlight (Edit
  Highlight when the words are inside one; BOOKS-AND-PDF.md, "PDF
  highlights"), Look Up (the panel book text uses) and Share. A touch anywhere else, a page turn or another
  chapter drops the pick; the touch that drops it does nothing else.
- Only a PDF the app holds whole on the device has words: the `book.pdf`
  beside drawn pages (Kavita, OPDS, Calibre, folders, once downloaded) or a
  `PDFFileSource` file already on the device. A Komga PDF (page pictures)
  or one still downloading reads the picture instead, as below.
- A page with no words at all (a scan): with Look Up on, the hold reads
  the picture (OCR) as on a manga page; when that finds nothing, or with
  Look Up off, the first such hold in a chapter says "No text to select
  on this page".
- Apple TV has no PDFKit and no selection.

## Target language

Everything in the panel can be in another language than English (John,
2026-11-30): **Translate Into** in Settings > Default Reader Settings >
All Readers > Japanese Look Up is the default (Device Language unless changed: the
first preferred language that isn't Japanese, else English), and the
language button beside Translate Sentence changes it, and the pick sticks
until the next one (John, 2026-12-03): it becomes the default and the open
series' setting, so every series opens with it. It is a reader setting
(`ReaderSettings.lookUpLanguage`). What follows it:

| Part | In the target language? |
| --- | --- |
| Translate Sentence | Any language Apple's Translation framework translates Japanese into on the device. The first time, the system offers its language download; offline before that, the panel says so. When the device can't translate into the language at all, the panel says that instead of showing the button. |
| Meanings | JMdict has meanings in **Dutch, French, German, Hungarian, Russian, Slovenian, Spanish and Swedish** besides English, for fewer words than English, **Korean** comes from the Basic Korean Dictionary (KRDict, below), and **Vietnamese, Thai, Indonesian, Mongolian and Arabic** come through KRDict's Korean words, each meaning marked "via Korean" with the Korean word. Each is a separate optional download (a few MB, below). Picking one of these with the panel's language button starts its download right away, and the card switches to it when it lands (John, 2026-12-04: changing language should bring up that language's dictionary); the card also offers it. A word with no meaning in that language shows English and says so. |
| Meanings, other languages | No open Japanese dictionary has meanings in these (Chinese, Italian, Portuguese and the rest; checked 2026-12-13). Korean words KRDict doesn't cover are handled the same way. When Apple's on-device translation from English is installed, the card translates its meanings at once, shows them first, marked "Machine translation", says there is no dictionary in that language, and folds the English meanings under **English meanings**. Before the translation model is downloaded, the card shows English with **Translate Meanings** (the system asks before downloading). |
| Part-of-speech names, usage notes, Common word, JLPT, kanji details, Speak, Translate Sentence and the panel's other words | Translated for English, German, French, Spanish, Dutch, Swedish, Russian, Hungarian, Slovenian, Italian, Portuguese, Korean and Chinese (simplified and traditional) (`LookupText`). Other languages show these words in English. |
| Kanji meanings (KANJIDIC2) | French, Spanish and Portuguese where KANJIDIC2 has them (about 2,000 to 2,500 kanji each, mostly school kanji), in the main dictionary file; otherwise English, with a note on the card. |
| The "集めてる = 集める + て-form" line | English, with a note on the card. |

A translation has a speaker button that reads it with the best installed
voice for its language.

## Words the dictionary doesn't know

Every Japanese word of the sentence is a chip in the panel (John,
2026-12-04: one kanji pair was plain text). A word the dictionary doesn't
know (a name, a rare word, a sound effect, or a misread) has a dashed
outline; its card says so and lists its kanji, so a misread shows itself
(潤 "wet" where the page has 猥).

**Word colours.** Chips are tinted by the word's JLPT level (John,
2026-12-05): N5 green, N4 teal, N3 blue, N2 purple, N1 pink, a light wash
with an outline so the text stays primary and reads in Light and Dark.
Words without a level stay grey. Colour is never the only cue: VoiceOver
reads the level as the chip's value, and the ⓘ at the end of the row
explains the colours, the dashed outline, and where the levels come from.

**Word Chip Colors** (Settings > Default Reader Settings > All Readers > Japanese Look Up >
Word Chip Colors, a page that shows sample chips under each choice; one
setting for the whole app; John, 2026-12-07) picks what the tint means: Part of
Speech (the default since 2026-12-07; `LookupWordKind`, from the
entry's first meaning: noun blue, verb green, adjective purple, adverb teal;
particles and expressions stay grey; cool hues only, since orange means
progress and red problems), JLPT Level (above), or None (every chip grey). The chip's VoiceOver
value and the ⓘ legend follow the choice, the legend's title included
("Word colors: part of speech", "Word colors: JLPT level", or just "Word
colors"); the card names the level and the part of speech in text either way.

**Saved words.** A word already in the Word List carries its book
(`character.book.closed.fill`) after the text, in any colour or state,
matched by dictionary entry so another spelling of it counts too.
VoiceOver adds "Saved" to the chip's value, and the legend lists it.

**Furigana mends misreads.** The furigana recognition finds is kept out of
the sentence but stays with the bubble (`PageTextBubble.furigana`, page
text version 6), on the characters it sits beside. Where the printed
reading isn't a reading of what was read, but is the reading of a word of
the same length that shares the other kanji (at most one kanji in two
differs), the word is mended: 卑潤 beside ひわい reads as 卑猥. The card
says what was read and which furigana mended it (`WordFinder.mend`).

## Voices

Speak uses `AVSpeechSynthesizer`. Apple lets apps use the voices
`AVSpeechSynthesisVoice.speechVoices()` lists: the compact default voice and
the **Enhanced** and **Premium** voices a person downloads in the Settings
app > Accessibility > Read & Speak (Spoken Content on older iOS) > Voices.
**Siri's voices are not available to apps**: `speechVoices()` doesn't list
them, so the Japanese Siri voice can't be offered (checked again
2026-12-02 after John asked for it). A Personal Voice needs its own
permission and isn't offered either. The **Eloquence** voices (Eddy, Flo,
Grandma, Reed, Rocko, Sandy, Shelley and the rest, identifiers
`com.apple.eloquence.*`) are left out of the picker and the automatic
pick: they are robotic screen-reader voices, and "Best Installed" chose
Eddy on John's iPhone (2026-12-02). A voice chosen before that goes back
to Best Installed. With no usable Japanese voice at all, the panel's
Speak opens the Voice page, which says how to download one and has an
**Open Settings** button (it opens this app's page in the Settings app;
Read & Speak > Voices has no public link). Look Up picks the best installed
Japanese voice (Premium, then Enhanced, then default) unless one is chosen
(the same pick as Read Aloud's Japanese voice, docs/READ_ALOUD.md)
in Settings > Default Reader Settings > All Readers > Japanese Look Up > **Voice**, which
also sets the speaking rate, has a **Korean Voice** picker and a Korean
sample for Korean pages (same rules, key `voice.ko`), plays a sample, and says how to download a
better voice when only the default one is installed (there is no public
link straight into that Settings page). One setting for the app
(`LookupVoices`), not per series.

## Which iOS

The app needs iOS 26 (docs/IOS.md), so horizontal and vertical text are
read on every supported iOS (iOS 18's text recognition returned nothing
for vertical columns, which is one reason the minimum went up).
Translate Sentence uses the system's download sheet route, and from
iOS 26.4 the high-fidelity model where Apple Intelligence is on.

## How it works

| Step | Where | Notes |
| --- | --- | --- |
| Read the page | `PageTextRecognizer` (iOS) | Vision's `RecognizeTextRequest`, accurate level, Japanese. It reads vertical columns, which the older `VNRecognizeTextRequest` can't (see Which iOS). Nothing is read ahead: a hold reads the area under the finger (`PageTextRecognizer.text(in:…)`, `LookupSession.read(at:)`), drawn at twice its size first (raw pages are often narrower than the screen and their columns ~28 px wide: over 122 bubbles from 9 series the character error rate fell from 4.9% to 4.2% and lost columns from 5 to 4, 2026-12-03), never cached on disk. Lines are grouped into bubbles by the drawn balloon around them (`BalloonFinder`: the light region inside the outline, found by filling outward from each line), so a bubble whose columns start at different heights reads whole and neighbouring balloons stay apart; text outside a closed outline falls back to the lines' positions. Only with VoiceOver running is a page read whole (and cached) as it comes on screen. |
| Long strips | `PageTextTiling` (MangaCore) | A page taller than 1.5 screens is read in tiles 1.5 screens tall with 20 % overlap; a line two tiles both read is kept once. The vertical reader keeps pages as column-width tiles (`WebtoonPageImage`); `WebtoonLookup.render` draws one scan tile at a time from them, never one huge bitmap. |
| Group into bubbles | `PageTextGrouping` | Vertical columns read right to left, horizontal lines top to bottom; lines without Japanese are dropped. Only lines whose characters are about the same size join (a caption's big lettering and the small narration beside it stay two texts). Furigana (small kana-only lines on a column's right or above a row, `separatingRuby`) is left out; when a page has any, `PageTextRecognizer` paints it white and reads the page again, because furigana pressed against a column also garbles the column's own reading. iOS 27 can read a tight vertical bubble across its columns, as a stack of short rows ("を明", "集日", …); a stack of 3 or more equally short rows that is taller than wide is rebuilt into columns from its characters' boxes (`columnsFromRows`). |
| Cache | `PageTextCache` | In memory and in Caches/LookUpPageText under a hashed page key, trimmed by size; `PageText.currentVersion` redoes older entries. A guest keeps nothing on disk. |
| Hold → character | `ReaderPageMenu`, `LookupSession.spot(atScreen:)`, `LookupSession.read(at:)`, `PageTextBubble.characterIndex` | The overlay takes no touches and draws nothing until a hold finds text. Each page overlay reports where it sits on screen (it moves with page turns and zoom), and each loaded page hands its picture to the session (`register(page:source:)`, the newest 6 kept). A finger that comes down starts a read of the area under it; if a bubble lies within 6 pt of the finger, it fills in over what is left of `LookupHold.duration` (no extra wait after a read that outlasted the hold) and the panel opens unless the finger moves 10 pt. Each read is one recognition pass; when it finds furigana, a second pass with the furigana painted out (`PageTextRecognizer.heldText`, `refine`) runs after the panel opens and replaces the panel's text only when the text differs and nothing was picked, spoken or translated on the panel yet. The recognizer is warmed up once per launch when a reader page registers (`PageTextRecognizer.warmUp`). Timings are logged (category LookUp: each read's ms, the open time). Moving the finger, or lifting it before 0.4 s, stops the read; a finger lifted after that while the text is still being read lets the read finish, and Look Up opens then if it found text (reads take about half a second each in the simulator; the log shows the device's). A hold off text does nothing, and its release (after 0.4 s) doesn't count as a tap. A read area grows by half the page's width on each side the held bubble runs into, up to 3 times. The vertical reader is UIKit: the hold asks `WebtoonStripController.lookupSpot(atWindowPoint:)`, and `WebtoonLookupLayer` (hosted in each strip page) hands over the page's tiles and draws the highlight. |
| Split into words | `WordFinder` | Longest dictionary match at each position, with a few rules so particles don't swallow the next word, counters and context readings follow the tokenizer's hint, and kana-only words get no furigana. |
| Conjugations | `Deinflector` | Rule tables written from grammar references for this app (no GPL/AGPL code copied): godan, ichidan, する / 来る, polite forms, て-form auxiliaries, colloquial contractions (てる, とく, ちゃう), い-adjectives. The card says how the form is built: "集めてる = 集める + て-form + progressive (てる)". Slang and emphasis: an ee-slur (すげー → すごい), a drawn-out ending (あついー), and, only when the printed form is no word at all, a stretch inside the word (`stretchedSpellings`): extra っ (あっっつい, only adjectives, adverbs and exclamations), mid-word ー / 〜, a small vowel repeating the one before (すごぉい), a final kana written small (おいしぃ), a kana said three times (すごいいい). The card says "あっっつい = あつい, stretched for emphasis". |
| Card | `LookupCard`, `LookupPanel` | Readable part-of-speech names (never tag codes), Tokyo pitch pattern drawn over the reading, JLPT level as a plain "JLPT N3" with an ⓘ that explains the source once (no official lists since 2010; Jonathan Waller's lists; John, 2026-12-03), up to four meanings per kanji; a tap on a kanji opens its page (`LookupKanjiDetail`): every meaning, on and kun readings, strokes and grade, and up to 12 common words written with it, shortest first (`LookupDictionary.words(containing:)`, a scan of the forms, off the main thread). One level only (John, 2026-12-07): nothing on the page opens another, so the close button or one swipe down is back on the card. Under the character, its **stroke order** (`LookupStrokeOrderView`): KanjiVG's strokes drawn in one by one (0.45 s each, on a clock started when the page shows it), the current stroke in the accent colour over a faint copy of the whole character, each numbered as it starts, with a Replay button that starts again from the first stroke at any point; Reduce Motion shows the finished drawing. The strokes are their own small download (below), fetched the first time a kanji page opens; until then, or offline, the section is left out. |

## Meaning in context

JMdict lists a word's meanings in a fixed order, and the first is often not
the one the sentence uses. The card puts the meanings that likely fit first,
under **In this sentence (likely)**, with the rest folded under **Other
meanings (n)**: one tap opens them, nothing is hidden, and every meaning keeps
its dictionary number. "Likely" because each layer can be wrong. Layers, all
on the device:

1. **Grammar** (`SenseFit`, every device). How the word is built and the word
   after it say how it is used: conjugated as a verb or い-adjective, with
   する, the adverbial く, before な (な-adjective), before の (noun or
   の-adjective), before を / が / は / も / へ (noun), before the copula
   (noun or な-adjective), or straight before a verb or adjective with no
   particle (adverb: 結構おいしい, 大分疲れた). The fitting senses lead only
   when the first sense doesn't fit (otherwise the usual order already
   leads with one); senses whose tags say nothing (expressions, meanings in
   another language without tags) always count as fitting. When the best
   entry has no sense of that kind and another candidate has, that one
   comes first (大分 before a verb is だいぶ, not the place name). Grammar
   can't tell 暑い from 熱い or 厚い (all い-adjectives); the next layers can.
2. **Translation** (`TranslationMatch`, iOS 26 with Japanese and English
   translation already on the device; never offers a download, not in the
   simulator). When a hold opens a bubble, it is translated into English in
   the background (`LookupTranslation.translateInstalled`, the better Apple
   Intelligence model on iOS 26.4 when it is there), once per bubble text.
   Each sense scores the best share of one of its glosses' words found in
   the translation (lower case, gloss notes in brackets dropped, a plain
   English stem, little words like "the" ignored); the top senses among
   those the grammar allows lead when they match at least half a gloss and
   not every sense ties. If the best entry has no sense in the translation
   and another candidate has, that one shows (あつい with "hot" is never
   厚い, "thick"); a candidate you pick by hand stays. Only English meanings
   are matched (the card shows the grammar pick for meanings in another
   language). The line under the pick says which layer chose it.

3. **Apple Intelligence** (`ModelPick`, `OnDeviceSensePicker`; iOS 26 on a
   device with Apple Intelligence turned on; Settings > Default Reader
   Settings > All Readers > Japanese Look Up > Apple Intelligence, one setting
   for the whole app, off by default, hidden on other devices; John,
   2026-12-07: an extra for those who want it, everything else works
   without it). The model gets
   the bubble, the word, and every sense of the same-reading entries that
   fits the grammar, numbered (at most 16, three glosses each), and answers
   a number through guided generation (`@Generable`, greedy sampling,
   permissive guardrails so comic text isn't refused). Asked once per word
   of a bubble, in the background (`LookupSession.precompute`): when a hold
   opens a bubble, every word of it is asked in turn, the held word first,
   after the translation; a tap on a chip the queue hasn't reached moves it
   to the front. The model is prewarmed when the panel opens. Its answer
   leads the card and moves it to that entry. Nothing leaves the device; simulators can't run the model.
   The model first writes the sentence and the word's meaning in English,
   then the number (`.reasoned`): on the benchmark's 10 made-up sentences it
   got 8 right against 6 for the bare number, at about 0.6 s a pick warm
   (M4 Pro Mac, macOS 26, 2026-12-03; first pick about 0.6 to 1.3 s). Letting
   the stated meaning override the number (`.reasonedMatched`) got 7.

**Meanings show once, settled.** While the background translation or the
model is still working on the selected word, the card shows its word with
grey bars where the meanings go (`LookupSession.meaningsSettling`, at most
`settleLimit`, 1.5 s), then the meanings in their final order. Once a word's
meanings have shown, a late answer never reorders them (John, 2026-12-07:
the card jumped as the pick landed after a tap); it is kept for the next
time the word opens. With neither layer running (the simulator, no
installed translation, Apple Intelligence off) the meanings show at once.

**Same reading, can't tell** (`LookupCandidates.undecided`, John
2026-12-03: "it can just show all 3"). When common entries read the same and
score within 1 of the best (あつい: 暑い, 熱い, 厚い; はし; かう), fit the
grammar, and the translation doesn't single one out, the card starts with
"Same reading, could be any of these": up to four rows, each the word and its
first meaning, the shown one ticked; a tap shows that entry's card. A
translation that matches some of them keeps only those ("hot": 暑い and 熱い).
"Could also be" lists the remaining candidates.

## The dictionary

The app downloads one SQLite file (about 20 MB, 65 MB installed) the first
time Look Up needs it, and checks for a newer one once a month while Look Up
is in use. Settings > Default Reader Settings > All Readers > Japanese Look Up >
Dictionary shows it, deletes it, and links to **Meanings in Other
Languages** (download or delete each language's file) and **Dictionary
Sources**, the credits screen the licences ask for.

**Sources and licence.** The database is built from:

- **JMdict** (words) and **KANJIDIC2** (kanji), property of the Electronic
  Dictionary Research and Development Group, used under the Group's licence
  (CC BY-SA 4.0, https://www.edrdg.org/edrdg/licence.html), via the
  jmdict-simplified JSON files.
- **Kanjium** pitch accents by Uros O. (CC BY-SA 4.0).
- **JLPT levels**, unofficial (no official lists since 2010): Jonathan
  Waller's JLPT Resources (CC BY), as prepared by stephenmk
  (yomitan-jlpt-vocab, CC BY-SA 4.0).

**Stroke order** is a separate file, `learner-strokes.sqlite.gz` (manifest
`learner-strokes.json`, schema `LookupStrokeSchema.version`), built from
**KanjiVG** (© Ulrich Apel, CC BY-SA 3.0, https://kanjivg.tagaini.net):
each character's strokes as SVG path data in writing order, on KanjiVG's
109 × 109 grid. It keeps KanjiVG's licence; the app's code doesn't take it
on, because the drawings are never built into the app. The credit shows
under every drawing and in Dictionary Sources. The test inputs
(`tools/learner-dict/testdata/kanjivg.xml`, `Fixtures/LookupDictionary/strokes.json`)
are made-up drawings, not KanjiVG's.

The database file is therefore **CC BY-SA 4.0**, separate from the app's
source code: it is never compiled into the app, and `NOTICE.md` travels
with every release of it. The test fixture
(`Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary`) is a
small extract under the same licence.

**Building and publishing.** The `learner-dict.yml` workflow in the public
repo `rustedimac/ato-reader-downloads` runs on the 3rd of each month (and by
hand), with the builder from this repo: `tools/learner-dict/fetch_sources.sh`
downloads the sources, `tools/learner-dict/build.py` builds
`learner-dict.sqlite.gz`, `learner-dict.json` (the manifest) and
`NOTICE.md` (plus `learner-strokes.sqlite.gz` and `learner-strokes.json`
when `kanjivg.xml` sits next to the JMdict input, as `fetch_sources.sh` leaves it), a check opens the result, and the files go to a dated release
`learner-dict-YYYYMMDD` and to the fixed release `learner-dict-latest` the
app reads, both in that repo. (Releases up to 2026-12-04 are in this repo;
builds that predate the move still read them.) The database is uploaded before the manifest, so the manifest
never names a file that isn't there yet.

**One index of every pack.** `learner-index.json` in `learner-dict-latest`
lists every file there: its name, languages (the one read, then the one it
is explained in), licence, credit line and its own signed manifest (size,
checksum). `tools/learner-dict/index.py` writes it from that
release's manifests with this run's new ones over them, before anything is
uploaded, so a month without
KRDict keeps the published Korean files listed. It holds the licence and
credit of each kind of pack; a pack it doesn't know stops the run. The app
reads only the index (`LookupPackIndex`): for sizes, downloads, Meanings in
Other Languages and the Files section of Dictionary Sources. It keeps the
last one on the device for offline use. The credits above Files are built
into the app, so they show without the internet. The manifest beside each
file stays published for builds that predate the index.

To build one locally (about 10 s):

```bash
tools/learner-dict/fetch_sources.sh sources
python3 tools/learner-dict/build.py --jmdict sources/jmdict-eng.json --kanjidic sources/kanjidic2-all.json --pitch sources/accents.txt --jlpt sources/jlpt --out out
```

**Installing** (`LookupDictionaryFiles`, `LookupModel`). The pack's manifest must
carry this build's schema version (`LookupDictionarySchema.version`;
otherwise "The dictionary needs a newer version of the app.") and name a
plain file in the same release, never a path or address. The download is
unpacked as a stream, its SHA-256 checked, and it must open as a
dictionary before it replaces the installed one; a bad download leaves the
working dictionary alone. Until the first release is published the app
says "Dictionary isn't available yet. Try again later."

**Signed releases.** The checksum comes from the same release as the file,
so on its own it only catches a damaged download. Every manifest (the
dictionary's, each meaning language's and the stroke order's) also carries
an Ed25519 `signature` of its schema, version, file name, size and SHA-256
(`LookupDictionaryManifest.signedText`), so it vouches for the database
too. The release build signs them with `tools/learner-dict/sign_manifests.py`
using the secret `LOOKUP_SIGNING_KEY` of `ato-reader-downloads`, and checks
each signature against `tools/learner-dict/signing-key.pub` first, so a
wrong secret fails the build. The app holds the same public key
(`LookupDictionaryRelease.signingKey`) and leaves out any pack in
the index without a good signature (`LookupPackIndex.verified`, shown as not available yet; the
installed dictionary keeps working). A new key needs an app update with the
new public key. A copy of the private key is in the maintainer's login
keychain.

### Meanings in other languages

The same workflow builds one small file per JMdict meaning language from
jmdict-simplified's all-languages JSON (`build.py --jmdict-all`):
`learner-gloss-<code>.sqlite.gz` and its manifest `learner-gloss-<code>.json`
(codes: dut, fre, ger, hun, rus, slv, spa, swe), schema `g1`
(`LookupGlossSchema`). Non-English meanings in JMdict are senses of their
own, usually without parts of speech; a sense without them borrows the
English senses' when those all agree. The app downloads a language the
first time a card asks for it, or from Meanings in Other Languages, keeps it beside the dictionary
(`LookupDictionaryFiles(kind: .glosses)`), and reads it with
`LookupGlossDictionary`. Same licence as the dictionary.

**Korean** (`kor`) comes from KRDict, the Basic Korean Dictionary
(한국어기초사전) of the National Institute of Korean Language, CC BY-SA 2.0 KR
(`build.py --krdict`). Each Korean word in KRDict lists its Japanese
equivalents with their readings (`たべる【食べる】。くう【食う・喰う】`); the
builder reads that the other way round. A JMdict entry gets a Korean word
when the equivalent names one of the entry's written forms and, if it gives
a reading, one of its readings; a reading alone counts only when it fits a
single entry; `〜する` and `〜だ` equivalents also match the noun's する verb
or な-adjective entry. Each Korean word is one sense (no parts of speech:
they would be the Korean word's), easiest KRDict level first, at most 6,
with KRDict's Korean explanations of the matching senses as its notes. The
file keeps KRDict's licence (Dictionary Sources and NOTICE.md say so).
`fetch_sources.sh` downloads KRDict's full JSON each run
(`krdict.korean.go.kr/dicBatchDownload?seq=223`, no sign-in); if that fails
the build goes on without Korean and the published Korean file stays.
Each Korean meaning also carries KRDict's Korean explanation of that sense
(`LookupSense.explanations`, JSON key `e`), shown under the meaning.

**Vietnamese, Thai, Indonesian, Mongolian and Arabic** (`vie`, `tha`, `ind`,
`mon`, `ara`) come through Korean: KRDict gives each Korean word human
translations in these languages, so a JMdict entry matched to a Korean word
(as above) gets that word's translations. Each sense names the Korean word
it came through (`LookupSense.via`, key `v`), and the card shows it under
the meaning ("via Korean 먹다"). Same files, schema and licence as the Korean
meanings; the manifest's `via` is `kor`.

**Chinese** (`zho`, for both Chinese targets) comes from the Japanese
entries of Chinese Wiktionary (維基詞典), CC BY-SA 4.0, as Kaikki.org's
wiktextract JSONL (`build.py --zhwikt`, code in `tools/learner-dict/chinese.py`).
Only Wiktionary's dictionary entries are used, the ones with a part of
speech and senses; entries wiktextract can't place (`pos` "unknown"),
redirects, romanizations and kana tables are left out whole. A meaning that
only points to another word ("X的另一種寫法", "Y的連用形", a short form, a
surname's spelling) is left out, a pointer before a colon is cut off, and a
meaning that still holds kana (a grammar note in Japanese) is left out. Each
entry is matched to JMdict like a KRDict equivalent: its written form and
the reading its ruby gives, or a kana word alone when it names one entry;
without a reading a kanji spelling counts only when it fits one entry (辛い
alone could be からい or つらい). Grammar-form pointers are told by their names
(連用形, 未然形…), so meanings like 三角形 or 地形 stay. Once converted to one
script, a meaning written both ways (貓, 猫) shows once.
About 8,950 of JMdict's 22,700 common entries get Chinese meanings (0.7 MB
download). Wiktionary mixes simplified and traditional characters, so the
card converts the meanings to the reader's script on the device
(`LookupChineseScript`, ICU's Traditional-Simplified transforms).
`fetch_sources.sh` downloads both files (pages filed under 日语 and under
日語); if that fails the build goes on without Chinese and the published
file stays. A word without a Chinese meaning keeps the English ones and
the on-device translation offer, as before.

### Korean dictionary (reading Korean)

The same `--krdict` run also builds a Korean-to-other-languages dictionary
(`tools/learner-dict/korean.py`). The reader uses them on Korean pages
("Korean pages", below).
Like every dictionary here they are downloads only; none ship in the app.

- `learner-ko.sqlite.gz` + `learner-ko.json`, schema `ko1`: every KRDict
  word (lexical unit 단어), as JSON in table `entry(id, json)`: `w` word,
  `h` homonym number, `p` part of speech, `l` level (0 초급, 1 중급,
  2 고급), `o` origin (hanja such as 學校, or a loanword's source),
  `r` pronunciation, `s` senses (`d` Korean definition, `x` up to two
  examples). Table `form(text, entry)` maps the headword (without the
  hyphen of an affix such as -었-) and KRDict's own conjugated forms
  (먹어, 들으니, 추워) to the entry.
- `learner-ko-<code>.sqlite.gz` + `learner-ko-<code>.json`, schema `kg1`,
  one per KRDict language (eng, jpn, zho, fre, spa, rus, mon, vie, tha,
  ind, ara): table `gloss(entry, json)`, a list in sense order of
  `{"g": [meanings], "d": "explanation in that language"}` or null where
  KRDict has none.

The workflow publishes a file only above `--min-korean-entries` words
(40,000); below that last month's files stay.

MangaCore reads these files with `KoreanDictionary` (entries by printed
form), `KoreanGlossDictionary` (one language's meanings, sense by sense)
and `KoreanWordFinder`, which looks a printed word up as written, then
through `KoreanDeinflector`, then by shorter starts of it. The deinflector
takes off noun particles (은, 에서, 를, ...), the 이다 copula (이에요, 입니다),
sentence endings (다, 요, ㅂ니다/습니다, the 해 form), connectives (고, 서, 면,
니까, 지만, ...), modifiers (는, ㄴ/은, ㄹ/을) and the past, future and
honorific infixes (었, 겠, 시), and undoes the irregular stems (ㄷ, ㅂ, ㅅ, ㅎ,
르, 으 dropping, ㄹ dropping). Its rules overgenerate; only forms the
dictionary has are kept. Against KRDict's own 22,233 conjugated verb and
adjective forms it finds the headword for 99.9% (the rest are mostly
typing slips in KRDict). Each match lists the endings taken off
("past (었)", "polite (요)").

## Korean pages

Look Up also reads Korean (KRDict words, explained in the panel's language).

**Which language a page is.** Each series has a **Page Language** setting
under Look Up (reader menu, and Default Reader Settings for the global
default): Automatic, Japanese or Korean (`LookUpPageLanguage`). Automatic
reads the page as Japanese first and stops there when that read is mostly
kana (a quarter or more of its Japanese characters) with a mean confidence
of 0.5 or more (`japaneseIsSure`). Otherwise it reads the page as Korean
too and keeps the read with more of its own script (kana and kanji, or
Hangul), each line weighted by its confidence; Japanese wins ties
(`prefersKorean`), so a kanji-only bubble stays Japanese. Japanese
recognition often reads Hangul as nothing, so an empty Japanese read still
gets a Korean one (`PageTextRecognizer.firstLines`). Changing Page Language
forgets what was already read on the page. Korean skips
the second, furigana read. Korean lines keep their spaces
(`PageText.withoutSpaces`), so words stay apart.

**Words.** `KoreanWordFinder.segment` splits a held line at spaces, and
splits a word again where a known word starts it; `tokens` turns that into
the panel's chips. A word is looked up as written, then through the
deinflector, then by shorter starts down to two syllables ("X: part of Y").
Matches are ranked: real words before affixes, fewer endings taken off, a
form KRDict lists itself, easier KRDict level, pronouns first.

**The card** (`LookupCard(korean:language:glosses:)`): the dictionary form,
how the printed form is built ("먹었어요 = 먹다 + past (었) + informal (어) +
polite (요)"), the pronunciation when it differs, the hanja or loanword
origin, the KRDict level (Beginner, Intermediate, Advanced), the part of
speech, and each sense with its meanings in the panel's language, the
explanation in that language, KRDict's Korean definition and up to two
examples. Korean Look Up has no JLPT, kanji or furigana. Speak and
Translate Sentence use Korean, Speak with the Korean voice picked on the
Voice page. Save Word and Save Phrase save to the Word List (docs/WORD_LIST.md):
a Korean word keeps its KRDict entry, level and meanings. With Word Chip
Colors set to JLPT Level, Korean chips take the KRDict level's colour
(beginner as N5 green, intermediate as N3 blue, advanced as N1 pink, with
its own legend); Part of Speech colours them by KRDict's part of speech.
Korean chips use Pretendard (Zen Kaku Gothic has no Hangul).

**Which meanings.** The panel's language picks the `learner-ko-<code>` file
(`KoreanDictionaryRelease.packCode`: English, Japanese, Chinese, French,
Spanish, Russian, Mongolian, Vietnamese, Thai, Indonesian, Arabic; Korean
shows the Korean definitions alone). Another language, or a file not yet
downloaded, shows English and says so; with no English file either, the
card shows the Korean definitions.

**Downloads** (`KoreanLookupModel`). Nothing Korean ships in the app. The
first hold on Korean text with no Korean dictionary shows a prompt in the
panel with the download size, and nothing downloads until Download is
tapped. Once `learner-ko` is in, the first card fetches the meanings file
for the panel's language. A card in a language whose file is
missing starts that download once a launch. Settings > Default Reader
Settings > Japanese Look Up > Korean Dictionary shows the base file and each
language's file with its size, to download or delete. Files come from the
same index, signing and checks as the Japanese ones.

## Testing in the simulator

Debug builds take launch arguments (the simulator reads the Mac's files):

| Argument | Does |
| --- | --- |
| `-lookupDictionaryFixture <fixture.json>` | Builds a dictionary from the test fixture (UI tests) |
| `-lookupDictionary <file.sqlite>` | Uses a dictionary file, e.g. one built with `build.py` |
| `-lookupPackIndex <index.json>` | Uses that index of packs instead of the published one (it must be signed) |
| `-lookupDictionaryRelease unpublished` | Answers as if no dictionary has been released, without the network |
| `-readerDemo -readerDemoJapanese 1` | Demo reader whose first two pages carry Japanese drawn in code (vertical and horizontal bubbles, a sound effect) |
| `-readerLookUp 0` or `1` | Turns Hold Text to Look Up off or on in the demo reader (on by default) |
| `-readerDemoPageFiles "<path>,<path>"` | Demo chapter 1 shows these image files (only freely licensed pages, e.g. Pepper&Carrot in Japanese; never commercial manga) |

UI tests: `LookupUITests` (iOS). Unit tests: `DeinflectorTests`,
`WordFinderTests`, `PageTextTests`, `LookupDictionaryTests`,
`LookupDictionaryReleaseTests`, `LookupDictionaryBuilderTests`.
Translation can only be checked on a real device: the simulator reports
Japanese as unsupported, so the Translate button doesn't show there.
