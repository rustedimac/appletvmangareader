#!/bin/sh
# Builds the Apple TV app (Release) and installs it on a paired Apple TV.
# See docs/APPLE_TV_TESTING.md ("Install").
#
#   tools/tvos_device_install.sh <TEAM_ID> [Apple TV name or identifier]
#
# A free Personal Team can't sign App Groups or tvOS User Management, so by
# default the app and its Top Shelf extension are signed with no
# entitlements: everything works except the Top Shelf row (empty) and
# per-Apple-TV-user profiles (in-app profiles are used instead). With a paid
# team, run with FULL_ENTITLEMENTS=1 to keep them.
#
# Needs: Xcode signed in to the team's Apple ID, the Apple TV paired in
# Xcode > Window > Devices and Simulators, and xcodegen. If xcodebuild says
# "No Accounts" although Xcode is signed in, press Run once in Xcode for the
# MangaReader scheme on the Apple TV; that creates the profile, and this
# script can reuse it afterwards.
set -eu
TEAM="${1:?usage: $0 <TEAM_ID> [Apple TV]}"
DEVICE="${2:-}"
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
DD=build/dd-tv-device
set -- DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic
[ "${FULL_ENTITLEMENTS:-0}" = 1 ] || set -- "$@" CODE_SIGN_ENTITLEMENTS=
xcodebuild build -project MangaReader.xcodeproj -scheme MangaReader -configuration Release \
  -destination 'generic/platform=tvOS' -derivedDataPath "$DD" -allowProvisioningUpdates -quiet "$@"
APP="$DD/Build/Products/Release-appletvos/MangaReader.app"
if [ -z "$DEVICE" ]; then
  # The first paired Apple TV that is available.
  DEVICE=$(xcrun devicectl list devices 2>/dev/null \
    | awk '/Apple TV/ && /available|connected/ {for (i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$|^[0-9A-F]{8}-[0-9A-F]{16}$/) {print $i; exit}}')
fi
[ -n "$DEVICE" ] || { echo "No available Apple TV. Turn it on and pair it in Xcode > Window > Devices and Simulators." >&2; exit 1; }
xcrun devicectl device install app --device "$DEVICE" "$APP"
xcrun devicectl device process launch --device "$DEVICE" com.rustedimac.MangaReader || \
  echo "Installed. If it won't open, wake the Apple TV and try again."
