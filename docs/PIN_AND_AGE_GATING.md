# PIN and age gating

What the parental PIN does, what content can be hidden from a profile and how,
what is not covered, and why there is no admin user. Code: `ContentFilter`,
`ContentFilteredServer`, `ProfilePIN`, `ProfileLocks`, `PINGate`
(see also `docs/ARCHITECTURE.md`, "Content filters and profile PINs"). Code also: `ParentalPIN`..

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

- Forgotten PIN: a reset path without an admin.
- iPhone/iPad: use Declared Age Range to suggest a child profile's age limit.
- Optional: gate Add the Free Library like Add Server for consistency.
