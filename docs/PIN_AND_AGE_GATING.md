# PIN and age gating

What the parental PIN does, what content can be hidden from a profile and how,
what is not covered, and why there is no admin user. Code: `ContentFilter`,
`ContentFilteredServer`, `ProfilePIN`, `ProfileLocks`, `PINGate`
(see also `docs/ARCHITECTURE.md`, "Content filters and profile PINs"). Code also: `ParentalPIN`,
`PINKind`, `PINEntryView`, `BlindPINPadView`.

## The model in one paragraph

It's a **parental-control PIN**, not a privacy PIN. There's **one parental
PIN for the whole Apple TV**, not one per profile or account, and **no
admin, owner or parent profile**. Once it's set it applies to every profile
and every Apple TV user. Whoever knows it (the guardian) decides
what's age gated and how: age limit, library and category levels, genre
and tag levels (Visible, Not on Home, Blurred, Blurred and Locked, Hidden), one set for every profile (a
server added for one profile only has that profile's own genres, tags and
age limit), and per profile whether it asks for the PIN to open.
A child can still read on their own profile; they just can't change
anything. On an adult's profile, **Ask for PIN to Open** keeps the child out.

The PIN hash lives in the user-independent keychain (the same place shared
servers live), so every Apple TV user on the device has the same parental PIN.

**Why not Apple's age settings?** Apple's Declared Age Range API (the age a
guardian sets in Family Sharing) exists only on iOS, iPadOS and macOS 26, not
tvOS, and tvOS Screen Time doesn't expose its content limits to apps. On the
iPhone/iPad port it can pick a starting age limit for a child's profile
(follow-up).

**iPhone, iPad and Mac without profiles.** There's no parental PIN there
(Content Filters only), and profiles are hidden unless Settings → Advanced
→ Shared Device is on (docs/IOS.md). Hidden, the app runs as one profile,
so the filters simply apply to the device: the levels are the same single
set as always, and the age limit is the open profile's. Nothing moves when
the switch changes.

## What the PIN protects

With a parental PIN set, the app asks for it **every time** one of these
screens opens, on any profile (entering it once doesn't unlock the next visit):

| Screen | Why it's gated |
| --- | --- |
| Settings → Content & PIN | Age limit, genre and tag levels, the parental PIN itself, Ask for PIN to Open |
| A Blurred series' page | The series is Blurred for this profile |
| Choosing libraries and categories (Content & PIN → a server, and Library's picker) | Library and category levels, and what each profile imports |
| Settings → a server, Add Server | Servers are shared, and a different login could see more |
| Settings → Manage Profiles → a profile, Add Profile | A new or edited profile could undo the limits |
| Settings → iCloud Sync and Backup | Restoring a backup rewrites library choices and settings |

Other behavior:

- **Opening a profile** asks for the PIN only when "Ask for PIN to Open" is on
  for that profile. Opening one profile with it doesn't open the others.
- **Two ways to enter it**: the number pad (four digits, the default) or
  a button PIN, a sequence of remote presses that doesn't show on screen
  (next section). The choice is made when the PIN is set, and every prompt
  below then uses that entry screen.
- **Wrong PINs**: five tries, then a wait of 30 seconds that doubles with
  each miss, up to 15 minutes. The count and the wait are kept in the
  Keychain beside the PIN, so force-quitting the app doesn't reset them;
  the right PIN, or setting a new one, clears them.
- **Locking**: everything locks again when the app goes to the background or
  the profile changes, and the profile that starts a guest session locks as
  the session starts. Going to the background also closes the pages opened
  from behind a PIN screen: that tab goes back to its first screen
  (`PINGate`, `CoveredPINGate`).
- **Storage**: only a salted PBKDF2 hash (of the digits or of the button
  sequence), in this Apple TV's Keychain, together with which kind it is and,
  for a button PIN, how many presses it has. Never synced to iCloud or
  included in backups, so there's nothing about the PIN in the sync or
  export formats. A PIN that can't be read counts as set: only a missing
  Keychain item, or a build that can't use the Keychain at all, means there
  is none.
- **Upgrading**: builds before this had one PIN per profile. The first one
  found becomes the parental PIN (a profile with "Ask for PIN to Open" first,
  then profile order) and the others stop working. On a multi-user Apple TV,
  the first Apple TV user to open the new build sets it.
- **Removing the parental PIN** turns "Ask for PIN to Open" off everywhere.
- **Guest**: a guest reads with the filter of the profile that started the
  session and can't open Content & PIN, servers, profiles or sync. The Guest
  tile is hidden when the last-used profile asks for the PIN to open. When
  the session ends, a profile that asks for the PIN to open shows "Who's
  reading?" and needs its PIN again.
- **Deep links and Top Shelf** (`DeepLinkGate`): a Top Shelf item from a
  profile with "Ask for PIN to Open" asks for the PIN; such a profile
  publishes nothing to Top Shelf. An item made for another profile than the
  one on screen (or opened during a guest session) asks "Switch to …?"
  first; Cancel or Menu stays where the app was, and a guest session ends
  only once the profile opens. An item whose server is hidden from the
  profile it would open in (added for someone else, or turned off) doesn't
  open. When the app goes to the background and the profile on screen asks
  for its PIN again, an open Top Shelf item closes with it.
- **First-run welcome**: Add a Server and Restore from a Backup ask for the
  parental PIN when one is set, like their Settings rows (the welcome shows
  per profile, so a new child profile limited to the Free Library sees it).
- **Forgotten PIN**: Settings → Forgot Parental PIN? (shown while a PIN is
  set). Sign in with an **administrator** login for one of the Kavita or
  Komga servers (Kavita's Admin role, from the login token; Komga's ADMIN
  role), then choose a new PIN of either type. Every profile keeps its limits
  and "Ask for PIN to Open". The login is only checked, never saved, and
  leaving the app ends it: sign in again. A child's
  own reader login is refused, which is why it has to be an administrator.
  Suwayomi, Calibre and OPDS have no administrator role, so they can't reset
  it; without a Kavita or Komga server the only way is deleting the app's data.

Not PIN-gated on purpose (they don't change what can be seen): Default
Reader Settings, Customize Home, Library Defaults, Remote and Controller,
switching to a profile that has no "Ask for PIN to Open", starting a guest
session, adding back the Free Library (all-ages public-domain catalog).

## Button PIN (blind entry on Apple TV)

**The problem with the number pad on a TV**: the PIN is typed by moving a
highlight from digit to digit, so anyone in the room who watches the screen
reads it. A phone or other second device isn't an answer for a living room,
so the fix is a PIN that never appears on the screen at all.

**What it is**: when setting a parental PIN on Apple TV, **PIN Type** offers
**Number Pad** (the default) or **Remote Buttons**. A button PIN is a
sequence of presses on the remote: Up, Down, Left, Right and the center
button. **Length** is 6 presses by default and can be 7 to 10.

| Length | Possible sequences |
| --- | --- |
| 4 digits (number pad) | 10,000 |
| 6 presses | 15,625 |
| 8 presses | 390,625 |
| 10 presses | 9,765,625 |

**Entering it**: the screen shows a title, a fixed row of empty dots (one
per press in the PIN) and a line of help. Each press fills the next dot.
Nothing else changes: no keypad, no highlight, and the dot fills the same
way whichever button it was. After the last press it checks by itself.

| Remote | Does |
| --- | --- |
| Up, Down, Left, Right (clickpad ring or D-pad), center click | One press of the PIN |
| Play/Pause | Start over (clears the dots; says nothing about what was entered) |
| Menu / Back | Take back the last press (one dot empties); with none in, leave without entering |
| Swipes and taps on the touch surface | Nothing |

- **The number pad's Back works the same way**: it takes back the last
  digit, and leaves only when none is typed.
- **One click is one press.** Only the button going down counts, so holding
  a direction counts once and never repeats; a second report within 80 ms is
  treated as the same click.
- **Focus can't move** while the screen is up (an arrow press that moved the
  highlight to the tab bar would give that press away). The screen takes
  the remote by itself when it opens, also when it is pushed from a
  settings row such as Add Server (it asks again until the push has
  settled), and takes it straight back if focus ever lands elsewhere, so a
  press can't reach the tab bar or switch tabs.
- **Setting it**: choose the type and length, press the sequence, press it
  again to confirm. A mismatch starts the choice over. Menu goes back to the
  type and length.
- **Everything else is the same PIN**: the same gates, "Ask for PIN to
  Open", Top Shelf links, guest rules, five tries then a 30 second wait that
  doubles up to 15 minutes, and locking when the app goes to the background.
  Changing the PIN can switch type either way; removing it removes it.
- **Upgrades**: a PIN saved before this is a number PIN and keeps working
  unchanged. A number PIN is still saved in the old format.
- **Game controllers**: the D-pad and A button arrive as the same presses.
- **iPhone and iPad** have no remote and offer only the number pad.

**VoiceOver**: nothing about a press is ever spoken. When the screen opens
VoiceOver reads the title and that presses are not spoken; the dots carry
only a count, and the result ("Wrong PIN", or the screen opening) is the
feedback. The number pad stays available as the other PIN type; VoiceOver
reads each digit aloud there, so for a VoiceOver user in a shared room the
button PIN is the private one. Not yet checked on a real Apple TV with
VoiceOver on (the simulator has no VoiceOver).

**What it doesn't protect against** (be honest with yourself about this):

- Someone who can see **the remote in your hand**. Shield it, the same way
  you'd cover a keypad. Someone watching both the screen (to count presses)
  and your thumb over several entries can learn the sequence.
- **The length is visible**: the row of dots shows how many presses the PIN
  has, and anyone can count presses as the dots fill.
- **Sound**: the clickpad ring and the center button can sound slightly
  different. A longer sequence helps; so does a remote in a case.
- **Guessing**: 6 presses is only a little stronger than 4 digits against
  guessing. The limit on tries is what stops guessing, as before.
- A **forgotten** button PIN is reset the same way as a number PIN (see
  Forgotten PIN above). Pick something you can replay by feel.

## What can be age gated, by server type

Three tools, all per profile:

1. **Libraries and categories**: untick a whole library (Kavita, Komga,
   Calibre, OPDS catalogs) or category (Suwayomi). Strongest and works on
   every server type.
2. **Age limit**: "Up to <rating>", optionally also hiding unrated series.
3. **Genres and tags**: each one is Visible, Not on Home, Blurred, Blurred and Locked or Hidden (below).

| Server | Libraries / categories | Age limit | Genres | Tags | Notes |
| --- | --- | --- | --- | --- | --- |
| Kavita | Yes | **Yes** (Kavita age ratings, from ComicInfo.xml) | Yes | Yes | One FilterV2 query, the same rules as Kavita's own filters. Most libraries have no ratings unless ComicInfo sets them, so "Also hide series without a rating" matters. |
| Komga | Yes | **Yes** (Komga's age rating in years, mapped: 13 is Teen, 16 Mature 15+, 17 Mature 17+, 18+ Adults Only) | Yes | Yes (series and book tags) | Reads every series' metadata, 500 per request, cached five minutes. |
| Suwayomi | Yes (categories) | **NSFW sources**: any age limit hides manga from sources Suwayomi marks NSFW | Yes (from the source) | No | Suwayomi rates nothing else, so "hide unrated" doesn't apply there. Categories are still the most reliable tool. |
| OPDS (generic) | Yes | No | No | No | OPDS feeds carry no ratings, and reading a whole feed to check genres is too slow. Any age limit, genre or tag hides an OPDS server for that profile (fails closed). The app says so instead of showing an error: the Library tab gets a "!" badge and the server's Library and Settings rows read "Hidden by Content Filters". The parental PIN is Apple TV only (John 2026-11-29): iPhone and iPad show the same page as "Content Filters" (age limit, libraries, hidden genres and tags) with no PIN section, so nothing there asks for a PIN. For Kavita and Komga, add them as their own type instead of OPDS. |
| Calibre | Yes | No | Yes (Calibre tags count as genres) | No | |
| Free Library | Yes (collections) | Not needed | Yes | No | Hand-picked, all-ages public-domain and CC works. |

## Visible, Blurred, Hidden

Every genre and tag in Content & PIN is a value row with five choices on
Apple TV, and so is what's over the age limit ("Over the Limit": anything
but Visible) and each library or category:

| Level | What the profile sees |
| --- | --- |
| **Visible** | Everything, as usual. |
| **Not on Home** | Left off Home and Top Shelf. Everywhere else it shows as usual, with its own cover, and opens freely. |
| **Blurred** | The same, with a blurred cover wherever it's listed (no lock or other mark on it). Opens freely: no PIN is asked for and none has to be set. |
| **Blurred and Locked** | Blurred cover, and opening it asks for the parental PIN **every time**. It never shows on Home or Top Shelf. This is what "Blurred" meant before the cover-only level existed, so a level saved as Blurred back then is Blurred and Locked now and behaves as it did. |
| **Hidden** | Gone everywhere (below), as if the server didn't have it. |

iPhone and iPad have no parental PIN, so they offer four choices (no
Blurred and Locked); a saved Blurred and Locked level shows as Blurred
there, which is how it behaves without a PIN.

**Several genres or tags**: a series takes the strictest level among its
genres, tags, age rating and libraries. Horror Hidden plus Romance Blurred:
a horror romance is Hidden.

**Where each level shows**, by screen. The rule: Home and Top Shelf take
only Visible series. Lists that open the series page show the rest (the
page asks for the PIN when the series is locked); anything that opens the
reader or shows pages straight away leaves locked series out, since there's
no series page to ask on.

| Screen | Not on Home | Blurred | Blurred and Locked |
| --- | --- | --- | --- |
| Library grids, A to Z, server counts | Listed | Listed, blurred | Listed, blurred |
| Search | Listed | Listed, blurred | Listed, blurred |
| Favorites tab | Listed | Listed, blurred | Listed, blurred |
| Collections and smart filters | Listed | Listed, blurred | Listed, blurred |
| Series page | Opens | Opens | Asks for the PIN on every visit before anything loads (cover, chapters, bookmarks) |
| Home: Continue Reading, Recently Updated, Newly Added, Favorites, Pick Up Again, Up to Date | Left out | Left out | Left out |
| Top Shelf | Left out | Left out | Left out (and a stale shelf link asks for the PIN) |
| Bookmarks tab | Listed | Listed | Left out (they open the reader on a page); its bookmarks show on its series page after the PIN |
| History | Listed | Listed, blurred | Left out |
| Stats (Most Read, a day's titles, recaps) | Listed | Listed, blurred | Counted, not named |
| Read Aloud on the Lock Screen, Control Center and Dynamic Island | Named | Not named, no cover | Not named, no cover |
| Reading lists | Entries listed | Entries listed | Its entries are left out (each opens the reader) |

**No parental PIN**: choosing Blurred and Locked asks to set one first (Set
Parental PIN or Cancel); Not on Home and Blurred need none. If the PIN is
removed later, locked series stay blurred and off Home, but open without
asking: there's nothing to ask for, the same as every other gate before a
PIN is set.

**Caches and preloading**: nothing new is fetched for a Blurred and Locked
series until its page is open, so chapter preloading (which starts in the
reader) never runs before the PIN. Top Shelf never gets its cover. Covers already in the
image cache stay in the app's private cache and only ever show blurred.

**Saved data**: names at any level between Visible and Hidden are also
written into the Hidden lists, so an older build hides those series instead
of showing them (fails closed). Blurred and Locked keeps the saved value
`blurred`; Not on Home and Blurred are saved as `genreLevels`/`tagLevels`. Hidden
genres from before this change stay Hidden. Like the rest of the filter it
stays on this device and never syncs.

**Collection and reading-list covers**: the server makes them from a
member series or chapter, so with anything Blurred or Hidden they're left
out and the neutral placeholder shows (the lists themselves stay). No
other screen composes a cover from several series: Home, Top Shelf and
Search show each series' own cover, blurred or left out as above.

**Not covered**: a series whose library the app can't tell (a server that
doesn't report it) follows only its genres, tags and age rating. Search is
the exception: with a Hidden or a Blurred and Locked library or section on
that server, results that don't say where they're from are left out. OPDS
results never say, so Search then lists nothing from that server.

## One set for every profile

The levels are shared by every profile on the Apple TV, like the parental
PIN: genres, tags and the age limit apply the same on every server all
users share, and each server's libraries (Kavita, Komga, Calibre, OPDS,
Free Library collections) and Suwayomi categories have their own Visible,
Blurred or Hidden in Content & PIN → the server.

- **Servers for one profile only** ("Only <name>" when the server was
  added): their genres, tags and age limit are that profile's own. Content
  & PIN shows "Applies To: Every Profile / Only <name>'s Servers" when the
  active profile has such a server. Their library levels sit with every
  other server's (nobody else sees that server anyway).
- **New ones start Visible**: a genre, tag, library or category that
  appears on a server later is Visible until someone changes it.
- **A series in several libraries or categories** takes the strictest.
  A Hidden library's genres and tags leave the lists in Content & PIN.
- **Import ticks stay per profile**: the Library tab's choice of what to
  import is still each profile's own; a library shows only if it's
  imported and not Hidden. That page's Content Filters row opens the
  server's levels (hidden for a guest).
- **Upgrading**: per-profile genres, tags and age limits saved before this
  become one shared set, the strictest of them item by item (a genre one
  profile hid is Hidden for everyone; the lowest age limit wins). Change
  any of it to Blurred if adults should still reach it with the PIN. Each
  profile's old filter stays for its own servers.
- **Apple TV users** share the set through the user-independent keychain
  with the servers; the set already there wins over a new user's. If its
  levels can't be read, each user's own set stays and the lowest age limit
  is added, until someone changes the age limit.


**Where hidden content disappears**: Home rows, Library pages, Search,
series pages (a hidden series reads as not found), Favorites, page
bookmarks, Continue Reading kept on the Apple TV, Up to Date, Top Shelf, and
(new in this change) server collections, smart filters and reading lists,
which used to vanish entirely for a filtered profile.

**Fails closed**: if the app can't work out what to hide on a server (it's
offline, or the server type doesn't support filters), it shows nothing from
that server rather than everything. Once a server has said what to leave out,
series already listed or open go by that answer while it can't be reached.
If the saved levels themselves can't be
read, the lowest age limit applies and unrated series are hidden, until
someone changes the age limit. That goes for every server, also one added
for a single profile; Suwayomi, Calibre and the Free Library, which have no
age ratings, show nothing until then. A single library's level that can't be
read is Hidden, and a profile whose "Ask for PIN to Open" can't be read asks.

**Strongest option for Kavita**: give a child their own Kavita login with
Kavita's per-user age restriction and library access. Logins are per
profile, so the server itself then refuses the content, whatever the app
does. The app's filter sits on top.

## What is not covered

- **Generic OPDS servers** are all-or-nothing with a filter (see table).
- **Suwayomi** knows only genres and NSFW sources; a non-NSFW source with
  adult content needs its own category or a hidden genre.
- **Before a parental PIN is set** nothing is protected: anyone can change
  everything.
- **Content already on screen** (an open reader, cached covers) is not torn
  down when a filter changes mid-session; it updates on the next load.
- **iCloud**: filters and PINs never sync, but library choices do. A child
  using the same Apple Account on another device with different picks can
  sync those picks in. Filters (age, genres, tags) are unaffected.
- **The servers' own web UIs and other apps** are outside the app.

## Admin user: what changed

There was never an explicit admin role. Things that acted like one, or like
per-account PINs, are gone:

| Before | Now |
| --- | --- |
| One PIN per profile; each guarded only its own profile. | One parental PIN for every profile and Apple TV user. |
| Adding a profile asked for *any* profile's PIN, so whoever had a PIN was the gatekeeper. | Asks for the parental PIN like every other gate. |
| A profile without a PIN could change or remove shared servers. | Every profile asks for the parental PIN once it's set. |
| Sync and Backup wasn't gated. | Gated. |
| `PINGate(kind: .profile / .anyProtected)` | `PINGate(reason:)`, always the parental PIN. |

What stays and isn't a role: the last profile can't be deleted (something
has to be active); the guest session borrows the active profile's logins
and filter; a shared server uses the login of whoever added it until another
user signs in with their own.

## Gaps and follow-ups

- Check the button PIN with VoiceOver on a real Apple TV.
- iPhone/iPad: use Declared Age Range to suggest a child profile's age limit.
- Optional: gate Add the Free Library like Add Server for consistency.
