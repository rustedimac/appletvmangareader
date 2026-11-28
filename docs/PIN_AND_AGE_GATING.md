# PIN and age gating

What a profile PIN does, what content can be hidden from a profile and how,
what is not covered, and why there is no admin user. Code: `ContentFilter`,
`ContentFilteredServer`, `ProfilePIN`, `ProfileLocks`, `PINGate`
(see also `docs/ARCHITECTURE.md`, "Content filters and profile PINs").

## The model in one paragraph

Every profile is equal. There is **no admin, owner or parent role**, and no
"master" PIN. Any profile can have a four-digit PIN. A PIN protects that
profile's settings, so whoever set it decides what the profile shows. A
parent sets up a child's profile, hides what the child shouldn't see, and
sets a PIN the child doesn't know. The child can still read; they just
can't change anything. On the parent's own profile, a PIN plus **Ask for PIN
to Open** keeps the child out of it.

Things everyone shares (servers, adding profiles, Sync and Backup) ask for
the PIN of **the profile in use**. So a child on their own protected profile
can't change them, and a profile without a PIN can.

On an Apple TV with several Apple TV users, each Apple TV user is a profile
and works the same way; the in-app profile picker is only the fallback for
single-user Apple TVs and the simulator.

## What the PIN protects

With a PIN on the profile in use, the app asks for it **every time** one of
these screens opens (entering it once doesn't unlock the next visit):

| Screen | Why it's gated |
| --- | --- |
| Settings → Content & PIN | Age limit, hidden genres and tags, the PIN itself, Ask for PIN to Open |
| Choosing libraries and categories (Content & PIN, and Library's picker) | Unticking a library is how whole libraries are hidden |
| Settings → a server, Add Server | Servers are shared, and a different login could see more |
| Settings → Manage Profiles → a profile | Editing or deleting that profile asks for **that** profile's PIN |
| Manage Profiles → Add Profile | Asks for the PIN of the profile in use (new: it used to accept any profile's PIN) |
| Settings → iCloud Sync and Backup | New: restoring a backup rewrites library choices and settings |

Other behavior:

- **Opening a profile** asks for the PIN only when "Ask for PIN to Open" is on.
  Leave it off on a child's profile so they can read; turn it on for an
  adult's profile.
- **Wrong PINs**: five tries, then a wait of 30 seconds that doubles with
  each miss, up to 15 minutes. One counter for all profiles, so guesses
  can't be spread out.
- **Locking**: every profile locks again when the app goes to the background
  or the profile changes.
- **Storage**: only a salted PBKDF2 hash, in this Apple TV's Keychain. PINs
  are never synced to iCloud or included in backups.
- **Guest**: a guest reads with the content filter of the profile that started
  the session and can't open Content & PIN, servers, profiles or sync. The
  Guest tile is hidden when the last-used profile asks for its PIN to open.
- **Deep links and Top Shelf**: a Top Shelf item from a profile with "Ask for
  PIN to Open" asks for the PIN; such a profile publishes nothing to Top Shelf.
- **Forgotten PIN**: with no admin there's no override. A profile whose PIN
  is forgotten can't be edited or deleted in the app (that asks for its own
  PIN); today the only way out is removing the app's data. A reset path is
  listed under Gaps.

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
| Suwayomi | Yes (categories) | No (Suwayomi has no ratings) | Yes (from the source) | No | Use categories: put adult manga in their own category and untick it. NSFW sources are not detected yet (Gaps). |
| Komga | Yes | **No** | **No** | **No** | Not implemented yet. With any age limit, genre or tag set, a Komga server shows **nothing** for that profile (fails closed). |
| OPDS (Kavita/Komga/Calibre-web/others via OPDS) | Yes | No | No | No | OPDS carries no ratings. Same as Komga: any filter hides the whole server. |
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

- **Komga and OPDS servers** get nothing but all-or-nothing (see table).
- **Suwayomi NSFW sources**: Suwayomi marks some sources NSFW; the app doesn't
  read that flag yet.
- **Other Apple TV users and shared servers**: servers are shared by every
  profile and every Apple TV user. A profile or Apple TV user **without** a PIN
  can edit or remove a server for everyone. Give every profile a child can open
  a PIN.
- **Profiles without a PIN** offer no protection: anyone using one can change
  everything it shows.
- **Content already on screen** (an open reader, cached covers) is not torn
  down when a filter changes mid-session; it updates on the next load.
- **iCloud**: filters and PINs never sync, but library choices do. A child
  using the same Apple Account on another device with different picks can
  sync those picks in. Filters (age, genres, tags) are unaffected.
- **The servers' own web UIs and other apps** are outside the app.

## Admin user: what changed

There was never an explicit admin role. Two things acted like one:

| Before | Now |
| --- | --- |
| Adding a profile asked for *any* profile's PIN once one existed, so whoever had a PIN was effectively the gatekeeper. | Asks for the PIN of the profile in use, like every other gate. |
| `PINGate(kind: .anyProtected)` | Removed. Every gate is `PINGate(kind: .profile(id))`. |

What stays and isn't a role: the last profile can't be deleted (something
has to be active); the guest session borrows the active profile's logins
and filter; a shared server uses the login of whoever added it until another
user signs in with their own.

Sync and Backup is now gated, so the change makes protection stricter, not
weaker. The Add Profile change only matters when the profile in use has no
PIN, and that profile could already change its own filters, servers and
libraries, so it doesn't open a new hole.

## Options considered for shared settings

1. **Every profile equal, gates use the PIN of the profile in use** (chosen).
   No roles, nothing to set up first, and each profile's PIN means one thing.
   Weak spot: a profile without a PIN can change shared servers.
2. **A device "household PIN"** for shared things only (servers, adding
   profiles, backup), separate from profile PINs. Closes the weak spot, but is
   an admin role in all but name and one more PIN to remember.
3. **"Any PIN" for shared things** (the old Add Profile rule). Same effect as
   option 2 with existing PINs; still a de facto admin.

## Gaps and follow-ups

- Komga filters: genres, tags and age ratings via Komga's series search
  conditions, so a filtered profile isn't cut off from Komga.
- Suwayomi: hide manga from NSFW sources as an option ("Hide NSFW sources").
- Forgotten PIN: a reset path without an admin (for example, removing the
  PIN by deleting and re-adding the profile, or an Apple TV passcode prompt).
- Optional: gate Add the Free Library like Add Server for consistency.
