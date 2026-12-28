# The iPhone and iPad app on a real device

The App Store and TestFlight need the paid Apple Developer Program. Until
then the app goes onto your own iPhone or iPad straight from a Mac, signed
with the free **Personal Team** that every Apple ID has.

## One-time setup

1. **Sign in to Xcode** with your Apple ID: Xcode > Settings > Accounts >
   +, Apple ID. Your Personal Team appears as "Your Name (Personal Team)".
   Its team ID is what the install script takes.
2. **Pair the device**: plug it into the Mac with a cable, unlock it and tap
   **Trust**. After that it also works over Wi-Fi (same network, unlocked).
3. **Developer Mode** (iOS 16+): Settings > Privacy & Security > Developer
   Mode > On. The device restarts; confirm Turn On after it does. The
   switch only appears after the device has been connected to Xcode once.

## Build and install

```sh
tools/ios_device_install.sh <TEAM_ID>              # first available iPhone/iPad
tools/ios_device_install.sh <TEAM_ID> "My iPhone"  # a particular device
```

It runs `xcodegen`, builds the `MangaReaderiOS` scheme in Release with
automatic signing (`-allowProvisioningUpdates` creates the free profile
and registers the device), installs with `xcrun devicectl device install
app` and opens the app.

The first time, iOS may refuse to open it: Settings > General > **VPN &
Device Management** > your Apple ID under Developer App > **Trust**.

## Limits of the free Personal Team

| | Free Personal Team | Paid membership |
| --- | --- | --- |
| How long an install works | **7 days**, then the app won't open until you install it again from the Mac (your data stays) | 1 year (development), 90 days (TestFlight) |
| Devices | Your own, at most 3 apps signed this way per device | Up to 100 devices per type, TestFlight for anyone |
| iCloud sync, push | Not available, so iCloud Sync stays off (`MR_ICLOUD_CONTAINER` empty) | Available; see ICLOUD.md |

**Renewing after 7 days:** run the install script again with the device
unlocked. Nothing is lost: settings, servers, logins and progress are kept
because the app is updated in place, not removed.

## Trouble

- *"No Accounts"*: Xcode isn't signed in to an Apple ID (step 1).
- *"unavailable"* in `xcrun devicectl list devices`: unlock the device, keep
  it on the same Wi-Fi as the Mac, or plug it in.
- *"No profiles for 'com.rustedimac.MangaReader'"* with an account signed
  in: the device isn't connected yet, so no profile could be made for it.
- *"The bundle identifier is not available"*: another team owns it. Build
  with a different `PRODUCT_BUNDLE_IDENTIFIER` (for example add `.dev`).
- *The provisioning profile "doesn't include" the App Group* (the Reading
  Today widget shares the app's reading through one): in Xcode, open the
  widget target > Signing & Capabilities and tick the group under App
  Groups, once. The install script turns App Groups on for the widget's
  app ID but doesn't pick the group.
- The app opens and closes straight away: trust the developer (above), or
  the 7-day profile has expired; reinstall.

Servers on your home network: the first time the app connects, iOS asks to
allow **Local Network** access. Allow it, or Settings > Privacy & Security
> Local Network > ato。Reader.

## UI tests on the device

`tools/ios_device_uitest.sh` builds the iOS UI tests and runs them on a
connected device from the Mac, with nobody touching the device.

### A separate test app

The tests never run in the real app. The script builds a second copy,
**"ato。Reader Test"** (`com.rustedimac.MangaReader.devicetest`), with its
runner `com.rustedimac.MangaReaderiOSUITests.devicetest.xctrunner`. It has
its own data container and keychain, so the real install, its servers,
logins and progress are never read or changed. Two build settings in
`project.yml` do this (`MR_BUNDLE_SUFFIX`, `MR_NAME_SUFFIX`); both are empty
in every other build. The tests also launch with `-uiTesting`, which keeps
all saved data in memory.

### One-time setup (by hand, on the device and Mac)

1. Pair the device with the Mac and turn on **Developer Mode**
   ("One-time setup" above).
2. Xcode signed in to the Apple ID whose team signs the build.
3. Settings > Display & Brightness > **Auto-Lock > Never**, and keep the
   device on the charger. A locked device can't start the app, and the
   script stops with "The device is locked".
4. iOS may ask once to allow UI automation: Settings > Developer >
   **Enable UI Automation** on.
5. **Free Personal Team:** at most **3 apps** signed by a free team can be
   installed on one device at a time, and a UI test needs two (the test app
   and its runner). With the real app installed, no other free-team app may
   be on the device. The paid membership has no such limit. Free-team
   profiles last 7 days; the script makes new ones when they run out.

### Running

```sh
xcrun devicectl list devices                     # the device's identifier
tools/ios_device_uitest.sh <TEAM_ID> <DEVICE_ID>                    # DeviceSmokeUITests
tools/ios_device_uitest.sh <TEAM_ID> <DEVICE_ID> SmokeUITests ReaderTouchUITests
```

It runs `xcodegen`, then `build-for-testing` in the Mac queue's build lane
and `test-without-building` in its test lane (docs/CI.md), with
`-allowProvisioningUpdates` so the free team's profiles are made the first
time. Results, `test.log` and the screenshots (`shots/`, named in
`shots/manifest.json`) go to `~/Developer/Agentic/test-runs/device-uitest/<time>`
or `$OUT`.

`DeviceSmokeUITests` opens Home, then the demo reader, turns a page, and
keeps a screenshot of each step. It needs no server.

To remove the test app afterwards:

```sh
xcrun devicectl device uninstall app --device <DEVICE_ID> com.rustedimac.MangaReader.devicetest
xcrun devicectl device uninstall app --device <DEVICE_ID> com.rustedimac.MangaReaderiOSUITests.devicetest.xctrunner
```

### Trouble

- *"maximum number of installed apps using a free developer profile"*:
  the 3-app limit (test setup, step 5). Remove another free-team app from the device.
- *"The device is locked"*: unlock it; set Auto-Lock to Never.
- *"No Accounts"* or no profile: Xcode isn't signed in (test setup, step 2).
