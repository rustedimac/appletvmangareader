# PIN and age gating

What the parental PIN does, what content can be hidden from a profile and how,
what is not covered, and why there is no admin user. Code: `ContentFilter`,
`ContentFilteredServer`, `ProfilePIN`, `ProfileLocks`, `PINGate`
(see also `docs/ARCHITECTURE.md`, "Content filters and profile PINs"). Code also: `ParentalPIN`..

## The model in one paragraph

It's a **parental-control PIN**, not a privacy PIN. There's **one parental
PIN for the whole Apple TV**, not one per profile or account, and **no
admin, owner or parent profile**. Once it's set it applies to every profile
and every Apple TV user. Whoever knows it (the guardian) decides
what's age gated and how: age limit, library and category levels, genre
and tag levels (Visible, Blurred, Hidden), one set for every profile (a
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
- **Wrong PINs**: five tries, then a wait of 30 seconds that doubles with
  each miss, up to 15 minutes.
- **Locking**: everything locks again when the app goes to the background or
  the profile changes.
- **Storage**: only a salted PBKDF2 hash, in this Apple TV's Keychain. Never
  synced to iCloud or included in backups.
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

## What can be age gated, by server type

Three tools, all per profile:

1. **Libraries and categories**: untick a whole library (Kavita, Komga,
   Calibre, OPDS catalogs) or category (Suwayomi). Strongest and works on
   every server type.
2. **Age limit**: "Up to <rating>", optionally also hiding unrated series.
3. **Genres and tags**: each one is Visible, Blurred or Hidden (below).

| Server | Libraries / categories | Age limit | Genres | Tags | Notes |
| --- | --- | --- | --- | --- | --- |
| Kavita | Yes | **Yes** (Kavita age ratings, from ComicInfo.xml) | Yes | Yes | One FilterV2 query, the same rules as Kavita's own filters. Most libraries have no ratings unless ComicInfo sets them, so "Also hide series without a rating" matters. |
| Komga | Yes | **Yes** (Komga's age rating in years, mapped: 13 is Teen, 16 Mature 15+, 17 Mature 17+, 18+ Adults Only) | Yes | Yes (series and book tags) | Reads every series' metadata, 500 per request, cached five minutes. |
| Suwayomi | Yes (categories) | **NSFW sources**: any age limit hides manga from sources Suwayomi marks NSFW | Yes (from the source) | No | Suwayomi rates nothing else, so "hide unrated" doesn't apply there. Categories are still the most reliable tool. |
| OPDS (generic) | Yes | No | No | No | OPDS feeds carry no ratings, and reading a whole feed to check genres is too slow. Any age limit, genre or tag hides an OPDS server for that profile (fails closed). For Kavita and Komga, add them as their own type instead of OPDS. |
| Calibre | Yes | No | Yes (Calibre tags count as genres) | No | |
| Free Library | Yes (collections) | Not needed | Yes | No | Hand-picked, all-ages public-domain and CC works. |

## Visible, Blurred, Hidden

Every genre and tag in Content & PIN is a value row with three choices, and
so is what's over the age limit ("Over the Limit": Blurred or Hidden):

| Level | What the profile sees |
| --- | --- |
| **Visible** | Everything, as usual. |
| **Blurred** | The series is listed with its title and a blurred cover, with no lock or other mark on it. Opening it asks for the parental PIN **every time**. It never shows on Home or Top Shelf. |
| **Hidden** | Gone everywhere (below), as if the server didn't have it. |

**Several genres or tags**: a series takes the strictest level among its
genres, tags and age rating. Horror Hidden plus Romance Blurred: a horror
romance is Hidden.

**Where a Blurred series shows**, by screen. The rule: lists that open the
series page show it blurred (the page asks for the PIN); anything that opens
the reader or shows pages straight away leaves it out, since there's no
series page to ask on.

| Screen | Blurred series |
| --- | --- |
| Library grids, A to Z, server counts | Listed, blurred |
| Search | Listed, blurred |
| Favorites tab | Listed, blurred |
| Collections and smart filters | Listed, blurred |
| Series page | Asks for the PIN on every visit before anything loads (cover, chapters, bookmarks) |
| Home: Continue Reading, Recently Updated, Newly Added, Favorites, Caught Up | Left out |
| Top Shelf | Left out (and a stale shelf link asks for the PIN) |
| Bookmarks tab | Left out (they open the reader on a page); its bookmarks show on its series page after the PIN |
| Reading lists | Its entries are left out (each opens the reader) |

**No parental PIN**: choosing Blurred asks to set one first (Set Parental
PIN or Cancel). If the PIN is removed later, Blurred series stay blurred
and off Home, but open without asking: there's nothing to ask for, the same
as every other gate before a PIN is set.

**Caches and preloading**: nothing new is fetched for a Blurred series until
its page is open, so chapter preloading (which starts in the reader) never
runs before the PIN. Top Shelf never gets its cover. Covers already in the
image cache stay in the app's private cache and only ever show blurred.

**Saved data**: Blurred names are also written into the Hidden lists, so an
older build hides those series instead of showing them (fails closed). Hidden
genres from before this change stay Hidden. Like the rest of the filter it
stays on this device and never syncs.

**Collection and reading-list covers**: the server makes them from a
member series or chapter, so with anything Blurred or Hidden they're left
out and the neutral placeholder shows (the lists themselves stay). No
other screen composes a cover from several series: Home, Top Shelf and
Search show each series' own cover, blurred or left out as above.

**Not covered**: a series whose library the app can't tell (a server that
doesn't report it) follows only its genres, tags and age rating.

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
  imported and not Hidden.
- **Upgrading**: per-profile genres, tags and age limits saved before this
  become one shared set, the strictest of them item by item (a genre one
  profile hid is Hidden for everyone; the lowest age limit wins). Change
  any of it to Blurred if adults should still reach it with the PIN. Each
  profile's old filter stays for its own servers.
- **Apple TV users** share the set through the user-independent keychain
  with the servers; the set already there wins over a new user's.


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

- Forgotten PIN: a reset path without an admin.
- iPhone/iPad: use Declared Age Range to suggest a child profile's age limit.
- Optional: gate Add the Free Library like Add Server for consistency.
