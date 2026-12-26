# Siri and Shortcuts

The app's commands for Siri, the Shortcuts app and Spotlight, built with App
Intents. They run inside the app (no extension), on iPhone, iPad and Apple TV.
There is no always-listening microphone: Siri listens, the app only answers.

## What's there

| Say (every phrase names the app) | Intent | Opens the app? | Does |
| --- | --- | --- | --- |
| "Continue reading in Ato Reader" | `ContinueReadingIntent` | yes | The reader on the newest History series, at its saved page. A finished chapter opens the series' next chapter instead. A Blurred series opens without being named. |
| "Open Stats / Library / Favorites / Bookmarks / History / Search / Settings / Home in Ato Reader" | `OpenScreenIntent` | yes | That tab, or that Collection section, at its top screen. |
| "How much did I read today in Ato Reader" | `ReadingTodayIntent` | no | Says today's reading time, pages and chapters, and the streak (Collection > Stats numbers). Returns the minutes for shortcuts. |
| "Check for new chapters in Ato Reader" | `CheckNewChaptersIntent` | no | Refreshes every favorite from its server and names the ones whose newest chapter or unread count went up. |
| "Show unread in Ato Reader" | `ShowUnreadIntent` | yes | Names the favorites with unread chapters (most first) and opens Favorites sorted by Unread. |
| "Random manga in Ato Reader" | `RandomSeriesIntent` | yes | A series page picked from favorites, History and Home's rows (never a Blurred one). |
| "Switch profile in Ato Reader", "Switch to Mina in Ato Reader" | `SwitchProfileIntent` | yes | Picks the named profile (matched forgivingly, see below), or shows Who's reading?. A profile that asks for its PIN shows the picker; the PIN is only typed in the app. A guest session ends first. When the profile changes, an open reader saves and closes first and Read Aloud stops. Apple TV with one profile per Apple TV user: says to switch users in Control Center. |
| "Continue reading as Mina in Ato Reader" | `ContinueReadingIntent` (profile) | yes | Switches to that profile, then continues its reading. |
| "Read <series> in Ato Reader", "Read a series in Ato Reader" | `ReadSeriesIntent` | yes | Opens the series in the reader where the profile left off (or its next unread chapter). Siri knows the 50 most recent and favorite series ahead of time; any other is found when asked. Without a name, Siri asks "Which series?" (say or type it); unsure matches come back as a list to pick from. |
| "Next chapter / Previous chapter / Bookmark this page / Night mode on / Night mode off / Start annotating / Stop annotating in Ato Reader" | `ReaderCommandIntent` | no (acts on the open reader) | Next or previous chapter (says its title, or that it's the last/first); bookmarks the page on screen (never removes one); Picture > Color to Night (Invert) or Normal, saved like the menu does; annotating on iPhone and iPad. With no reader open it says to open a chapter first. |
| Shortcuts app only (iPhone, iPad) | `GetWordListIntent` | no | Returns the Word List, newest first, one line per entry ("魚 (さかな): fish", `WordListExport.line`), for other apps. |
| Shortcuts app only (iPhone, iPad) | `AddToWordListIntent` (text) | no | Saves the text to the Word List as a phrase with no page; says when it's already there. |

Privacy: while the active profile asks for the parental PIN to open (after
the app went to the background, behind Who's reading?), every command that
reads the profile's data answers "Pick who's reading in Ato Reader first."
and Siri is offered none of its series (`ShortcutRouter.readyModel`,
`AppModel.shortcutsLocked`). "Show unread" and "Check for new chapters" never
name a Blurred favorite (`speakableFavorites`), and "Continue reading" and the
chapter commands open a Blurred series without saying its title or chapter.

Planned next: the Word List review once the Word List lands (it takes the
last App Shortcut slot).
Read Aloud's voice commands ("Read my book", "Pause reading") belong to the
Read Aloud work (plan/epub-pdf-readers.md, section 6) and will use the same
router.

## How it works

- `App/Sources/Shortcuts/AppShortcuts.swift`: the intents and
  `MangaReaderShortcuts` (the App Shortcuts provider: the phrases Siri knows
  without setup). An app gets at most ten App Shortcuts; nine are used (the reader
  commands share one through a choice parameter); the tenth is kept for the
  Word List. Read Aloud's commands should join `ReaderCommand` rather than
  take a slot.
  Every intent also shows in the Shortcuts app, where people can give it
  their own wording (iPhone and iPad; Apple TV has no Shortcuts app).
- `App/Sources/Shortcuts/ShortcutRouter.swift`: intents read the model set
  at launch and hand anything that changes the screen to
  `ShortcutRouter.pending`. `RootView` carries it out: a screen waits until
  the main tabs show (after "Who's reading?" and the welcome); a series or
  chapter goes through the Top Shelf route (`AppModel.route(for:)`), which
  closes the picker and asks for the PIN where the profile needs one.
  `CollectionView` picks up a requested section. `ReaderView` registers its
  session (and, on iPhone and iPad, its annotations) as
  `ShortcutRouter.reader` for the reader commands; the controls tutorial
  doesn't.
- `Packages/MangaCore/Sources/MangaCore/Shortcuts/ShortcutAnswers.swift`:
  what each command picks and says, tested in `ShortcutAnswersTests`.
- `SpokenNameMatcher` (MangaCore) matches what Siri heard to names:
  case, accents, punctuation, spaces and full-width letters don't count,
  katakana and hiragana are the same, kana also matches its romaji (kanji
  isn't romanized: the system would read it as Chinese), and small
  mishearings match by edit distance. It matches profiles and series.
- A series answers to its server title and the titles of its AniList and
  MyAnimeList links (usually romaji or English); names are automatic only
  (John, 2026-12-04). `SeriesEntityQuery` matches the known series (History,
  then favorites) first and then asks the servers' search, which matches
  their own alternate titles. Blurred series never come back, so Siri never
  says their titles. Siri relearns profile names when they change and the
  recent series when the app goes to the background
  (`updateAppShortcutParameters`).
- Lists built from local data (History, favorites) first wait for the
  content filter's gates (`refreshHiddenSeries`), so a command never names
  or opens a series the profile's filter hides.

## Limits

- Siri only matches the phrases above (or ones people make in Shortcuts);
  it doesn't understand free wording.
- A command that opens a screen while the reader is open switches the tab
  under the reader; close the reader to see it.
- Apple TV: whether Siri on the Siri Remote runs third-party App Shortcuts
  is checked on the device (testing guide SIRI-02).

## Testing

`-uiTestingShortcut open:<screen>`, `continue`, `unread` or
`profile[:<name>]` runs a command at launch the way its intent does
(`readAloud`, iPhone and iPad: the Lock Screen's play button), or with
`-uiTestingShortcutWhenReading [<seconds>]` that long (5 s) after the image
reader shows its chapter or Read Aloud starts to speak, or with
`-uiTestingShortcutOnReturn` when the app comes back from the Home Screen
(`UITestingSeed+Shortcuts.swift`). UI tests:
`ShortcutsUITests` (tvOS), `ShortcutsIOSUITests` (iPhone/iPad). Testing
guide rows SIRI-01 and SIRI-02.
