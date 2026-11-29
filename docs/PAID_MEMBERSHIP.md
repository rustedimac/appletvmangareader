# What the paid Apple Developer Program unlocks

Free Personal Team builds (the default) install on John's Apple TV and
iPhone, but some features need the paid membership. Everything below is
already in the code; it stays off until the build is made with
`project-paid.yml`.

| Feature | Free team | Paid team | State in the repo |
| --- | --- | --- | --- |
| Apple TV users as profiles (User Management, #18) | Can't be signed; profiles live in the app ("Who's reading?") | Each Apple TV user is a profile; servers shared through the user-independent Keychain | Done. Entitlement added by `project-paid.yml` (app and Top Shelf). |
| iCloud sync (CloudKit, #29) | Off (`MR_ICLOUD_CONTAINER` empty) | Syncs every domain in docs/ICLOUD.md between Apple TV, iPhone and iPad | Done, tested against a fake iCloud (`InMemoryCloudStore`). Needs the container and a two-device test. |
| iCloud sync for bookmarks, book text settings, Favorites sort, auto-scroll speed, Free Library removal | Travel in Wi-Fi backups only | Sync | Done in this change (`SyncDomainsTests`). |
| Silent push (other devices' changes arrive at once) | No | `aps-environment` + `remote-notification` background mode | Done; sync also runs on launch, wake and after changes without it. |
| App Groups / Top Shelf | Works | Works | Nothing gated. |
| 1-year provisioning profiles | Installs stop opening after 7 days | 1 year (TestFlight: 90 days per build) | Nothing to build. |
| TestFlight and App Store | No | `tools/testflight_upload.sh` (App Store Connect API key, no Xcode login needed) | Script written; untested until the app record exists. |

Not synced on purpose: logins and API keys (Keychain), profile PINs and
content filters (a parental control set on one device behind its PIN; a
synced filter could be loosened from a device with no PIN), guest sessions.
Still a gap: the in-chapter position of EPUB/text books (`BookPositionStore`,
kept outside `AppState`); the chapter itself syncs through progress.

## Two project files

- `project.yml` is the free build: App Groups only. `xcodegen generate`
  makes it, CI uses it, and Xcode's Run works on the Personal Team with no
  capability to remove.
- `project-paid.yml` includes `project.yml` and adds User Management, iCloud
  (container `iCloud.com.rustedimac.MangaReader`), push and the team id.
  Generate it with:

  ```sh
  tools/paid_project.sh <TEAM_ID>              # development push, for Xcode and the install scripts
  tools/paid_project.sh <TEAM_ID> production   # what TestFlight uses (the upload script does this)
  ```

  Then Run from Xcode, or install with
  `PAID=1 tools/tvos_device_install.sh <TEAM_ID>` and
  `PAID=1 tools/ios_device_install.sh <TEAM_ID>`.

The `.xcodeproj`, `Info.plist`s and `.entitlements` files are generated and
git-ignored, so switching back and forth never shows up in git.

## Activation checklist

1. Membership shows **Active** at <https://developer.apple.com/account>.
   Note the **Team ID** (Membership details).
2. Xcode > Settings > Accounts: the Apple ID lists the paid team (not only
   "Personal Team"). If it doesn't, select the account and press Download
   Manual Profiles, or remove and re-add the account.
3. Create the iCloud container and tick the capabilities: docs/ICLOUD.md,
   "Turning on iCloud", steps 2-3.
4. `tools/paid_project.sh <TEAM_ID>`, then install on the Apple TV and the
   iPhone (commands above). The first build from Xcode may ask to register
   the devices with the new team; allow it.
5. Two-device test: docs/ICLOUD.md step 4.
6. Before TestFlight: deploy the CloudKit schema (docs/ICLOUD.md step 5),
   create the app record in App Store Connect, make an API key, then
   `tools/testflight_upload.sh <TEAM_ID>`.
