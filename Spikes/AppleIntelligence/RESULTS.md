# Results: on-device Japanese learner mode and Apple framework spike

Status (2026-11-29): finished. Learner-mode prototype, OCR benchmark, reading order, translation, language-model tests, harness app on three simulators and macOS are done. Not done: panel detection (bonus), image description, Korean beyond OCR and one translation run. This folder is a throwaway research spike and is never to be merged into `main`. Raw outputs (per-page OCR results, word lists, translations, model answers) were kept on the test machine and are not in the repository.

Test machine: MacBook Pro M4 Pro, 24 GB, macOS 26.6.2, Xcode 27.2 (iOS 27.2 SDK and simulator). Details and the full API inventory are in `PROBE.md`.
Timing caveat: other jobs were building and running simulators on this Mac the whole time (load average 46–169). Timings are medians of 3 repeats where stated, and are upper bounds.

Test material: Pepper&Carrot ep. 1–5 in Japanese and Korean (CC BY 4.0, text ground truth from the SVG sources), two National Diet Library books from 1918 and 1927 (public domain), one Korean webtoon strip from 공유마당, and 12 pages of ブラックジャックによろしく vol. 1 ("Black Jack" below; used for local measurement only: no page, crop, transcription or word list from it is in this folder, only aggregate numbers and a handful of single short examples). The Black Jack ground truth (106 text items) is a **manual transcription made by reading the page images**; 3 sound effects I could not read with certainty and 2 punctuation-only bubbles are left out of the scores.

---

# Part 1. Japanese learner mode

## Verdict in short

| Piece | Works on device? | Quality measured |
|---|---|---|
| Read a vertical speech bubble (Vision `RecognizeTextRequest`) | Yes, iOS 18+ | Typeset bubbles: 98–100% found, 2.6–3.9% character errors. Sound effects and handwriting: mostly missed |
| Map a tap to a character | Yes | Per-character boxes come with every line (`boundingBox(for:)`) |
| Find the word under the tap, undo the conjugation | Yes, own code | Word boundary right 96–97%, dictionary form 94–97%, reading 97–98%, right dictionary entry on top 92–94% |
| Dictionary | Yes, SQLite | Full JMdict + kanji + pitch + JLPT = 60.5 MB (19 MB compressed); bubble lookup about 1 ms |
| Furigana for a whole bubble | Yes | 97% of kanji words right (dictionary + Apple tokenizer combined) |
| Translate one bubble in a popup (Apple Translation) | Yes on a real OS with Apple Intelligence (26.4+), **not in the simulator** | 54% good, 27% understandable, 19% wrong on 48 manga bubbles |
| Explain grammar with the on-device language model | Runs, 2–6 s | **Not usable**: invented facts in almost every answer (see 1.8) |
| Speak the word / sentence | Yes | Only the compact "Kyoko" voice is installed by default |
| Save to Anki | URL and TSV built and round-trip checked | Could not be run against AnkiMobile (not installed, no device) |

My recommendation: the tap-a-bubble flow (OCR → word list → entry card → furigana strip → save) is feasible entirely on device with good accuracy on normal dialogue, and needs no Apple Intelligence at all, so it would also work on older iPhones (iOS 18+). Translation is a useful optional extra. Do not build anything on the language model for grammar help yet.

## 1.1 OCR on vertical Japanese (Black Jack, 12 pages, 101 scored text items)

Engines: `vnA` = old `VNRecognizeTextRequest` accurate; `swA` = Swift `RecognizeTextRequest` accurate; `doc` = `RecognizeDocumentsRequest`; `live` = VisionKit Live Text (`ImageAnalyzer`, transcript only). All with language ja-JP. CER = character error rate. "norm" = after Unicode NFKC and removing punctuation/whitespace; "raw" = whitespace removed only. Recall = share of text items found at all.

| Configuration | CER norm | CER raw | Items found | Warm time / page | Peak memory |
|---|---|---|---|---|---|
| swA, native 1414×2000 | 6.7% | 20.1% | 83% | 305 ms | 152 MB |
| swA, downscaled to 1200 px wide | **5.4%** | 18.7% | 85% | 280 ms | 179 MB |
| swA, downscaled to 800 px wide | 6.8% | 19.3% | **88%** | 270 ms | 165 MB |
| swA, upscaled 2× | 7.0% | 20.8% | 79% | 296 ms | 267 MB |
| swA, per-bubble crops | 7.5% | 22.5% | 79% | 1330 ms (all crops) | 161 MB |
| swA, no language correction | 6.9% | 18.9% | 85% | 268 ms | 167 MB |
| swA, automatic language detection only (no ja-JP given) | 7.3% | 20.2% | 82% | 513 ms | 194 MB |
| doc, native | 7.2% | 18.8% | 83% | 248 ms | 163 MB |
| doc, 1200 px | 5.8% | 17.0% | 85% | 222 ms | 178 MB |
| live (Live Text), native | 7.0% | 15.3% | 83% | 240 ms | 33 MB in process |
| **vnA (old API), native** | **93.8%** | 95.0% | **3%** | 94 ms | 161 MB |
| vnF / swF (`.fast`) | 98–100% | | 0% | | |

Cold start (first page in a new process, model load included): 250–600 ms. The high raw CER is almost all punctuation: the pages print `……` and `!!`, Vision returns `...`, `…` or `‼︎` variants or drops them.

By kind of text (swA, 800 px / native):

| Kind | Items | CER norm | Found |
|---|---|---|---|
| Typeset speech and captions | 79 | 3.9% / 3.5% | 100% / 99% |
| Vertical text (all) | 90 | 6.3% / 6.7% | 91% / 85% |
| Horizontal text (signs, table, slanted sound effects) | 11 | 13% / 17% | 64% / 55% |
| Small text or bubbles with furigana | 11 | 2.7% / 7.9% | 100% / 80% |
| On screentone or over artwork | 13 | 23% / 25% | 85% / 69% |
| Sound effects | 22 | 60% / 73% | 45% / 27% |
| Handwritten | 20 | 60% / 71% | 45% / 30% |

What this means:

- **The old `VNRecognizeTextRequest` cannot read vertical Japanese.** It returned 36 lines on 12 pages, almost all junk. The Swift `RecognizeTextRequest` (iOS 18) on the same pixels reads them. Any OCR feature must use the Swift API, so the floor is iOS 18.
- `.fast` has no Japanese at all.
- Normal dialogue is read very well. Four pages of twelve had no error in any bubble.
- Downscaling to phone size does not hurt and slightly helps; upscaling and per-bubble cropping do not help. So OCR can run on the image as displayed, once per page.
- **Furigana is mostly ignored, which is what we want**: the base text comes out clean (in one printed name with ruby, one kanji of five was wrong). On one page ruby fragments leaked into the text as stray kana. The furigana itself is never returned as a usable reading, so printed furigana cannot be harvested as a reading source, and it cannot be located to hide it.
- Failure examples: a look-alike kanji swap that changes the meaning (`患者` "patient" → `悪者` "villain"); small upright digits inside a vertical line (tate-chu-yoko) read as Latin letters; outlined white text over a night skyline lost two of six columns; one bubble with ruby over an invented name missed entirely; several short katakana sound effects not found or read as a kanji plus kana.
- `RecognizeDocumentsRequest` adds paragraph grouping and reports `textDirection = topToBottom`; accuracy is the same as `RecognizeTextRequest` (same recogniser). Its paragraphs sometimes split one bubble in two.
- Live Text gives the same text quality but only a transcript string, no boxes, so it cannot drive tap-to-word. It is fine as a "select and copy text" extra.

Geometry for tap mapping: every recognised line gives a quad, and `RecognizedText.boundingBox(for: range)` gives a box per character, also for vertical lines. The harness uses these to highlight the tapped word on the page (yellow marks in the screenshots).

Other sets (Japanese, horizontal): Pepper&Carrot ja hi-res, 182 items: typeset 88–91% found with 3.8–6.4% CER; rotated sound-effect lettering 29–46% found; tiny credit lines mostly missed. Here the old API was slightly better than the new one (73% vs 65% of all items). Old print (National Diet Library, 1918/1927): readable gist, many wrong kanji (`麒麟` → `熊麟`), about 0.8–0.9 s per two-page opening at full size; no ground truth made, see the overlay images.

## 1.2 Reading order and bubble grouping (Black Jack)

| Question | Result |
|---|---|
| Columns inside one bubble come back right-to-left? | **57 of 57 bubbles** in the right order, straight from the API |
| Own clustering of lines into bubbles (neighbouring columns) | 93 of 94 blocks contain exactly one real bubble |
| Bubble-to-bubble order, API order | 83% of neighbouring pairs right, 3 of 12 pages fully right |
| Bubble-to-bubble order, own XY-cut ordering (right column first) | 81–82% of pairs, 3 of 12 pages |

So a tapped bubble's text is reliable. Reading a whole page in order (needed for "read aloud" or chapter text) is only about 80% right without real panel detection; panel detection was not attempted.

## 1.3 Dictionary engine

Built by `dict-build` from jmdict-simplified 3.6.2 JSON into one SQLite file (tables: entry, form, kanji, pitch, jlpt, optional name).

| Database | Contents | Size | Compressed (gzip -9) | Build time | Build memory |
|---|---|---|---|---|---|
| common only | 22k common JMdict entries, English glosses, KANJIDIC2, pitch, JLPT | 11.5 MB | 3.9 MB | 1.4–2.8 s | 146 MB |
| full | all 219,205 entries (500,216 written forms), 10,384 kanji, 124,137 pitch rows, 8,279 JLPT rows | 60.5 MB | 19 MB | 7–10 s | 570 MB |
| full + names | plus JMnedict (745k name forms) | 144.6 MB | 45 MB | 18–20 s | 1.5 GB |

Run time (command line, release build): segmenting a whole bubble into words, including every deinflection attempt and lookup, takes a median of 0.5–1.2 ms (worst 20–40 ms on a long caption); process memory 12–20 MB. First lookup after launch in the simulator harness was about 0.2 s (cold file).

Coverage on the Black Jack text: with the common-only database 40 of 589 Japanese tokens were not found (6.8%), with the full one 12 of 545 (2.2%).

Suggested split: do not bundle 60 MB. Either bundle the common-only file (about 4 MB compressed) and offer the full dictionary as a one-time download, or download the full file (19 MB) on first use of learner mode. Names (another 26 MB compressed) only as an option; they fix the readings of surnames but also create false name matches (an ordinary compound for "affiliated hospital" came back as a place name).

## 1.4 Word finding and deinflection

Own code (`LearnerKit/Deinflect.swift`, `WordFinder.swift`): about 225 deinflection rules written from grammar tables (godan/ichidan, する/来る, i-adjectives, て-form auxiliaries, colloquial forms such as ちゃう, とく, てる, てん, ねー, みてー, いてー). No GPL code or rule file was used.

Routes compared:

| Route | Behaviour |
|---|---|
| Pure longest match against JMdict | Over-reaches across particles: a particle plus the start of the next word is taken as a noun (for example は + こ… read as `はこ` "box"). Not usable alone |
| Apple `NLTokenizer` alone | Good boundaries but cuts conjugations into pieces (`食べ|られ|なかっ|た`), no dictionary form, no reading |
| **Hybrid (chosen)**: longest dictionary match with deinflection, a word may only end on an `NLTokenizer` boundary, reading picked with help of `CFStringTokenizer` | `食っとけ` → 食う (て-form → とく → imperative); `集めてる` → 集める (て-form → progressive てる); rough-speech endings such as じゃねー are resolved to じゃない |
| Sudachi / MeCab | Not built (licences are fine, see LICENSES-learner.md; they would add a 50–200 MB dictionary). Not installed on this Mac, and I did not install software for it |

Hand-judged accuracy of the hybrid route. I checked every word token for four things: boundary, dictionary form, reading, and whether the top dictionary entry is the right word.

| Set | Tokens | Boundary | Dictionary form | Reading | Right entry on top |
|---|---|---|---|---|---|
| Black Jack, 54 text items (rules were tuned while looking at this text) | 306 | 96.4% | 94.4% | 97.4% | 92.2% |
| Pepper&Carrot ja, 75 items, not looked at before judging; dialogue words only | 250 | 97.2% | 97.2% | 98.0% | 94.4% |
| Same Pepper&Carrot items including hiragana sound effects | 278 | 93.9% | | | 83.8% |

(Reading and entry figures include a late change, the tokenizer reading hint; I re-checked the specific tokens it changed. Before it: reading 95.4% / 96.8%, entry 90.8% / 93.2%.)

Typical failures:

- **Sound effects** are not words: short kana sound effects get matched to unrelated dictionary words (`ファン` → "fan", `コン` → "navy blue"). The app should let the user dismiss these, or skip text Vision found outside bubbles.
- **Names and made-up words**: an invented university name was split into a kanji plus a real surname; an invented town name and drug names in katakana were split into fragments.
- **Homographs**: `分かっています` → 分かつ "to divide" instead of 分かる (both conjugate to 分かって; needs word frequency data); kana-only verbs resolved to the wrong kanji; `そうです` (hearsay) taken as "that is so"; a literal phrase matched an idiom entry.
- **Medical jargon** (ward abbreviations) is not in JMdict.
- Rule bug found and removed during the test: a "bare adjective stem" rule turned `必要な` into 必要ない (the opposite meaning). Worth remembering that a wrong deinflection can invert the meaning.
- **OCR errors feed through**: the `患者` → `悪者` misreading above gives a confident, wrong dictionary card.

## 1.5 Entry card

What one card holds (see the screenshots in `report-images/`): dictionary form, reading, how the printed form was derived ("集めてる = 集める + て-form → progressive てる"), glosses per sense, part of speech, common-word flag, unofficial JLPT level, pitch accent (Kanjium: downstep position, drawn as a high/low line), kanji breakdown (meanings, on/kun readings, stroke count, school grade from KANJIDIC2), the sentence, sentence translation on request, speech.

Speech (`AVSpeechSynthesizer`): works offline; installed Japanese voices on this Mac and in the iOS 27.2 simulator are only "Kyoko" (compact quality) plus novelty voices. Better voices are a user download in Settings. I did not listen-test quality.

## 1.6 Furigana for a whole bubble

Accuracy per kanji word, judged by hand:

| Route | Black Jack (211 kanji words) | Pepper&Carrot (212) |
|---|---|---|
| Dictionary only (reading of the matched entry) | 88.6% | 92.9% |
| Apple `CFStringTokenizer` Latin transcription → hiragana | 97.2% | 96.2% |
| **Combined** (dictionary word boundaries, tokenizer reading where they agree on the span) | 96.7% | 97.6% |

The dictionary alone cannot choose between readings by context (counters such as `3人` にん / じん, `方` ほう / かた, name readings). The Apple tokenizer does that well but fails on compounds it splits (`丸一日` → まる・ついたち, `赤血球` → あか・けっきゅう). Combining fixes most of both. Remaining errors: jargon, invented names, rare names.

Display: printing furigana next to vertical text on the page is cramped and collides with the art. The prototype instead shows a horizontal "reading strip" at the top of the panel (bubble text with furigana above), which is in the screenshots.

## 1.7 Translation of one bubble (Apple Translation, on device)

Route: `TranslationSession(installedSource:target:preferredStrategy: .highFidelity)` (iOS/macOS 26.4+). No UI, no download prompt; it worked from a plain command-line tool. The classic `.lowLatency` language packs for Japanese are not installed on this Mac; that route returned `TranslationError … notInstalled` ("Unable to Translate") and was not downloaded. In the iOS 27.2 **simulator** both strategies report `unsupported`, so translation can only be tried on a real OS.

Speed: 270–320 ms median per bubble, 37 s for 104 bubbles; batch calls were no faster than one by one. Memory in our process 6–7 MB (the model runs in a system process).

Quality on 48 Black Jack bubbles (ground-truth text, so OCR errors are excluded), graded by me:

| Grade | Count | Examples |
|---|---|---|
| Good | 26 (54%) | Plain explanatory sentences came out as natural English |
| Understandable | 13 (27%) | Dropped subjects filled in with the wrong person ("my" for "his"); given names shortened or changed |
| Wrong | 9 (19%) | `いてーよー!!` → "It's here!!" (means "it hurts"); an invented university name replaced by a real one; a terse emergency-room report turned into a first-person sentence; medical jargon and slang mistranslated |

Weak spots are exactly manga speech: slang spelling, dropped subjects, invented names, jargon. Good enough as a hint next to the dictionary, not as a replacement. Sound effects come back as romanised noise.

## 1.8 On-device language model for learning help (Foundation Models)

Model: `SystemLanguageModel.default` on macOS 26.6 (available; context 4096 tokens; Japanese costs about 0.57 tokens per character, so about 7,000 characters fit). Twelve sentences (six Pepper&Carrot, six Black Jack), four tasks each. Median answer time 2.3 s, first token after 0.4 s; memory in our process 13 MB.

| Task | Correct by my judgement | What went wrong |
|---|---|---|
| "Explain the grammar" | 0 of 12 fully correct, 2 partly | Invented grammar and words. For `ごめんなさい4個だけでいいです` (Pepper&Carrot) it explained a verb "いらっしゃいませ … a polite way to say good morning" that is not in the sentence. For a plain negative past form it gave a romanised reading of a different verb. For `食っとけ` it called `-る` "a particle that indicates the time of day" |
| "Explain this word/form" | 1 of 12 mostly right (a verb + しまう compound) | `食っとけ`: "dictionary form is 食べるて". A compound verb: "an auxiliary verb … past progressive tense". `そうです` (hearsay): "used to show agreement" |
| "Rewrite in simpler Japanese" | 1 of 12 | 9 answers were English only, 1 returned the sentence unchanged, 1 guardrail refusal on a harmless sentence about staying up to brew a potion |
| Structured breakdown (`@Generable`) | Translation acceptable in 10 of 12; word readings and dictionary forms almost all invented | 材料 → "saiyuru", 明日 → "asahi" (both Pepper&Carrot) |

Guardrail errors, verbatim: `guardrailViolation(… debugDescription: "May contain unsafe content" …)` and `"Response may contain sensitive or unsafe content"`. They appeared on harmless manga text (a potion contest, a hospital scene) and not consistently: the same text passed at other lengths.

Conclusion: on this OS version the on-device model gives a usable English gist of a sentence, and nothing else that a learner could trust. It should not be used for grammar explanations. Not tested: the iOS 27 models (`core3` / `coreAdvanced3`) and image input, which need OS 27 (the host is macOS 26). In the iOS 27.2 simulator the model reported `modelNotReady` at first launch and `available` a few minutes later, so a follow-up test there is possible.

## 1.9 Saving words

- **AnkiMobile URL**: `AnkiExport.addNoteURL` builds `anki://x-callback-url/addnote?type=…&deck=…&fldFront=…&fldBack=…&fldSentence=…&fldSource=…&tags=…&x-success=…`. Every value is percent-encoded with only `A-Z a-z 0-9 - . _ ~` left bare (plain `URLComponents` leaves `+ & = ;` in values, which would break fields). Round trip through `URLComponents` returned all fields unchanged. A typical note is about 1,000 bytes of URL. With a 56 KB cropped panel image as a data URI in a field the URL is 82 KB; whether AnkiMobile accepts that, and its real length limit, **could not be tested** (AnkiMobile is a paid app, not installed; `canOpenURL` in the simulator returns false). The note type and field names must already exist in the user's Anki.
- **TSV fallback**: `AnkiExport.tsvFile` writes Anki's text-import format with header lines (`#separator:tab`, `#html:true`, `#notetype:`, `#deck:`, `#tags column:`), shareable through the share sheet. Anki-style furigana (` 明日[あす]`) is produced for `{{furigana:}}` fields.
- **In-app list**: `SavedWord` record = word, reading, meaning, sentence, series, chapter, page, server id, bubble rectangle on the page (to reopen the exact spot), date, review count, known flag.

## 1.10 Other learner ideas, quick feasibility

| Idea | Feasible? | Note |
|---|---|---|
| Cache OCR per page | Yes, easy | OCR is 0.3–1 s per page; store lines + boxes keyed by page hash, nothing is rescanned |
| Known-word tracking, "% of words you know" per chapter | Yes | Needs OCR of the whole chapter in the background (about 20 pages × 0.3–1 s). Word lists come out of the segmenter |
| Difficulty estimate from vocabulary | Rough | Test: 12 Black Jack pages have 259 distinct words: N5 15%, N4 9%, N3 17%, N2 4%, N1 12%, not on any list 40%. Pepper&Carrot ep. 1–5: 283 words, N5 18%, N4 10%, N3 18%, N2 4%, N1 7%, not listed 40%. The 40% "not listed" (names, katakana, sound effects, compounds) makes the JLPT list alone a weak scale; a frequency list would do better, and the freely licensed ones are scarce (see licences) |
| Highlight unknown words on the page | Yes | Character boxes are available; depends on the known-word list |
| Pre-study list for a chapter, ranked by frequency in the chapter | Yes | Same data as above |
| Grammar-point detection | Partly | The deinflection chain already names forms (passive, causative, ている, ちゃう, なければ). A list of sentence patterns (〜ばかり, 〜わけ) would be new work; the language model cannot do it reliably |
| Kanji stroke order | Yes | KanjiVG is CC BY-SA 3.0; about 30 MB of SVG, could be a download. Not tried |
| Import user-supplied Yomitan dictionaries | Yes | The format is a zip of JSON files (`index.json`, `term_bank_N.json` arrays of `[expression, reading, tags, rules, score, glossary, sequence, term tags]`); an own importer into the same SQLite schema is a few hundred lines. Not written |
| Review saved words in the app | Yes | Simple flashcards over `SavedWord`; real spaced repetition is better left to Anki |
| Hide printed furigana for practice | **No** with Vision | Vision does not report furigana as separate lines, so there is nothing to mask. Would need own image processing |

## 1.11 Harness app

`Harness/` (xcodegen, SwiftUI, iOS 26.4+ and macOS). Flow: page → on-device OCR → tap a bubble → panel with reading strip, word chips, entry card, Translate / Speak / Save. iPhone: bottom sheet, the page slides up so the tapped bubble stays visible. iPad and Mac: side panel. A Live Text toggle swaps in `ImageAnalysisInteraction` for comparison.

What runs where:

| | macOS 26.6 (real OS) | iOS 27.2 simulator (iPhone 17, iPad Pro 11", iPad mini) |
|---|---|---|
| Vision OCR, vertical Japanese | works, 0.9 s first page | works, 1.2–3.0 s (simulator, busy machine) |
| Dictionary, word finding, furigana, pitch, JLPT | works | works |
| Live Text (`ImageAnalyzer.isSupported`) | true | true |
| Translation | works (2.6 s first call) | `unsupported` for both strategies: needs a real device |
| Foundation Models | available | `modelNotReady` on first launch, `available` later; not exercised in the harness |
| Japanese voices | Kyoko + novelty voices | Kyoko only |
| Open Anki | not applicable | `canOpenURL` false (AnkiMobile not installed) |

Layout notes from the screenshots: margins are 16 pt on iPhone, 20 pt on iPad/Mac. Known rough spots I did not polish: on iPad portrait the side panel takes 42% of the width and the page becomes small (a bottom sheet would suit portrait better); the reading strip can leave a lone "？" on its own line; the page is centred, not top-aligned, on iPad.

The three "AI Spike" simulators were created for this and deleted afterwards. No other simulator was touched.

---

# Part 2. Earlier general benchmarks (kept short)

## 2.1 Korean and the long-strip webtoon

Webtoon strip 750×10,600 px (공유마당, 37 hand-transcribed text items):

| Variant | CER norm | Items found | Time |
|---|---|---|---|
| Whole strip in one call (swA) | 52.6% | 35% | 0.3 s |
| Whole strip, old API | 91.6% | 8% | 0.1 s |
| **Tiled** (tiles 1.5 phone screens tall, 20% overlap; 6 tiles) | **4.8%** | **92%** | 0.7–1.2 s |
| Live Text, tiled | 0.8% | 100% | 0.7 s |

A tall strip must be cut into tiles; fed whole, Vision downsamples it and loses the text. Live Text refuses the whole strip with an error. Korean sound effects were found 79% of the time (they are typeset here).

Korean Pepper&Carrot pages were run through the same matrix but not analysed further after the change of priority.

Korean → English translation (Pepper&Carrot, 159 bubbles, 300 ms median each) ran without problems; it was not graded.

## 2.2 Not done

- Panel detection (bonus) and image description for VoiceOver: dropped for time.
- In-place page translation mock-ups and the language-model translation comparison: dropped on request.
- Library search / recap / tagging with the language model: dropped; given 1.8 I would not expect reliable results for Japanese input.

## 2.3 Requirements verified from the SDK

| Feature | Minimum OS | Apple Intelligence needed? | tvOS |
|---|---|---|---|
| Vertical Japanese OCR (`RecognizeTextRequest`) | iOS 18 / macOS 15 | no | available (tvOS 18) |
| Paragraph grouping, text direction (`RecognizeDocumentsRequest`) | iOS 26 | no | available (tvOS 26) |
| Dictionary, deinflection, furigana (own code + `NLTokenizer`, `CFStringTokenizer`) | any | no | available |
| Translation without UI (`TranslationSession(installedSource:)`) | iOS 26; high-fidelity strategy 26.4 | high fidelity: yes (it reported installed here with Apple Intelligence on). Classic packs: no, but a user download | unavailable |
| Language model | iOS 26; image input iOS 27 | yes | unavailable |
| Speech | any | no | available |

## Files

- Code: `Sources/LearnerKit` is the part meant to be movable into the app; `Sources/dict-build`, `learner-bench`, `ocr-bench`, `translate-bench`, `llm-bench`; `scripts/`; `Harness/`.
- Images: `report-images/`, made only from Pepper&Carrot, the two National Diet Library books and the 공유마당 webtoon; credits in `CREDITS.md`.
- Licence verdicts for the dictionary data: `LICENSES-learner.md`. Machine and API inventory: `PROBE.md`.
- Not in the repository: dictionary data files, sample pages, raw benchmark outputs, and everything derived from the Black Jack pages.
