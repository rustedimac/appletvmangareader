# Building with the paid Apple Developer team

Free Personal Team builds (the default) install on John's Apple TV and
iPhone. Capabilities that need the paid membership (tvOS User Management,
iCloud/CloudKit, push, TestFlight) are added only when the project is
generated from `project-paid.yml`. What each synced domain covers is in
docs/ICLOUD.md.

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
