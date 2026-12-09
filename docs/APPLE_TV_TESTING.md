# Testing on a real Apple TV

> The full test pass, with IDs and pass/fail rules, is
> [TESTING_GUIDE.md](TESTING_GUIDE.md); its **D** rows are the ones that need
> this device. This page keeps the install steps and a quick walk-through.

A checklist for trying a build on the Apple TV at home. Browsing, both
readers, the menu, profiles and progress sync were checked in the tvOS
simulator against the real Kavita and Suwayomi servers. Items marked
**(device)** can only be judged on real hardware (remote feel, focus effects,
sharpness, memory).

## Install

Signed with the free **Personal Team** (no paid membership), the same way
as the iPhone app in [IOS_DEVICE.md](IOS_DEVICE.md).

One-time setup:

1. **Sign in to Xcode**: Xcode > Settings > Accounts > + > Apple ID. Without
   it every build fails with "No Accounts" / "No profiles for
   'com.rustedimac.MangaReader'".
2. **Pair the Apple TV** (same Wi-Fi as the Mac): on the TV open Settings >
   Remotes and Devices > Remote App and Devices and leave that screen up. On
   the Mac open Xcode > Window > Devices and Simulators, select the Apple TV,
   click **Pair** and type the code the TV shows. After this it stays paired
   and installs go over the network.

Build and install (from the repo):

3. Install from Terminal (builds Release, signs, installs and opens it):

   ```sh
   tools/tvos_device_install.sh <TEAM_ID>                 # first paired Apple TV
   tools/tvos_device_install.sh <TEAM_ID> "Living Room"   # a particular one
   ```

   If it fails with "No Accounts" although Xcode is signed in, or with "Your
   team has no devices", do the first install from Xcode instead: open
   `MangaReader.xcodeproj`, set your team on the **MangaReader** and
   **MangaReaderTopShelf** targets (Signing & Capabilities), pick
   the **MangaReader** scheme with the Apple TV itself (not "Any tvOS
   Device") as the destination, and press Run. That registers the TV and
   makes the profile; the script can reuse it afterwards.
4. If the app won't open the first time, trust the developer on the TV
   (Settings > General > Privacy & Security, or the device management item
   there).
5. The first launch asks for Local Network access. Allow it, or the servers
   won't load.

Free Personal Team limits (same as iPhone): the install stops opening after
**7 days**; run the script again with the TV on and nothing is lost. The free
team can't sign tvOS **User Management**, so `project.yml` has App Groups
only. With the paid membership, `PAID=1 tools/tvos_device_install.sh <TEAM_ID>`
adds User Management and iCloud (docs/PAID_BUILD.md). The app
runs normally; profiles are kept in the app ("Who's reading?") instead of
following each Apple TV user. Top Shelf still works: App Groups sign on
the free team (checked on the device build: both the app and the Top Shelf
extension carry `group.com.rustedimac.MangaReader` in their entitlements and
profiles).

## First run and servers

- [ ] With no servers, Home says "No servers yet".
- [ ] Settings → Add Server → Kavita: paste the OPDS URL with the iPhone
      keyboard (Continuity Keyboard). The field keeps what you pasted while
      you type; on Return, Test Connection or Save it splits into the address
      and the API key (dots).
- [ ] Type just the address (e.g. `http://kavita.local:5000`) and the key
      separately. Test Connection passes. A wrong host says "Couldn't reach",
      a wrong key says "rejected the API key".
- [ ] In the simulator (no paste), launch a Debug build with
      `-serverEditorPrefill "kavita|http://<host>/api/opds/<key>"` to try the
      pasted-URL path. Use a fake key in anything you commit.
- [ ] Test Connection shows a green check.
- [ ] Add Suwayomi with its address only. Test Connection passes.
- [ ] Both servers appear on Home within a few seconds.

## Profiles

- [ ] Settings → Manage Profiles → add a second profile with a different avatar.
- [ ] Relaunch the app: the "Who's reading?" picker shows, centered.
- [ ] As the new profile, Home shows no Kavita rows and the Library tab shows
      a "!" badge; Kavita's row in Library and Settings reads "Sign-in needed"
      until a key is added for that profile. Suwayomi works without one.
- [ ] Favorites and Continue Reading differ between profiles.

## Browsing

- [ ] Home: Favorites (once you add one), then per server Continue Reading,
      Recently Updated, Newly Added. Covers load.
- [ ] Library → Kavita → each library opens a poster grid.
- [ ] Library → Suwayomi → categories show as chips. A large category (KR,
      700+) keeps loading as you scroll down, without stalls.
- [ ] Search: type a title. Results group by server.
- [ ] Series page: synopsis, genres, read state per chapter, Continue button
      on one line.
- [ ] Favorite / Favorited toggles, and the series shows in the Favorites tab
      and the Home row.
- [ ] Back (Menu button) returns to the same poster you left. **(device)**
- [ ] Posters lift and tilt with the focus effect; it feels smooth. **(device)**

## Two-page reader

Use a Kavita manga with a two-page color spread (many chapters end on one).

- [ ] Start Reading opens full screen. The first page is alone (cover).
- [ ] Left click / swipe left goes forward in right-to-left books.
- [ ] Pairs read right page first, then left.
- [ ] A spread split across two files lines up with no gap or line at the spine.
- [ ] A wide (landscape) page shows alone.
- [ ] If pairs come out wrong, hold Play/Pause → Cover on Its Own Page (flip it)
      fixes them for that series and stays on the same page.
- [ ] Past the last page, a card names the next chapter; one more press opens it.
- [ ] Turning pages is instant once the reader has preloaded. **(device)**
- [ ] Text is sharp on a 4K TV, not soft or blocky. **(device)**

## Vertical (webtoon) reader

Use a Suwayomi webtoon (KR category).

- [ ] Hold Play/Pause → Reading Mode → Vertical Scroll switches in place.
- [ ] Swiping on the touch surface scrolls smoothly; click down moves about one
      screen. **(device)**
- [ ] Holding down scrolls continuously and speeds up. **(device)**
- [ ] Page joins are invisible: no gap, line or jump as pages load.
- [ ] Reaching the end flows into the next chapter with a small divider.
- [ ] Column width in the menu changes the width live.
- [ ] A 100+ page chapter stays smooth with no memory warning or crash after
      a few minutes of scrolling. **(device)**

## Reader menu

- [ ] Holding Play/Pause (about half a second) opens the drawer on the right
      in every reader; the page stays visible behind it. A short press never
      opens it. **(device: check the hold feels right)**
- [ ] A Play/Pause press starts and stops auto-scroll (vertical) or the page
      timer (page reader); the speed shows as a name (Slow, Medium…).
- [ ] A light tap on the touch surface (no click) shows the page number and
      a "Hold for options" hint in the corner for a few seconds; a click
      doesn't. **(device)**
- [ ] Page reader: holding Select zooms in, a click zooms out; swipe down
      opens the page thumbnails.
- [ ] Menu closes the drawer (or the thumbnails, or zoom) first, and only a
      second Menu closes the reader, opened from a real series page.
- [ ] The bottom of the drawer's Settings tab lists the controls.
- [ ] The first few opens of each mode show a hint at the top naming these.
- [ ] The first reader open asks "Learn the Controls?"; Show Me runs the
      tutorial on the Pepper&Carrot sample and Menu returns to the chapter.
      Every step can be done with the remote, including the tap. **(device)**
- [ ] Settings > Remote and Controller > Page / Vertical Reader Tutorial
      replays it; the sample credit shows on the last step.
- [ ] With a game controller (an 8BitDo Micro too): ☰ opens the drawer, Y
      bookmarks, X plays, L1/R1 change chapter, the d-pad only navigates.
      **(device)**
- [ ] Every setting applies immediately.
- [ ] Settings are remembered per series (leave and reopen).
- [ ] Set as Default makes new series open that way.
- [ ] Chapters tab jumps to another chapter.
- [ ] Menu or a Play/Pause press closes the drawer.

## Progress sync

- [ ] Read a few pages of a Kavita chapter, leave the reader, and check the
      Kavita web UI: the chapter shows the same page.
- [ ] Finish a chapter: Kavita marks it read; Home's Continue Reading updates.
- [ ] Suwayomi: same check in the Suwayomi web UI (only for the profile that
      syncs to it; others keep progress on the Apple TV).
- [ ] Quit the app mid-chapter (double-click TV button, swipe up): reopening
      continues from the same page.

## Home screen

- [ ] The app icon shows the layered parallax effect when focused. **(device)**
- [ ] Top Shelf: move Manga Reader into the **top row** of the Home Screen
      (hold Select on the icon, move it up, press Select). Open the app once
      and read a few pages (or let Home load), then go back to the Home
      Screen and focus the icon: the Top Shelf shows Continue Reading (and
      Favorites) with covers. Play on an item resumes the chapter, Select
      opens the series. A profile with "Ask for PIN to Open" shows only the
      banner image.
- [ ] The icon is the Ato logo: brackets, "ato。" and READER on three
      layers that shift apart when the icon tilts under focus. The Top
      Shelf banner shows the same lockup when there is nothing to continue.
- [ ] Play/Pause on a poster in Home, a Library grid, the list layout,
      Favorites and Search opens the reader at the right chapter (Continue's
      chapter, or the first for a new series); Menu goes back to that
      screen, not the series page. On the series page, Play/Pause on a
      chapter row opens that chapter.

## Report back

For anything that fails, note the server, series, chapter and page, and
which remote you used (Siri Remote generation or the iPhone remote).
