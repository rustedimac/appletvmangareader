# UI tests on a real iPhone or iPad

`tools/ios_device_uitest.sh` builds the iOS UI tests and runs them on a
connected device from the Mac, with nobody touching the device. Installing
the app itself is in [IOS_DEVICE.md](IOS_DEVICE.md).

## A separate test app

The tests never run in the real app. The script builds a second copy,
**"ato。Reader Test"** (`com.rustedimac.MangaReader.devicetest`), with its
runner `com.rustedimac.MangaReaderiOSUITests.devicetest.xctrunner`. It has
its own data container and keychain, so the real install, its servers,
logins and progress are never read or changed. Two build settings in
`project.yml` do this (`MR_BUNDLE_SUFFIX`, `MR_NAME_SUFFIX`); both are empty
in every other build. The tests also launch with `-uiTesting`, which keeps
all saved data in memory.

## One-time setup (by hand, on the device and Mac)

1. Pair the device with the Mac and turn on **Developer Mode**
   (IOS_DEVICE.md, "One-time setup").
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

## Running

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

## Trouble

- *"maximum number of installed apps using a free developer profile"*:
  limit in step 5. Remove another free-team app from the device.
- *"The device is locked"*: unlock it; set Auto-Lock to Never.
- *"No Accounts"* or no profile: Xcode isn't signed in (step 2).
