# Word List (단어장): words and phrases saved from Look Up

iPhone and iPad (Look Up isn't on Apple TV).

## Using it

- In the Look Up panel (docs/LOOKUP.md), **Save Word** under the word card's
  details saves the word; **Save Phrase** beside Speak and Translate Sentence
  saves the whole bubble. A phrase saved after Translate Sentence keeps the
  translation.
- The panel saves to the list of whoever is reading, wherever it was opened:
  a page, book or PDF text, the camera, or the Word List itself.
- The button shows the Word List's book (`character.book.closed`), filled once
  saved, and its label says what a tap does:
  - **Save Word / Save Phrase**: not in the list yet.
  - **Saved**: saved from this page. A tap takes it out again.
  - **Add This Page**: saved from other pages. A tap adds this one.
  It is not a + beside the speaker, which another reader app uses.
- **Collection > Word List** lists everything, newest first:
  - **All / Words / Phrases** chips under the search box.
  - Search matches the word, its reading (hiragana and katakana find each
    other), meanings, a phrase's text and translation, the note, series and
    chapter.
    Spaces and punctuation don't matter.
  - A row shows the word and reading, the first meaning (a phrase's
    translation), then "Series · Chapter · p. 8 · seen 4 times", then the
    note (two lines). A word saved with a pitch accent shows its reading
    with the pitch lines, as on the Look Up card, without the pattern's
    name.
  - Tapping a row opens it in Look Up (`WordLookupSheet`, a slide-up
    sheet): a word's dictionary card inside the sentence it was last saved
    from, with that sentence's other words, Speak, Translate Sentence and
    the language menu working as on the page; a phrase with its words and
    its saved translation. A word the sentence no longer finds (after a
    dictionary update) shows on its own. Save there keeps the entry's page.
    **Open Page · p. 8** at the bottom of the sheet opens the page it was
    last saved from, the way a bookmark opens. Beside it is a small picture
    of the bubble the entry was first saved from, when this device has one.
  - Holding the row opens its menu (no ⋯ on the row), which offers Open Page, Speak, Copy, Add Note
    (Edit Note once there is one), Go to Series and Remove. The note editor
    is the bookmarks' (`NoteEditor`): a sheet that applies as you type, no
    Save, at most 500 characters with a counter near the end; whitespace
    alone clears it. A note doesn't move the entry in the list.

## Recently Looked Up

- Every word a page's Look Up card shows for a second goes into Recently
  Looked Up, saved or not: one entry per word (the Word List's
  `WordListEntry`), its newest page, and how many times it was looked up
  (`timesSeen`). A word reopened from the Word List, and a page Look Up
  can't place (the tutorial, a photo), aren't counted. At most 500 words
  (`WordList.recentLimit`), oldest dropped first.
- **Recent** is the fourth chip after All / Words / Phrases. Rows read
  "Series · Chapter · p. 8 · looked up 4 times"; search works as in the
  list. A tap opens the word in Look Up, where Save Word saves it with
  that page; its menu (a hold) has Save Word (until it's saved), Open Page,
  Speak, Copy and Go to Series. Above the rows: the count and **Clear**,
  which empties it at once with Undo.
- **Keep Recently Looked Up** (Settings > Default Reader Settings >
  All Readers > Japanese Look Up, on by default, one setting for the device): off stops
  adding words and keeps what is there until it's cleared.
- Kept per profile in `Application Support/WordList/Recent/<profile>.json`
  (`FileWordListStore.recentRoot()`), never in backups or sync; deleting
  the profile deletes it. A guest's ends with the session.
- The same file counts the lookups of each day (`WordList.lookupDays`), and
  how often each word came up in it (`lookupWords`), for Stats > Words
  (COLLECTION.md), also past the 500 words. **Clear** empties
  those too, which its message says, and Undo brings them back.

## Organize

- Each word has a **status**: New (until set), Learning or Known, set
  from the row's menu (a hold) > Status (Undo). Looking a Known word up on a page
  again moves it back to Learning.
- **Tags** filter the list from a chip row under the Kind chips; picking
  several shows entries that have all of them. Automatic tags come from
  what an entry already holds: its series titles, **Korean** for Korean
  entries, the JLPT level (N1-N5) or KRDict level (Beginner, Intermediate,
  Advanced),
  the word type (Verb, Adjective, Adverb, Expression, Noun), the status,
  and **Keeps coming up** once a word has been looked up 3 times (very
  basic words such as の or する never get it). The row menu's **Tags**
  sheet switches automatic tags off for that entry and adds or removes
  the person's own tags; a long press on a chip renames a tag across the
  list (Undo). Removing or renaming never changes the entry's data.
- **Sort** (the icon beside the search field): Date Saved, Kana, Times
  Looked Up, Fading (looked up often but not lately), Common in Your
  Manga (seen in the most series), and one button that switches the order.
- **Words from This Series**, in a series page's "…" menu and in the page
  and vertical readers' options, opens the list with that series' tag picked and the
  other choices (kind, Recent, playlist, search, tags) cleared; the reader
  closes first (on the Mac it stays, and the main window comes forward). It shows only when the series has saved words; words
  saved in a book keep no series, so a book has neither the tag nor this
  (`WordList.seriesTag`, `App/Sources-iOS/WordList/SeriesWords.swift`).
- Recent has **Not Saved Yet** beside Clear: words looked up but not in
  the list, most looked up first.
- The tools sit behind the `studyOrganize` gate. With it locked the sort
  menu, tag chips, Status, Tags and Words from This Series are hidden; saved statuses and tags
  stay in the file and come back when it unlocks. Statuses and tags go
  into backups with the entry; tag renames stay on the device.

## Playlists

- Hand-made groups in the person's own order (`WordPlaylist`, stored on
  the list as `playlists`), gate `studyPlaylists`. A chip row under the
  kind chips lists them with **New Playlist** at the end; a tap opens one
  (a second tap closes it), a long press renames or deletes it (Undo).
- A word's menu (a hold) has **Add to Playlist**: each playlist with a check
  when the word is in it (a tap adds it at the end or takes it out, with
  Undo), and New Playlist, which makes one with that word in it.
- An open playlist shows its entries in its order; kind chips, search and
  tags still narrow it, Sort is hidden, and the row menu adds **Move Up**
  and **Move Down**. Export shares it in that order. A removed word stays
  in the playlist's ids and comes back with Undo; it isn't shown.
- Locked: the chips and menu items hide; saved playlists stay.

## Export

- **Export** is the last icon beside the search field (free, no gate) and shares
  what the list shows now (kind, search, tags and sort) as
  `Word List.csv` or `Word List.tsv` through the share sheet
  (`WordListExport.table`, `WordListFile`). Columns: Text, Reading,
  Meaning (meanings joined with "; ", a phrase's translation), Sentence
  (a word's bubble), Source (Series · Chapter · p. N), Note. The CSV starts
  with a byte-order mark (so spreadsheets read the Japanese as UTF-8)
  and a cell starting with = + - or @ gets a ' so it never runs as a
  formula; the TSV starts with Anki's `#separator`, `#html` and
  `#columns` lines. Anki, spreadsheets and most flashcard apps import
  either.
- **Send to Anki** in a word's menu (a hold) (gate `studyAnki`) opens AnkiMobile's
  add-note link (`WordListExport.ankiURL`): a Basic note in the Default
  deck tagged `ato-reader`, the word on the front, reading, meanings,
  sentence, source and note on the back. Without AnkiMobile the list says
  so above the rows. With it, the word keeps when it was last sent
  (`sentToAnkiAt`), for Sent to Anki on Stats > Words. Whether a card was
  added there isn't known: AnkiMobile doesn't say.
- In the Shortcuts app (free): **Get Word List** returns one line per
  entry and **Add to Word List** saves text as a phrase
  (`WordListShortcuts.swift`, docs/SHORTCUTS.md).

## What an entry keeps

`WordListEntry` (MangaCore/Learner/WordList.swift):

- `kind` (word or phrase), `language` ("ja", or "ko" for Korean pages),
  `text`, `reading`, `entryID` (the JMdict entry, or the KRDict entry for
  Korean), the meanings as shown when saved and their language (a Korean
  word saved without meanings in the panel's language keeps KRDict's
  Korean definitions, language `kor`), part of speech, JLPT level,
  `koreanLevel` (KRDict's 0 beginner, 1 intermediate, 2 advanced; nil
  for Japanese and for lists saved before it), common flag, a word's `pitch` (the card's
  first accent), a phrase's `translation`, and the person's `note`.
  Entries saved before pitch was kept have none until saved again.
- `crop`: the file name of a small JPEG (at most 480 pixels on its longer
  side) of the bubble with room around it, cut from the page on screen the
  first time the entry is saved (Share Panel's first crop,
  `SharePanelCrop.initial`). One per entry, in
  `Application Support/WordList/Crops/<profile>/`. Not in backups: a
  restored entry shows no picture until saved again from a page. Crops no
  entry names are deleted when the list loads, so a Remove's Undo still
  finds its picture. A guest's entries have none.
- `appearances`: the pages it was saved from, newest first. Each holds what a
  bookmark holds (series, chapter, volume, chapter title and number, page)
  plus the bubble's text (a word's example sentence) and its box on the page.
- One entry per word: saving a word again from another page adds the page
  instead of a second row. The same page counts once. Only the newest 20
  pages are kept (`maxAppearances`); `timesSeen` counts them all, so a word
  like の stays small however often it's saved.
- A word's id is its JMdict entry plus the form and reading saved (生 read
  なま and せい are two words). A phrase's id is its text with spaces and
  punctuation folded, so the same line saved twice is one entry. Both
  carry the language, so a Korean and a Japanese entry never share one.
  The panel marks a chip saved by its dictionary and entry
  (`WordListEntry.dictionaryKey`): JMdict and KRDict number their entries
  apart.
- A Korean entry opens in the panel like a Japanese one, read with the
  Korean dictionary (its download prompt first when it isn't on the
  device), and Speak reads it with the Korean voice.

## Where it lives

One JSON file per profile, `Application Support/WordList/<profile>.json`
(`FileWordListStore`), not the app's saved state: that is one blob rewritten
on every change, and a list can hold thousands of entries. About 200 bytes
per page seen, so 2,000 words seen three times each is about 4 MB. A file
that can't be read is kept beside it (`.unreadable`) before anything is
saved over it. Deleting a profile deletes its list. Removing a server keeps the
words saved from it, without their page and picture there; Recently Looked Up
does the same.

A guest's list lives in memory and ends with the guest session. UI tests use
memory unless they pass `-wordListPersist`.

The JSON backup (Settings > Cloud Sync and Backup > Back Up and Restore,
docs/ICLOUD.md) holds every profile's list as `wordListEntry` records, one
per entry, keyed `<profile>/<entry id>`, and its playlists as
`wordPlaylist` records (`<profile>/<playlist id>`). Restoring merges: an
entry or playlist not here is added, one saved in both keeps the copy
changed last (`WordList.merge`, `mergePlaylists`), and nothing is removed
(so an entry or playlist deleted since the backup comes back). When the
backup's profile or server is already here, its entries take this device's ids;
on a new install, where the profile takes the backup's id, its list moves along.
A guest's restore leaves lists alone. iCloud sync doesn't carry the Word
List.
