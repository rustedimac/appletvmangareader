# Read Aloud (books and PDFs)

Read Aloud speaks an EPUB, a text book or a PDF with a text layer sentence by sentence with a system
voice for the book's language (`LookupVoices`: the voice chosen for that
language, else the best installed one, never a novelty or Eloquence voice).
All on the device: `AVSpeechSynthesizer`, no outside service. Books on
iPhone, iPad and Apple TV ("Apple TV" below says what differs there); PDFs
on iPhone and iPad.

## Voice, speed and highlight

The book's Reader Options end with a Read Aloud group.
They follow Settings > Accessibility > Read & Speak (Spoken Content): one
voice per language and one speaking rate and highlight for the whole app.

- **Voice:** Best (the best installed voice, Premium, then Enhanced, then
  default) or one of the installed voices for the book's language (series
  Language, else the book's `dc:language`, else detected). Kept per
  language (`LookupVoices.voiceKey(for:)`, `voice.<code>`; Japanese keeps
  Look Up's key, so Look Up and Read Aloud share it). The footnote names
  the language and where to download more voices.
- **Speaking Rate:** Look Up's rate (the same setting).
- **Highlight** (`ReadAloudHighlight`): Sentences (the default), Words, or
  Words and Sentences. Words come from the synthesizer's
  `willSpeakRangeOfSpeechString` and are marked inside the sentence in a
  stronger violet; the reader turns to the word's page, so a sentence over
  a page break turns with the voice. A page turned by hand stays until the
  next sentence (words don't pull it back).
- A change applies from the next sentence (or word).

## Recorded narration (EPUB 3 media overlays)

A section with recorded narration (`BookSection.narration`, read from the
book's SMIL by `EPUBPackage`) plays the book's own audio instead of a
voice. Each narration clip (a word, phrase or sentence, by element id) is
one of Read Aloud's sentences (`ReadAloudText.narration`), so everything
above applies: the same play/pause, back and next (one phrase), Now
Playing, Live Activity, page turns and sentence highlight. Clips play
through one `AVPlayer` at the Speaking Rate; a clip that starts where the
last one ended plays on without a seek. A clip with no audio is spoken; a
clip whose text isn't in the section still plays, unmarked. Word highlight
is the synthesizer's, so it doesn't apply to narration. Kavita serves no
package file, so only books read from a file (Folder, OPDS, Calibre,
downloads) have narration.

## PDFs

A PDF in the page or vertical reader has the same Read Aloud: the voices,
Now Playing, the Live Activity, pause and the ten-minute stop. What differs:

- **Button:** a speaker on the bottom bar (`reader.chrome.readAloud`), as
  Play there is the page timer or auto-scroll. Starting one stops the other.
  It shows once the PDF is whole on the device (as text selection does,
  docs/LOOKUP.md "PDF text"; a big one opens sooner) and reads from the top of the page in view.
- **Options:** Reader Options have a Read Aloud group with the same Voice,
  Speaking Rate and Highlight rows. The language is detected from the PDF's
  first words.
- **Text** (`PDFReadAloudText`, MangaCore): a PDF knows only printed lines.
  Lines are joined (without a space between Chinese and Japanese characters)
  and a word cut by a hyphen is made whole. The first and last two lines of
  a page are left out when they hold only a page number, or repeat on one of
  the two pages either side with digits ignored. A sentence that goes on
  over the page break is read whole with the page it starts on. Columns are
  read in the order PDFKit gives.
- **Following:** each page is a section (`PDFReadAloud`). The sentence is
  marked with the line boxes PDF highlights use, and the reader turns to the
  page a sentence starts on; with Words, the page turns with the word.
- **Place:** the page, saved as the page reader saves it.
- **No words:** a scanned PDF says "This PDF has no text to read".
- Another chapter or a manga stops it; the same PDF opened again picks it
  up. On Deck has the controls for a PDF only while it is being read or
  paused, and a tap on a sentence does what the Tap Zones say.

## Apple TV

Books only, and only while the book is open:

- **Play/Pause** on the page reads from the first sentence in view, and
  pauses; so does Read Aloud, the first row of the book options. The first
  time a book is read, a notice says what Left and Right do.
- **Left and Right**, while it reads: the sentence again (twice within 2 s
  the one before), or on to the next. Paused, they turn pages, and Play then
  reads from the page turned to.
- **Contents, Search, a bookmark or a controller's page turn** while it
  reads: it reads on from there. In another chapter it stops.
- Marking a sentence for a highlight, zooming a picture, Word by Word and
  leaving the app pause it. Closing the book stops it.
- **Mark:** the same violet, drawn under the words by `BookPageCanvasView`
  from places in the text (`BookSpokenMark`,
  `BookSectionLayout.places(ofWords:ordinal:word:)`).
- **Voices:** tvOS's own; the screen saver waits while it speaks.
- No On Deck, Live Activity or Now Playing: the reader takes Play/Pause
  itself (`ReaderRemoteCatcher`), and a remote command for the same press
  would act twice.

## Where it starts and stops

- **Reader:** Play on the bottom bar (`book.bar.readAloud`), next to
  Chapters, reads from the first sentence on the page in view and
  turns into Pause while it reads this book. Pause, then Play again,
  carries on from the word it paused on (the synthesizer is paused, not
  stopped), also after the screen turned or the text size changed; when pages
  were turned meanwhile it starts from the page in view. Turned back from a
  chapter's last page and the book closed, it starts on the last page: a
  finished chapter keeps its place there.
- **Tap a sentence:** while it reads, a tap on the page's text reads on
  from that sentence, whatever the Tap Zones (`BookReadAloud.jump`). A tap
  on the sentence being read, or off the text, turns or shows the bars as
  usual; swipes still turn. Paused, taps are the reader's.
- **On Deck:** an EPUB on deck shows back / play / forward
  (docs/ON_DECK.md). Play reads from the book's saved place; after a pause it
  picks up at the same sentence, unless the place moved since (the reader
  was opened and turned). A downloaded book, or one in the Look-Ahead
  Cache, is read from the device, so it works offline.
- **Lock Screen, Control Center, headphones:** Now Playing shows the chapter,
  the series, the cover and how far through the chapter (a Blurred book shows
  as Read Aloud, with no title and no cover: `ReadAloudCard`); play, pause, next
  and previous track (next and previous sentence) work. After a pause they
  go on from the paused sentence, or from the page turned to by hand since;
  the Live Activity's buttons do the same. Taking headphones
  out, a call or Voice Search pauses it. A pause keeps the audio session
  (as a music app does), so Play from the Lock Screen or Dynamic Island
  works with the app in the background; the chapter's end hands the audio
  back, so a podcast it interrupted carries on. The `audio` background mode
  keeps it speaking with the screen locked.
- **Stop:** ten minutes paused (checked again when the app comes back, as
  a suspended app's timer doesn't run), opening a manga or another book,
  or swiping On Deck away stops Read Aloud: its Live Activity and Now
  Playing go and the audio is handed back. On Deck's play starts again
  from the saved place. A force-quit ends the Live Activity when iOS tells
  the app (best effort); one left over ends at the next launch.
- **Another profile:** switching profile, or starting or ending a guest
  session, saves the place for the person who was listening and stops.
- It stops at the end of the chapter. With the reader open the end card
  shows, as when turning past the last page.
- **A part that doesn't load:** reading pauses on the last sentence, keeps
  the place and says so (a short notice in the reader, an alert with it
  closed); Play tries again. When the first part doesn't load, it stops and
  says so the same way. Neither marks the chapter read. Started where only pictures
  are left, it stops, and the reader says there's no more text.

## Live Activity (Lock Screen and Dynamic Island)

While Read Aloud reads, a Live Activity shows it (App/Widgets-iOS, the
`MangaReaderiOSWidgets` extension; `ReadAloudActivity.swift` is in both
targets). The logo's ring, the 。 of "ato。" (radius 29, stroke 14 in the
logo's units, its orange gradient top to bottom over a faint ivory ring),
fills clockwise from the top with the chapter's progress.

- **Compact:** the ring on the left, a speaker (reading) or pause glyph in
  the ring's orange on the right.
- **Minimal:** the ring.
- **Expanded:** also the series cover on the right, a 60 px JPEG of at
  most 1.5 KB carried in the activity's state (the whole state must stay
  under 4 KB), once Now Playing's artwork has loaded.
- **Expanded and Lock Screen:** the ring with the percent inside, the series
  and chapter in Pretendard, and back / play or pause / forward (the same
  rules as On Deck: back re-reads, twice within 2 s goes to the sentence
  before). The buttons are `LiveActivityIntent`s that run in the app.
  Play/pause is a `Toggle`, which iOS flips at the tap, before the app
  answers; its icon swaps without a fade.
- A Blurred book shows as Read Aloud here too, with no title and no cover.
- Ground: the logo's midnight (#191023), lettering ivory (#FFF1E1), so the
  ring keeps its dark-ground colours in Light and Dark.
- It starts with reading, updates when the percent, chapter or play state
  changes (paused stays up, like a paused song), and ends with the chapter
  or when another book starts. One left by a closed app ends at launch.
- `NSSupportsLiveActivities` is an Info.plist key only: no entitlement, so a
  free Personal Team signs it. Gate `GatedFeature.readAloudLiveActivity`
  (unlocked in every build): locked, no Live Activity starts, and Now Playing
  still works.
- Dynamic Island shows only on iPhones that have one; other iPhones and
  iPads show the Lock Screen card.

## How it follows the page

`BookReadAloud` (App/Sources/Reader/Book) reads the parsed sections
(`BookProviding.bookSection`), so it doesn't need the reader. Each text block
is cut into sentences with `NLTokenizer`; pictures, rules and media are
skipped. `ReadAloudText` (MangaCore) keeps each sentence's place.

While the book's reader is open (iPhone and iPad web pages, `BookWebSection`)
each sentence is found again on the page as "the n-th time this text appears,
spaces left out", because the book's markup spaces and breaks lines where the
parsed text doesn't, and the page holds a little the parsed text leaves out
(pop-up notes), so counted offsets would drift. The sentence is marked with
see-through boxes in the brand violet over its line pieces
(`range.getClientRects()`), in a layer outside the book's columns
(`#ato-read-layer`, blended so the text keeps its colour), and the reader
turns to the page it starts on, in another section too. Not CSS highlights:
WebKit left bits of a removed highlight painted across column breaks. The
layer is removed before each layout measures the page strip. A reader
opened again while Read Aloud reads (or is paused) picks the sentence up
again (`readerOpened`). Readings in `rt` are skipped, as in search.
While it reads, a page turned by hand is turned back to the sentence at the
next sentence. Pages are always cut left to right along the strip (the page
style sets the direction of the box that carries the columns), right-to-left
books included, so finding the first character on a page works for both
directions.
The reader's start point works the same way backwards: the first 16
characters on the page and which time they appear.

With the reader closed, Read Aloud saves the place itself: on this device at
every pause and section, on the server each section (as the reader does),
and the chapter as read when it ends.

## Tests

`ReadAloudTextTests` (also the search for the next section with text) and
`EPUBDetailsTests.testNarrationPieces` (W3C `mol-timing-synchronization`) in
MangaCore; iOS `ReadAloudUITests` reads the
demo book, and with `-readerBookNarration` plays narration to the end card
and opens the page's audio in the player (TESTING_GUIDE IOS-85);
`BookDownloadsUITests` plays a downloaded book from On Deck with the server
gone. Its two Lock Screen tests check the place in the book, not the voice:
`-uiTestingDefaultVoice` leaves the voice to the system, since a simulator on
GitHub can take minutes to list its voices. Apple TV: `ReadAloudTVUITests` (TESTING_GUIDE BOK-39). PDFs: `PDFReadAloudTextTests` in MangaCore, and `ReadAloudUITests`
reads the demo PDF over a page turn.
