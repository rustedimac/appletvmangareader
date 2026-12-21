#!/bin/bash
# Runs iPhone/iPad UI tests on a real, connected device with no taps
# (docs/IOS_DEVICE.md, "UI tests on the device"). The tests run in a separate app,
# "ato。Reader Test" (com.rustedimac.MangaReader.devicetest), so the real
# install and its data are never touched.
#
#   tools/ios_device_uitest.sh <TEAM_ID> <DEVICE_ID> [TestClass ...]
#
# Default tests: DeviceSmokeUITests. Screenshots and the result bundle go to
# $OUT (default ~/Developer/Agentic/test-runs/device-uitest/<time>).
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM=${1:?team id}; DEVICE=${2:?device id (xcrun devicectl list devices)}; shift 2
TESTS=("${@:-DeviceSmokeUITests}")
SLOT="python3 $HOME/Developer/Agentic/_ci/mac_slot.py"
DD=${DD:-$HOME/Developer/Agentic/_derived/device-uitest}
OUT=${OUT:-$HOME/Developer/Agentic/test-runs/device-uitest/$(date +%Y%m%d-%H%M%S)}
mkdir -p "$OUT"

# The device has to be unlocked, or the runner can't launch the app.
lock=$(xcrun devicectl device info lockState --device "$DEVICE" -q -j /dev/stdout)
if echo "$lock" | grep -q '"passcodeRequired" : true'; then
  echo "The device is locked: unlock it (and set Auto-Lock to Never)." >&2; exit 2
fi

SETTINGS=(DEVELOPMENT_TEAM="$TEAM" MR_BUNDLE_SUFFIX=.devicetest "MR_NAME_SUFFIX= Test")
ONLY=(); for t in "${TESTS[@]}"; do ONLY+=(-only-testing:"MangaReaderiOSUITests/$t"); done

xcodegen generate -q
# -allowProvisioningUpdates makes the free team's profiles for the test app
# and its runner the first time (needs Xcode signed in to the Apple ID).
$SLOT build --lock "$DD" -- xcodebuild build-for-testing -project MangaReader.xcodeproj \
  -scheme MangaReaderiOS -destination "id=$DEVICE" -derivedDataPath "$DD" \
  -allowProvisioningUpdates "${SETTINGS[@]}" -quiet

set +e
$SLOT run --lock "$DD" -- xcodebuild test-without-building -project MangaReader.xcodeproj \
  -scheme MangaReaderiOS -destination "id=$DEVICE" -derivedDataPath "$DD" \
  "${SETTINGS[@]}" "${ONLY[@]}" -resultBundlePath "$OUT/result.xcresult" \
  2>&1 | tee "$OUT/test.log" | grep -E "Test (Case|Suite)|error:|\*\* TEST"
status=${PIPESTATUS[0]}
set -e
xcrun xcresulttool export attachments --path "$OUT/result.xcresult" --output-path "$OUT/shots" >/dev/null 2>&1 || true
echo "Result: $OUT (exit $status)"
exit "$status"
