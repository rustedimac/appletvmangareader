#!/bin/sh
# Archives the paid build and uploads it to App Store Connect for TestFlight.
# Needs the paid Apple Developer Program membership; see
# docs/PAID_BUILD.md (activation checklist, step 6).
#
#   tools/testflight_upload.sh <TEAM_ID> [tvos|ios|both]
#
# Signs in with an App Store Connect API key instead of the Apple ID in
# Xcode, so it also works from a Remote Control or SSH session:
#   ASC_KEY_ID      the key's ID (App Store Connect > Users and Access >
#                   Integrations > App Store Connect API, role App Manager)
#   ASC_ISSUER_ID   the issuer ID shown above the key list
#   ASC_KEY_PATH    the downloaded AuthKey_<id>.p8 (keep it out of the repo)
# Optional: BUILD_NUMBER (default: the current UTC time, yyyymmddHHMM), which
# must grow with every upload of the same version.
#
# The app record (bundle id com.rustedimac.MangaReader) must exist in App
# Store Connect first, and the CloudKit schema must be deployed to
# Production (docs/ICLOUD.md), or TestFlight builds can't save to iCloud.
set -eu
TEAM="${1:?usage: $0 <TEAM_ID> [tvos|ios|both]}"
WHICH="${2:-both}"
: "${ASC_KEY_ID:?set ASC_KEY_ID (see the comment at the top)}"
: "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
: "${ASC_KEY_PATH:?set ASC_KEY_PATH to the AuthKey_<id>.p8 file}"
[ -f "$ASC_KEY_PATH" ] || { echo "No key file at $ASC_KEY_PATH" >&2; exit 1; }
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
cd "$(dirname "$0")/.."
tools/paid_project.sh "$TEAM" production
OUT=build/testflight
mkdir -p "$OUT"
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>destination</key><string>upload</string>
	<key>teamID</key><string>$TEAM</string>
	<key>signingStyle</key><string>automatic</string>
	<key>manageAppVersionAndBuildNumber</key><false/>
	<key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST
set -- -allowProvisioningUpdates -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" -authenticationKeyPath "$ASC_KEY_PATH"

upload() { # scheme platform
  ARCHIVE="$OUT/$1.xcarchive"
  rm -rf "$ARCHIVE"
  xcodebuild archive -project MangaReader.xcodeproj -scheme "$1" -configuration Release \
    -destination "generic/platform=$2" -archivePath "$ARCHIVE" -quiet \
    DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic CURRENT_PROJECT_VERSION="$BUILD_NUMBER" "$@"
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -exportPath "$OUT/$1-export" "$@"
  echo "Uploaded $1 build $BUILD_NUMBER. It shows in App Store Connect > TestFlight after processing (10-30 min)."
}
case "$WHICH" in
  tvos) upload MangaReader tvOS "$@" ;;
  ios) upload MangaReaderiOS iOS "$@" ;;
  both) upload MangaReader tvOS "$@"; upload MangaReaderiOS iOS "$@" ;;
  *) echo "Pick tvos, ios or both." >&2; exit 2 ;;
esac
# Back to the free build, so a plain Xcode Run on the free team still signs.
xcodegen generate >/dev/null
