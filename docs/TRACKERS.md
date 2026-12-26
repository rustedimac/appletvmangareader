# Reading trackers (AniList, MyAnimeList, MangaUpdates, Kitsu and Hardcover)

Opt-in: nothing talks to a tracker until a profile signs in to it.
Each profile signs in to its own tracker accounts, and the app pushes that
profile's chapter progress to the entries it has linked.

## What the services offer (checked 2026-11-30)

| | AniList | MyAnimeList |
| --- | --- | --- |
| API | GraphQL, `https://graphql.anilist.co` | REST v2, `https://api.myanimelist.net/v2` |
| Sign-in | OAuth implicit grant, `https://anilist.co/api/v2/oauth/authorize?client_id=…&response_type=token`; the token comes back in the URL fragment | OAuth code grant with PKCE, `https://myanimelist.net/v1/oauth2/authorize`; **only `plain`** PKCE, token at `https://myanimelist.net/v1/oauth2/token` |
| Client secret | None needed for the implicit grant | None for an app registered without one (send `client_id` in the body) |
| Token life | 1 year, no refresh token: sign in again | `expires_in` (docs say both 1 hour and ~1 month; trust the response), refresh token ~1 month, a refresh revokes the old one |
| Redirect | One URL per client, set in the developer settings (custom schemes allowed; `https://anilist.co/api/v2/oauth/pin` shows the token) | Must exactly match a registered URL |
| Progress | `SaveMediaListEntry(mediaId, status, progress, progressVolumes)` | `PATCH /manga/{id}/my_list_status` (`status`, `num_chapters_read`, `num_volumes_read`) |
| Search | `Page { media(search:, type: MANGA) }` | `GET /manga?q=` |

Neither has a device-code flow, so the Apple TV can't sign in on its own.

**MangaUpdates** (`MangaUpdatesClient`, checked 2026-12-22 against
`https://api.mangaupdates.com/openapi.yaml`; not yet tried with a real
account) works differently:

- REST, `https://api.mangaupdates.com/v1`. No OAuth and no client id: the
  person types a user name and password on the device (Apple TV too), `PUT
  /account/login` answers with a session token, and the password isn't kept.
  The token's life isn't documented; a 401 asks to sign in again.
- Progress is a row on one of the person's lists (`GET /lists/series/{id}`,
  `POST /lists/series` to add, `POST /lists/series/update`). The list's type
  is the status. A series on a list the person made stays on it while its
  status stays the same.
- It gives no chapter total (`latest_chapter` is the newest release), so a
  series is never marked Completed there.
- Two list changes need five seconds between them (a 412 otherwise). The
  app waits that long and tries once more; still refused, the push stays
  queued. After adding a series it waits, then sends the chapter and volume
  as an update, as adding may leave them at the start.
- Their acceptable use policy: every request carries a `User-Agent` with the
  app's name and address; search stays under about 2 requests a second (the
  search field waits half a second after typing); data shown from it is
  credited (docs/CREDITS.md).

**Kitsu** (`KitsuClient`, checked 2026-12-25 against
`https://hummingbird-me.github.io/api-docs/` and its live answers; not yet
tried with a real account):

- JSON:API, `https://kitsu.io/api/edge`. `Accept` must be
  `application/vnd.api+json` (406 otherwise); a search gives at most 20.
- Apps can't be registered, so there is no client id: the person types their
  email and password on the device, `POST https://kitsu.io/api/oauth/token`
  answers with a token for about 30 days and a refresh token (`KitsuAuth`),
  and the password isn't kept. The same address on kitsu.app shows apps a
  browser check, so the app uses kitsu.io.
- A token it no longer takes isn't refused: Kitsu answers as if nobody were
  signed in. No user, or a 403 on a change, asks to sign in again.
- Progress is an entry in the person's library (`/library-entries`, `status`
  and `progress`). Volumes read aren't kept there: a finished volume puts the
  series on Reading, and the last one on Completed.
- Adult series are found only when the person's Kitsu account shows them.

**Hardcover** (`HardcoverClient`, checked 2026-12-22 against
`https://docs.hardcover.app/api/` and with a real account) tracks books, not chapters:

- GraphQL, `https://api.hardcover.app/v1/graphql`, in beta. 60 requests a
  minute per person, 10 at once; the client waits when told to. A read right
  after a write can still show the old state.
- A series is linked to one book: the book itself, or any volume of its
  series. A finished volume (or EPUB, PDF or text book) marks the book at
  that place in the linked book's Hardcover series as Read, and adds it to
  the person's library when it isn't there. A finished chapter marks
  nothing. A volume Hardcover doesn't have is skipped. The place comes from
  the title, the server or Calibre's series number; a book without one is the
  linked book only when its series has no other book, else nothing is marked.
- Books the person paused, didn't finish or already read stay as they are.
- Progress inside a book isn't sent.

## Sign-in

One redirect for both platforms, for AniList and MyAnimeList: a static page,
`web/oauth/index.html`, copied every hour to the public repo
`rustedimac/ato-reader-downloads` and served by its GitHub Pages
(`https://rustedimac.github.io/ato-reader-downloads/oauth/`). It only forwards
what the service handed it and never stores anything.

- **iPhone and iPad.** `ASWebAuthenticationSession` opens the service's
  page. The bridge page forwards the result to `atoreader-tracker://…`,
  which the session catches. (Universal links would skip the bridge but need
  associated domains, which need the paid membership.)
- **Apple TV.** Settings shows a QR code for the Apple TV's phone page (the
  same local server as "Set Up from Your Phone", `PhoneSetupServer`, with
  its one-time code). The phone opens the service from there; the bridge
  page sends the phone back to the Apple TV's local address with the result.
  `state` carries a random nonce plus the Apple TV's address; the bridge
  only forwards to private-network addresses and the Apple TV only accepts a
  result whose nonce it issued in the last 10 minutes.
- **MyAnimeList's PKCE verifier stays on the device that started the
  sign-in**, and that device exchanges the code. With `plain` PKCE the
  challenge equals the verifier, so the code alone is not enough for anyone
  watching the redirect, but the challenge is; the nonce check and the
  10 minute window are what stop a replay.
- **AniList's token passes through the phone** (it is in the fragment, so
  it never reaches a web server, including GitHub's), then over the local
  network to the Apple TV, like the server logins the phone page already
  sends.

Client ids are public by design (they are in every sign-in URL) and live in
`project.yml` as the build settings `ANILIST_CLIENT_ID` / `MAL_CLIENT_ID`,
copied into Info.plist and read by `TrackerConfiguration`. An empty one hides
that tracker. There is no client secret anywhere.

### Setting up the tracker apps (once)

1. AniList: anilist.co/settings/developer → Create New Client, Redirect URL
   `https://rustedimac.github.io/ato-reader-downloads/oauth/`. The Client ID is
   a number.
2. MyAnimeList: myanimelist.net/apiconfig → Create ID, App Type **iOS** (no
   client secret), same App Redirect URL.
3. GitHub: in `rustedimac/ato-reader-downloads`, Settings → Pages → Source:
   **GitHub Actions**. Its Pages workflow publishes `web/` after each sync.
4. Put both ids in `project.yml` and run `xcodegen generate`. (Done 2026-11-30:
   AniList 58543, MyAnimeList client registered as an iOS app.)

### Hardcover's code

Hardcover uses the device authorization grant (`HardcoverAuth`) on every
platform, with a public client id (`HARDCOVER_CLIENT_ID`) and no redirect.
The app shows a code and asks for the token every few seconds while the page
is open (`TrackerCodeSignInView`): iPhone and iPad open Hardcover's page with
the code filled in, the Apple TV shows it as a QR code. The access token
lasts a week and is refreshed; each refresh replaces the refresh token, and
using an old one again signs the person out, so `TrackerSync` runs one
refresh at a time.

The app is registered at hardcover.app/account/developer-apps: public
client, Device Authorization Grant on, scopes `read:catalog read:library
read:me write:library`.

## Accounts, profiles, guests

- Tokens are **per profile, per service, in the Keychain only**
  (`TrackerTokenStore`, its own Keychain service). On a multi-user Apple TV
  each Apple TV user is a profile and has its own Keychain, and tracker
  tokens are never put in the shared (user-independent) Keychain the server
  logins use. Never in `AppState`, never in iCloud sync or backups.
- `AppState` keeps only what isn't secret: per profile, which services are
  signed in (display name, user id) and the links from series to tracker
  entries.
- **A guest session never writes to a tracker** and doesn't see the tracker
  settings, like it never writes to a server.
- Removing a profile signs it out of its trackers (deletes the tokens).
- Removing a server removes its series' links and the updates waiting to go
  out, on every profile. Sign-ins and what the tracker has stay.

## Linking series to entries

A link is per profile: `SeriesRef` → (service, media id, title, totals).

1. **Automatic when the server knows it.** Kavita and Komga series metadata
   carry web links; an `anilist.co/manga/<id>`,
   `myanimelist.net/manga/<id>`, `mangaupdates.com/series/<id in base 36>` or
   `kitsu.app/manga/<number>` link is used as is (one with a name instead of
   the number isn't).
2. **Otherwise, a search the person confirms.** "Track" on the series page
   searches the service by title and lists matches (cover, title, year,
   format); the first one is never linked silently. A Korean title that no
   match carries is looked up on MangaUpdates (no account needed), and the
   service is searched again by the main title found there
   (`TrackerClient.searchByAnyName`). The page says so.
3. A link can be changed or removed from the same sheet.

## Pushing progress

When a chapter is finished (the same moment `recordProgress(completed:)`
runs), each linked tracker gets the highest finished chapter number of the
series (whole chapters; 10.5 counts as 10) and volume number when known. A
number of 100,000 or more isn't a chapter and is left out.

- A volume counts as a volume only. Komga numbers volumes and chapters
  alike, so a book whose title, or file name where the title has no number,
  names a volume and no chapter sends no chapter number
  (`Chapter.isWholeVolume`).
- **Never goes backwards.** The tracker's own value is read first and only
  a higher number is written, so reading on another app is safe and an old
  re-read never lowers it.
- Status: Planning or none becomes Reading; Completed when the entry's total
  chapter count is known and reached. Paused, Dropped and Completed are left
  alone (re-reading a completed series doesn't change it).
- A failed push is queued per profile (one per series and service, newest
  number wins) and retried with the same backoff as server progress.
- Marking chapters unread never lowers the tracker.
- A series with Hide Activity on (docs/COLLECTION.md) sends nothing, drops
  what was still queued, and has no Tracking item. Its links stay
  for when it's turned off.
- An expired or revoked token marks the account "Sign in again" and stops
  pushes for it; nothing is lost from the queue.

## Ratings

Stars given under Rate (docs/COLLECTION.md, "Your Ratings") go to the linked
trackers with the same rules and the same queue as chapters (`TrackerRating`).

- AniList gets 20 points of 100 a star, Kitsu 4 of 20, MyAnimeList and
  MangaUpdates 2 of 10.
  Hardcover rates single books, so nothing goes there.
- The score there is read first. One worth as many stars already (85 of 100
  is four) is left alone.
- No Rating sends nothing: a score there is never taken away.
- When a series is linked, by hand or by its server's web links, its stars
  are sent to that tracker only; without any here, its score becomes the stars.
- A new rating, or No Rating, drops an older one still waiting, even where
  the new one can't be sent (signed out, or automatic updates off).
- AniList, MyAnimeList and Kitsu keep a score on a list entry, so rating a series
  that is on no list there puts it on Reading.
- MangaUpdates: `GET` and `PUT /series/{id}/rating` with `{"rating": n}`
  (their API page doesn't give the range; 1 to 10 is what the site shows).
  Not yet tried with a real account, like the rest of it.

## Settings

Settings → Sync and Backup → **Trackers**: one row per service (signed in as
…, or Sign In), sign out, and "Update progress automatically" (on by
default). Series pages get a Track button next to the other series actions
when at least one service is signed in.

## Plan

1. Core (MangaCore): models, `AniListClient`, `MyAnimeListClient`, PKCE and
   the redirect parsing, `TrackerTokenStore`, links in `ProfileData`, the
   push rules, the queue. Tests with `MockTransport`.
2. Sign-in: the bridge page and its Pages workflow, iOS sign-in, Apple TV
   phone sign-in, the Trackers settings page.
3. Linking and pushing: the Track sheet, automatic links from web links,
   pushes from the reader.
