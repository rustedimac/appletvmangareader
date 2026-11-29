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
and every Apple TV user. Whoever knows it (the guardian) decides, per
profile, what's age gated and how: age limit, libraries and categories,
hidden genres and tags, and whether the profile asks for the PIN to open.
A child can still read on their own profile; they just can't change
anything. On an adult's profile, **Ask for PIN to Open** keeps the child out.

The PIN hash lives in the user-independent keychain (the same place shared
servers live), so every Apple TV user on the device has the same parental PIN.

**Why not Apple's age settings?** Apple's Declared Age Range API (the age a
guardian sets in Family Sharing) exists only on iOS, iPadOS and macOS 26, not
tvOS, and tvOS Screen Time doesn't expose its content limits to apps. On the
iPhone/iPad port it can pick a starting age limit for a child's profile
(follow-up).

## What the PIN protects

With a parental PIN set, the app asks for it **every time** one of these
screens opens, on any profile (entering it once doesn't unlock the next visit):

| Screen | Why it's gated |
| --- | --- |
| Settings → Content & PIN | Age limit, hidden genres and tags, the parental PIN itself, Ask for PIN to Open |
| Choosing libraries and categories (Content & PIN, and Library's picker) | Unticking a library is how whole libraries are hidden |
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
  each miss, up to 15 minutes.
- **Locking**: everything locks again when the app goes to the background or
  the profile changes.
- **Storage**: only a salted PBKDF2 hash (of the digits or of the button
  sequence), in this Apple TV's Keychain, together with which kind it is and,
  for a button PIN, how many presses it has. Never synced to iCloud or
  included in backups, so there's nothing about the PIN in the sync or
  export formats.
- **Upgrading**: builds before this had one PIN per profile. The first one
  found becomes the parental PIN (a profile with "Ask for PIN to Open" first,
  then profile order) and the others stop working. On a multi-user Apple TV,
  the first Apple TV user to open the new build sets it.
- **Removing the parental PIN** turns "Ask for PIN to Open" off everywhere.
- **Guest**: a guest reads with the filter of the profile that started the
  session and can't open Content & PIN, servers, profiles or sync. The Guest
  tile is hidden when the last-used profile asks for the PIN to open.
- **Deep links and Top Shelf**: a Top Shelf item from a profile with "Ask for
  PIN to Open" asks for the PIN; such a profile publishes nothing to Top Shelf.
- **Forgotten PIN**: no override yet (follow-up below).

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
| Menu / Back | Leave without entering |
| Swipes and taps on the touch surface | Nothing |

- **One click is one press.** Only the button going down counts, so holding
  a direction counts once and never repeats; a second report within 80 ms is
  treated as the same click.
- **Focus can't move** while the screen is up (an arrow press that moved the
  highlight to the tab bar would give that press away).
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
- A **forgotten** button PIN is as lost as a forgotten number PIN (see
  follow-ups). Pick something you can replay by feel.

## What can be age gated, by server type

Three tools, all per profile:

1. **Libraries and categories**: untick a whole library (Kavita, Komga,
   Calibre, OPDS catalogs) or category (Suwayomi). Strongest and works on
   every server type.
2. **Age limit**: "Up to <rating>", optionally also hiding unrated series.
3. **Hidden genres and tags**: any series with one of them disappears.

| Server | Libraries / categories | Age limit | Genres | Tags | Notes |
| --- | --- | --- | --- | --- | --- |
| Kavita | Yes | **Yes** (Kavita age ratings, from ComicInfo.xml) | Yes | Yes | One FilterV2 query, the same rules as Kavita's own filters. Most libraries have no ratings unless ComicInfo sets them, so "Also hide series without a rating" matters. |
| Komga | Yes | **Yes** (Komga's age rating in years, mapped: 13 is Teen, 16 Mature 15+, 17 Mature 17+, 18+ Adults Only) | Yes | Yes (series and book tags) | Reads every series' metadata, 500 per request, cached five minutes. |
| Suwayomi | Yes (categories) | **NSFW sources**: any age limit hides manga from sources Suwayomi marks NSFW | Yes (from the source) | No | Suwayomi rates nothing else, so "hide unrated" doesn't apply there. Categories are still the most reliable tool. |
| OPDS (generic) | Yes | No | No | No | OPDS feeds carry no ratings, and reading a whole feed to check genres is too slow. Any age limit, genre or tag hides an OPDS server for that profile (fails closed). The app says so instead of showing an error: the Library tab gets a "!" badge and the server's Library and Settings rows read "Hidden by Content Filters". The parental PIN is Apple TV only (John 2026-11-29): iPhone and iPad show the same page as "Content Filters" (age limit, libraries, hidden genres and tags) with no PIN section, so nothing there asks for a PIN. For Kavita and Komga, add them as their own type instead of OPDS. |
| Calibre | Yes | No | Yes (Calibre tags count as genres) | No | |
| Free Library | Yes (collections) | Not needed | Yes | No | Hand-picked, all-ages public-domain and CC works. |

**Where hidden content disappears**: Home rows, Library pages, Search,
series pages (a hidden series reads as not found), Favorites, page
bookmarks, Continue Reading kept on the Apple TV, Caught Up, Top Shelf, and
(new in this change) server collections, smart filters and reading lists,
which used to vanish entirely for a filtered profile.

**Fails closed**: if the app can't work out what to hide on a server (it's
offline, or the server type doesn't support filters), it shows nothing from
that server rather than everything.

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

- Forgotten PIN: a reset path without an admin. Whatever it turns out to
  be, it only has to delete the one stored PIN record, so it works the same
  for a number PIN and a button PIN.
- Check the button PIN with VoiceOver on a real Apple TV.
- iPhone/iPad: use Declared Age Range to suggest a child profile's age limit.
- Optional: gate Add the Free Library like Add Server for consistency.
