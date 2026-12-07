# Siri and Shortcuts

The app's commands for Siri, the Shortcuts app and Spotlight, built with App
Intents. They run inside the app (no extension), on iPhone, iPad and Apple TV.
There is no always-listening microphone: Siri listens, the app only answers.

## What's there

| Say (every phrase names the app) | Intent | Opens the app? | Does |
| --- | --- | --- | --- |
| "Continue reading in Manga Reader" | `ContinueReadingIntent` | yes | The reader on the newest History series, at its saved page. A finished chapter opens the series' next chapter instead. |
| "Open Stats / Library / Favorites / Bookmarks / History / Search / Settings / Home in Manga Reader" | `OpenScreenIntent` | yes | That tab, or that Collection section, at its top screen. |
| "How much did I read today in Manga Reader" | `ReadingTodayIntent` | no | Says today's reading time, pages and chapters, and the streak (Collection > Stats numbers). Returns the minutes for shortcuts. |
| "Check for new chapters in Manga Reader" | `CheckNewChaptersIntent` | no | Refreshes every favorite from its server and names the ones whose newest chapter or unread count went up. |
| "Show unread in Manga Reader" | `ShowUnreadIntent` | yes | Names the favorites with unread chapters (most first) and opens Favorites sorted by Unread. |
| "Random manga in Manga Reader" | `RandomSeriesIntent` | yes | A series page picked from favorites, History and Home's rows (never a Blurred one). |
| "Switch profile in Manga Reader", "Switch to Mina in Manga Reader" | `SwitchProfileIntent` | yes | Picks the named profile (matched forgivingly, see below), or shows Who's reading?. A profile that asks for its PIN shows the picker; the PIN is only typed in the app. A guest session ends first. Apple TV with one profile per Apple TV user: says to switch users in Control Center. |
| "Continue reading as Mina in Manga Reader" | `ContinueReadingIntent` (profile) | yes | Switches to that profile, then continues its reading. |
| "Next chapter / Previous chapter / Bookmark this page / Night mode on / Night mode off / Start annotating / Stop annotating in Manga Reader" | `ReaderCommandIntent` | no (acts on the open reader) | Next or previous chapter (says its title, or that it's the last/first); bookmarks the page on screen (never removes one); Picture > Color to Night (Invert) or Normal, saved like the menu does; annotating on iPhone and iPad. With no reader open it says to open a chapter first. |

Planned next, in their own PRs: a series by its name (with romaji, English and kana names, and a
typed or picked fallback), and the Word List review once the Word List lands.
Read Aloud's voice commands ("Read my book", "Pause reading") belong to the
Read Aloud work (plan/epub-pdf-readers.md, section 6) and will use the same
router.

## How it works

- `App/Sources/Shortcuts/AppShortcuts.swift`: the intents and
  `MangaReaderShortcuts` (the App Shortcuts provider: the phrases Siri knows
  without setup). An app gets at most ten App Shortcuts; eight are used (the reader
  commands share one through a choice parameter).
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
  mishearings match by edit distance. Profiles use it now, series names
  next. Siri relearns profile names whenever they change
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

`-uiTestingShortcut open:<screen>`, `continue` or `unread` runs a command at
launch the way its intent does (`UITestingSeed+Shortcuts.swift`). UI tests:
`ShortcutsUITests` (tvOS), `ShortcutsIOSUITests` (iPhone/iPad). Testing
guide rows SIRI-01 and SIRI-02.
