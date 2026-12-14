# Read Aloud (books, iPhone and iPad)

Read Aloud speaks an EPUB or text book sentence by sentence with the system
voice Look Up uses (`LookupVoices`: the chosen Japanese voice, else the best
installed voice for the book's language, never a novelty or Eloquence
voice) at Look Up's speed. All on the device: `AVSpeechSynthesizer`, no
outside service.

## Where it starts and stops

- **Reader:** the speaker on the bottom bar (`book.bar.readAloud`), next to
  Chapters and Images, reads from the first sentence on the page in view and
  turns into Pause while it reads this book. Pause, then Read Aloud again,
  starts the paused sentence over.
- **On Deck:** an EPUB on deck shows back / play / forward
  (docs/ON_DECK.md). Play reads from the book's saved place; after a pause it
  picks up at the same sentence, unless the place moved since (the reader
  was opened and turned).
- **Lock Screen, Control Center, headphones:** Now Playing shows the chapter,
  the series, the cover and how far through the chapter; play, pause, next
  and previous track (next and previous sentence) work. Taking headphones
  out, a call or Voice Search pauses it; pausing hands the audio back, so
  a podcast it interrupted carries on. The `audio` background mode keeps it speaking with
  the screen locked.
- It stops at the end of the chapter. With the reader open the end card
  shows, as when turning past the last page.

## How it follows the page

`BookReadAloud` (App/Sources-iOS/ReadAloud) reads the parsed sections
(`BookProviding.bookSection`), so it doesn't need the reader. Each text block
is cut into sentences with `NLTokenizer`; pictures, rules and media are
skipped. `ReadAloudText` (MangaCore) keeps each sentence's place.

While the book's reader is open (iPhone and iPad web pages, `BookWebSection`)
each sentence is found again on the page as "the n-th time this text appears,
spaces left out", because the book's markup spaces and breaks lines where the
parsed text doesn't, and the page holds a little the parsed text leaves out
(pop-up notes), so counted offsets would drift. The sentence is marked with
the CSS Custom Highlight API (`::highlight(ato-read)`: the brand violet, see
through, so the text keeps its colour) and the reader turns to the page it
starts on, in another section too. Readings in `rt` are skipped, as in search.
While it reads, a page turned by hand is turned back to the sentence at the
next sentence. Pages are always cut left to right along the strip (the
writing mode is forced horizontal), right-to-left books included, so finding
the first character on a page works for both directions.
The reader's start point works the same way backwards: the first 16
characters on the page and which time they appear.

With the reader closed, Read Aloud saves the place itself: on this device at
every pause and section, on the server each section (as the reader does),
and the chapter as read when it ends.

## Tests

`ReadAloudTextTests` (MangaCore); iOS `ReadAloudUITests` reads the demo book
(TESTING_GUIDE IOS-74).
