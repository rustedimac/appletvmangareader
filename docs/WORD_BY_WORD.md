# Word by Word (books)

Word by Word is a speed-reading mode (rapid serial visual presentation):
instead of the page, the book shows one word at a time in large type at a
set speed. It works in EPUB and text books on iPhone, iPad and Apple TV.

## Using it

- **Start:** the Word by Word button on the book bar (`book.bar.wordByWord`,
  beside Read Aloud); on Apple TV the row under Read Aloud in the book options. It
  starts from the sentence holding the first words
  on the page in view, the same start point Read Aloud uses. A playing Read
  Aloud pauses.
- **Screen:** the page's own ground (Light, Sepia, Dark) covers it; the word
  is in the reader's font for the book's language and its text colour, 44 pt
  on iPhone, 64 pt on iPad and 120 pt on Apple TV, smaller when a long word wouldn't fit. Each
  word is pinned on its focus letter (accent colour, a tick above and
  below) in the middle of the screen, so the eye stays still.
- **Bar:** Close at the start, Back a Sentence and Play/Pause on the
  centre line, the speed at the end (iPad adds − and + beside it). A tap
  on the word plays or pauses. The line above the bar shows how far through the
  chapter.
- **Keyboard (iPad, Mac):** Space plays and pauses, Left and Right go by
  sentence, Up and Down change the speed by 25, Escape closes.
- **Mac:** One Word and One Sentence, reading spaces of the window
  ([MAC.md](MAC.md)), take this screen's place.
- **Apple TV remote:** Select or Play/Pause plays and pauses; Left goes
  back a sentence, Right on to the next one in the section; a press of Up
  or Down (not a swipe) makes it 25 words a minute faster or slower; Back
  closes. A capsule at the bottom says so, with the speed. No screen
  saver comes on while it plays.
- **Speed:** words a minute, 100 to 1000. The speed menu lists steps of 50
  (and the speed in use); − and + on iPad step by 25. The menu's "Default"
  resets the series; stepping back to the default does too. A speed changed
  here is kept for the series (`BookSettings.seriesWordsPerMinute`); the
  default is Settings > Default Reader Settings > Books > Word by Word Speed (300).
- **Pictures:** reading pauses on a picture and shows it, also when moving by
  sentence lands on one; Play goes on.
- **End:** at the chapter's end it closes and the reader shows the end
  card. Close leaves the reader on the page of the last sentence shown.
- **A part that doesn't load:** it pauses on the last word and says so; Play
  tries again. When the first part doesn't load it closes, and the page
  stays where it was. Neither marks the book read. Started where only
  pictures are left, it closes and says there's no more text.

## Timing (`WordByWord`, MangaCore)

- A word's time is `60 / words a minute`.
- **Timing by Word Length** (default On, Settings > Default Reader
  Settings): times that by `0.6 + 0.08 × letters`, kept between 0.8 and 2,
  so a five-letter word gets the plain time. A Japanese or Chinese
  character counts as 2.5 letters.
- Pauses, always: half a word more after a comma, semicolon, colon or 、;
  1.2 after a sentence end; 1.5 at a paragraph's end.

## Words in each language

Each text block is cut into words with `NLTokenizer(unit: .word)` in the
book's language (`BookReaderSession.speechLanguage`). A word keeps the
punctuation after it ("said,"); opening quotes and brackets move to the
word after them. Japanese and Chinese have no spaces, and the tokenizer
gives short pieces (吾輩 / は / 猫 / で / ある), so pieces with no space
between them are joined: a Japanese chunk ends where hiragana gives way to
kanji or katakana (吾輩は / 猫である。), any chunk after punctuation, and
Chinese runs at about 4 characters. Korean words are spaced, so each shows
as written. Readings (`rt`) are left out, as in Read Aloud and search.

## Following the page

`BookWordByWord` (App/Sources/Reader/Book) reads the parsed sections
like Read Aloud. At each new sentence it calls the reader's
`followReadAloud` with the sentence's first 16 characters (spaces left out)
and which time they appear in the section, so the reader turns to that
page behind the cover. The saved place, the server's progress and the
Stats reading time (`noteScreenShown`) all move as they do when turning
pages by hand. On Apple TV's TextKit pages `BookSectionLayout` finds the
sentence the same way in its own text, with what the page adds (list
markers, a rule's stars, readings) left out, and ignoring case: small
capitals are drawn as capitals there. A page whose words aren't found
starts at the page's share of the section.
